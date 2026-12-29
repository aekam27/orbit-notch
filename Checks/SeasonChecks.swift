import AppKit

enum SeasonChecks {
    static func date(_ day: String) -> LocalDay {
        let instant = ISO8601DateFormatter().date(from: "\(day)T12:00:00Z")!
        return LocalDay(instant, zone: TimeZone(secondsFromGMT: 0)!)
    }

    static func run() {
        precondition(DayReplay.run())
        let months: [Landscape] = [
            .winter, .winter, .spring, .spring, .spring, .summer, .summer, .summer, .autumn, .autumn, .autumn,
            .winter,
        ]
        for i in months.indices {
            let day = date(String(format: "2026-%02d-15", i + 1))
            precondition(Appearance().scene(on: day) == months[i])
            precondition(Appearance(southern: true).scene(on: day) == months[(i + 6) % 12])
        }
        let fixed: [(String, Landscape)] = [
            ("2027-01-01", .newYear), ("2027-02-14", .valentine), ("2027-10-31", .halloween),
            ("2026-12-24", .christmas), ("2026-12-25", .christmas), ("2026-12-26", .christmas),
        ]
        for (stamp, expected) in fixed {
            let day = date(stamp)
            precondition(Appearance().scene(on: day) == expected)
            precondition(Appearance(holidays: false).scene(on: day) != expected)
            precondition(Appearance(pinned: .classic).scene(on: day) == .classic)
        }
        for stamp in ["2026-03-04", "2027-03-22", "2028-03-11", "2029-03-01", "2030-03-20"] {
            precondition(date(stamp).holiday == .holi)
        }
        for stamp in ["2026-11-08", "2027-10-29", "2028-10-17", "2029-11-05", "2030-10-26"] {
            precondition(date(stamp).holiday == .diwali)
        }
        for stamp in ["2026-12-23", "2026-12-27", "2026-11-09", "2031-10-26", "2031-03-20", "2028-02-29"] {
            precondition(date(stamp).holiday == nil)
        }
        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        let first = ISO8601DateFormatter().date(from: "2026-11-01T08:30:00Z")!
        precondition(LocalDay(first, zone: pacific) == LocalDay(first.addingTimeInterval(3600), zone: pacific))
        let key = "OrbitChecks." + UUID().uuidString
        let store = UserDefaults(suiteName: key)!
        defer { store.removePersistentDomain(forName: key) }
        precondition(Appearance.read(store) == Appearance())
        store.set("Unknown", forKey: "landscape")
        precondition(Appearance.read(store).pinned == nil)
        checkCharging()

        for scene in Landscape.allCases {
            let choice = Appearance(pinned: scene, southern: true, holidays: false)
            choice.write(store)
            precondition(Appearance.read(store) == choice && choice.scene(on: date("2026-12-25")) == scene)
            precondition(NSImage(systemSymbolName: scene.symbol, accessibilityDescription: nil) != nil)
            checkDisplay(scene)
            checkActivity(scene)
        }
        Appearance().write(store)
        precondition(Appearance.read(store) == Appearance())
        print("Local days, hemispheres, holidays, preferences and finite effect checks passed")
    }

