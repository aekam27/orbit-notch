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
        for scene in Landscape.allCases {
            let choice = Appearance(pinned: scene, southern: true, holidays: false)
            choice.write(store)
            precondition(Appearance.read(store) == choice && choice.scene(on: date("2026-12-25")) == scene)
            precondition(NSImage(systemSymbolName: scene.symbol, accessibilityDescription: nil) != nil)
            for flipped in [true, false] {
                let layer = CALayer()
                scene.scatter(on: layer, from: Point(x: 400, y: 32), height: 700, flipped: flipped, duration: 1)
                let dots = layer.sublayers ?? []
                precondition(dots.count == (scene == .classic ? 0 : 14))
                for dot in dots {
                    precondition(dot.contents != nil && dot.opacity == 0)
                    let animation = dot.animation(forKey: "season")!
                    precondition(animation.duration > 0 && animation.duration <= 1)
                }
            }
        }
        Appearance().write(store)
        precondition(Appearance.read(store) == Appearance())
        print("Local days, hemispheres, holidays, preferences and finite effect checks passed")
    }
}