    static func checkDisplay(_ scene: Landscape) {
        let size = CGSize(width: 1512, height: 982)
        let tip = Point(x: 756, y: 31)
        let lid: [Landscape: String] = [
            .winter: "flake", .spring: "blossom", .summer: "sun", .autumn: "maple",
            .christmas: "ornament", .newYear: "glint", .holi: "powder", .valentine: "heart", .halloween: "bat",
            .diwali: "lamp",
        ]
        for cue in DisplayCue.allCases {
            guard let motion = SeasonalDisplay(scene, cue, size, tip) else {
                precondition(scene == .classic)
                continue
            }
            let stage = CALayer()
            stage.frame = Box(origin: .zero, size: size)
            motion.install(on: stage, at: 0)
            motion.install(on: stage, at: cue.duration)
            precondition(stage.sublayers?.isEmpty != false)
            motion.install(on: stage, at: 0.72)
            let pieces = stage.sublayers!
            precondition(pieces.allSatisfy { $0.contents != nil && !($0 is CAShapeLayer) })
            let symbol = cue == .lidUp ? lid[scene]! : String(describing: scene.motif!.main)
            precondition(pieces.contains { $0.name == symbol && $0.opacity > 0.25 })
            // Wake must rise across the panel. An unlock collects its pieces under the camera.
            let ys = pieces.filter { $0.opacity > 0.35 }.map { $0.position.y }
            precondition(
                cue == .lidUp ? ys.contains { $0 > size.height * 0.42 } : ys.allSatisfy { $0 < size.height * 0.56 }
            )
            let active = CALayer()
            motion.install(on: active)
            var landing = false
            for item in active.sublayers! {
                let group = item.animation(forKey: cue.rawValue) as! CAAnimationGroup
                precondition(group.duration > 0 && group.duration <= cue.duration && group.repeatCount == 0)
                let positions = (group.animations!.first as! CAKeyframeAnimation).values as! [Point]
                precondition(positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
                if positions.contains(tip) { landing = true }
            }
            precondition(landing)
        }
    }

    static func checkActivity(_ scene: Landscape) {
        guard let badge = SeasonalBadge(scene) else {
            precondition(scene == .classic)
            return
        }
        for role: SeasonalBadge.Activity in [.coding, .music, .meter] {
            let track = CALayer()
            badge.activity(at: Point(x: 28, y: 12), for: role, on: track)
            let pieces = track.sublayers!
            precondition(pieces.count == (role == .coding ? 7 : role == .meter ? 2 : 6))
            for item in pieces {
                let group = item.animation(forKey: "activity") as! CAAnimationGroup
                precondition(item.contents != nil && group.repeatCount == .infinity)
                let path = (group.animations!.first as! CAKeyframeAnimation).values as! [Point]
                precondition(path.allSatisfy { (0...56).contains($0.x) && (0...24).contains($0.y) })
                if role == .meter { precondition(path.allSatisfy { abs($0.x - 28) > 14 }) }
            }
        }
    }

    static func checkCharging() {
        let size = CGSize(width: 1512, height: 982)
        let tip = Point(x: 756, y: 31)
        let motifs: [Landscape: Set<String>] = [
            .winter: ["ice", "flake", "powder"], .spring: ["blossom", "petal"],
            .summer: ["sun", "glint", "ring"], .autumn: ["maple"], .newYear: ["star", "glint"],
            .christmas: ["star", "ornament", "flake"], .halloween: ["bat", "moon"],
            .holi: ["powder", "mist"], .valentine: ["heart"], .diwali: ["lamp"],
        ]
        func near(_ a: Point, _ b: Point) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }
        for port in [ChargingPort.magSafe, .leftRear, .leftFront, .right] {
            let socket = port.origin(in: size)
            var routes = Set<[Int]>()
            for scene in Landscape.allCases {
                let inward = SeasonalCharge(scene, port: socket, tip: tip, connected: true)
                let outward = SeasonalCharge(scene, port: socket, tip: tip, connected: false)
                guard let required = motifs[scene] else {
                    precondition(scene == .classic && inward == nil && outward == nil)
                    let bolt = Bolt(from: socket, to: tip, seed: 42719)
                    let layer = CALayer()
                    layer.frame = Box(origin: .zero, size: size)
                    bolt.install(on: layer, at: Bolt.arrival)
                    let stroke = layer.sublayers!.compactMap { $0 as? CAShapeLayer }.last!
                    precondition(stroke.strokeEnd == 1 && near(stroke.path!.currentPoint, tip))
                    continue
                }
                let samples = (0...16).map { Double($0) / 16 }
                for u in samples {
                    precondition(near(inward!.position(u), outward!.position(1 - u)))
                }
                if [.winter, .spring, .summer, .autumn].contains(scene) {
                    let route = samples.map { Int(inward!.position($0).x.rounded()) }
                    precondition(routes.insert(route).inserted)
                }
                for effect in [inward!, outward!] {
                    let from = effect.connected ? socket : tip
                    let to = effect.connected ? tip : socket
                    precondition(near(effect.position(0), from) && near(effect.position(1), to))
                    precondition((effect.cardDelay >= SeasonalCharge.arrival) == effect.connected)
                    let end = CALayer()
                    effect.install(on: end, at: 0)
                    effect.install(on: end, at: SeasonalCharge.duration)
                    precondition(end.sublayers?.isEmpty != false)
                    let still = CALayer()
                    effect.install(on: still, at: SeasonalCharge.arrival)
                    let leader = still.sublayers!.last!
                    precondition(near(leader.position, to) && leader.opacity > 0.7)
                    guard port == .magSafe else { continue }
                    // A palette change cannot pass this test. Require actual
                    // seasonal artwork, independent tracks and no bolt layers.
                    let stage = CALayer()
                    let start = CACurrentMediaTime()
                    effect.install(on: stage)
                    let pieces = stage.sublayers!
                    precondition(required.isSubset(of: Set(pieces.compactMap { $0.name })))
                    for layer in pieces {
                        precondition(!(layer is CAShapeLayer) && layer.contents != nil && layer.opacity == 0)
                        let group = layer.animation(forKey: "charge") as! CAAnimationGroup
                        precondition(
                            group.duration > 0
                                && group.beginTime + group.duration - start <= SeasonalCharge.duration + 0.02)
                        let opacity = group.animations![1] as! CAKeyframeAnimation
                        let alpha = opacity.values! as! [Double]
                        precondition(alpha.first == 0 && alpha.last == 0 && alpha.max()! > 0)
                    }
                    let group = pieces.last!.animation(forKey: "charge") as! CAAnimationGroup
                    let path = group.animations!.first as! CAKeyframeAnimation
                    let points = path.values! as! [Point]
                    precondition(near(points.first!, from) && near(points.last!, to))
                }
            }
        }
        print("Seasonal charging art, motion, both directions, all four ports and Classic passed")
    }
}
