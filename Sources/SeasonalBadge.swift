import AppKit

/// Small scenes stay inside the existing wings and leave the cutout, text,
/// measured audio bars and interaction targets clear.
struct SeasonalBadge {
    let scene: Landscape
    let motif: SeasonMotif
    private var tau: Double { 2 * .pi }

    init?(_ scene: Landscape) {
        guard let motif = scene.motif else { return nil }
        self.scene = scene
        self.motif = motif
    }

    private func stamp(_ art: SeasonArt, _ tint: Int, _ diameter: Double, _ pose: SeasonPose) {
        guard pose.opacity > 0, pose.size > 0, let c = NSGraphicsContext.current?.cgContext,
            let image = art.image(tint: tint)
        else { return }
        let d = diameter * pose.size
        c.saveGState()
        c.translateBy(x: pose.point.x, y: pose.point.y)
        c.rotate(by: pose.angle)
        c.scaleBy(x: pose.tilt, y: -1)
        c.setAlpha(pose.opacity)
        c.interpolationQuality = .high
        c.draw(image, in: .at(0, 0, d, d))
        c.restoreGState()
    }

    private func piece(_ i: Int) -> (SeasonArt, Int) {
        switch scene {
        case .holi: return (.bead, [0xff4286, 0x12eed4, 0xee83ff, 0xffc52f][i % 4])
        case .autumn: return (.maple, [0xf45115, 0xffbe2e, 0xff3423][i % 3])
        case .winter: return (.flake, motif.secondary)
        case .christmas: return i % 2 == 0 ? (.ornament, 0xff3030) : (.star, motif.primary)
        default: return i % 2 == 0 ? (motif.main, motif.primary) : (motif.small, motif.secondary)
        }
    }

    func miniature(at point: Point, index: Int, progress: Double) {
        let (art, color) = piece(index)
        let angle = Double(index) + progress * (scene == .autumn ? 4.2 : 1.9)
        let turn = scene == .halloween || scene == .valentine ? sin(angle) * 0.23 : angle
        let tilt = scene == .autumn ? 0.36 + 0.64 * abs(cos(angle)) : 1.0
        stamp(art, color, 8 + Double(index % 5), SeasonPose(point, 1, 1, turn, tilt))
    }

    // The preview draws a sample in the current context. A persistent activity
    // uses the same paths on the compositor with no new display link.
    enum Activity { case coding, music, meter }
    func activity(at center: Point, for activity: Activity, clock: Double = 0, on layer: CALayer? = nil) {
        let meter = activity == .meter
        let music = activity == .music
        let period = meter ? 1.82 : music ? 1.62 : 2.36
        let stage = layer.map { SeasonStage($0, nil, 1, period, "activity") }
        let count = meter ? 2 : music ? 6 : 7
        for i in 0..<count {
            let k = Double(i)
            let (art, color) = piece(i)
            let diameter = meter ? 10.0 : music ? (i % 2 == 0 ? 13 : 8) : (i % 2 == 0 ? 16.0 : 11.0)
            func sample(_ u: Double) -> SeasonPose {
                let phase = (u + k * 0.382).truncatingRemainder(dividingBy: 1)
                let a = phase * tau
                let col = (k - 3) * 8.1
                var x = meter ? (i == 0 ? -15.6 : 15.6) : col
                var y = 5.7 * sin(a)
                var angle = 0.15 * sin(a)
                var size = 0.82 + 0.18 * cos(a)
                var alpha = 1.0
                var tilt = 1.0
                switch scene {
                case .winter, .christmas:
                    if !meter { x += 2.5 * sin(a) }
                    y = 22 * phase - 11
                    angle = art == .ornament ? angle : a * 0.5
                    alpha = pow(max(0, sin(a * 0.5)), 0.56)
                case .spring, .valentine:
                    let open = (cos(a) + 1) / 2
                    size = 0.38 + 0.71 * open
                    y = 5 * cos(k * 2.2) + 3 * sin(a)
                    angle = scene == .spring ? a : angle
                case .summer, .newYear:
                    if !meter {
                        let orbit = tau * (u + k / 6)
                        x = i == 0 ? 0 : 23 * cos(orbit)
                        y = i == 0 ? 0 : 7 * sin(orbit)
                        size = i == 0 ? 1.3 : 0.48 + 0.28 * sin(orbit)
                    }
                    angle = a
                case .autumn, .halloween:
                    y = 6.1 * cos(a)
                    angle = scene == .autumn ? a : angle
                    tilt = 0.29 + 0.71 * abs(cos(2 * a))
                case .diwali, .holi:
                    y = 10 - 20 * phase
                    alpha = sin(.pi * phase)
                case .classic: break
                }
                if music {
                    // The decorative meter dances in staggered pairs. Live bars
                    // are always measured separately and keep their six heights.
                    x = Double(i / 2 - 1) * 11.3
                    let beat = 0.5 + 0.5 * sin(2 * tau * u - Double(i / 2) * 1.21)
                    y = i % 2 == 0 ? -1 - 6 * beat : 4.7 + 3.1 * beat
                    alpha = i % 2 == 0 ? 1 : 0.50 + 0.40 * beat
                    size = 0.79 + 0.26 * beat
                }
                return SeasonPose(Point(x: center.x + x, y: center.y + y), alpha, size, angle, tilt)
            }
            if let stage {
                stage.animate(art, color, diameter, 0, period, steps: 60, repeats: true, sample)
            } else {
                let phase = clock / period
                stamp(art, color, diameter, sample(phase - floor(phase)))
            }
        }
    }

    // A paired device draws the artwork inward. Disconnection and completed
    // actions fling it outward. The device glyph and status remain readable.
    func burst(at center: Point, x: Double, y: Double, progress u: Double, inward: Bool = false) {
        guard u > 0, u < 1 else { return }
        let p = inward ? 1 - u : u
        let gauge = y > 24
        let radius = gauge ? 1.0 : min(1, 0.46 + 0.54 * (1 - pow(1 - p, 2)))
        let n = x > 25 ? 6 : 4
        for i in 0..<n {
            let k = Double(i)
            let (art, color) = piece(i)
            let phase = k * tau / Double(n)
            var a = phase + 0.34 * p
            var drift = 0.0
            var turn = 0.22 * sin(phase + p * 6)
            var size = 1.0
            var tilt = 1.0
            switch scene {
            case .winter, .christmas:
                a = phase + 0.16 * sin(p * 6 + k)
                drift = (p - 0.5) * y * 0.74
                if art == .flake { turn = a + p * 1.7 }
            case .spring, .valentine:
                size = 0.73 + 0.32 * sin(p * 8 + k)
                if art == .petal { turn = a + p * 2.1 }
            case .summer, .newYear, .holi:
                a = phase
                size = 0.82 + 0.25 * cos(p * 13 + k)
                turn = p
            case .autumn, .halloween:
                a = phase + p * 2.7
                tilt = 0.38 + 0.62 * abs(cos(k + p * 9))
                turn = art == .maple ? a + 2 * p : turn
            case .diwali: drift = -p * y * 0.6
            case .classic: break
            }
            let point: Point
            if gauge {
                let orbit = phase + p * 1.26
                point = Point(x: center.x + x * cos(orbit), y: center.y + (y + 4) * sin(orbit))
            } else {
                let side = i.isMultiple(of: 2) ? -1.0 : 1.0
                let row = Double(i / 2) - Double(n / 2 - 1) * 0.5
                let dx = x * radius * (0.74 + 0.26 * cos(a))
                let dy = row * y * 0.68 + sin(a) * y * 0.25 + drift * 0.63
                point = Point(x: center.x + side * max(dx, min(13, 0.74 * x)), y: center.y + dy)
            }
            let alpha = min(1, sin(.pi * u) * 1.55)
            let diameter = min(13, x * 0.46) * (i % 3 == 0 ? 1 : 0.72)
            stamp(art, color, diameter, SeasonPose(point, alpha, size, turn, tilt))
        }
    }

    // The record carries a small trail along its outer groove. It uses the
    // same rotation clock as playback so the art holds still during pause.
    func groove(_ center: Point, _ radius: Double, _ phase: Double) {
        for i in 0..<5 {
            let (art, color) = piece(i)
            let a = phase * 0.87 + Double(i) * tau / 5
            let r = radius + 1.7 * sin(a * 4)
            let at = Point(x: center.x + r * cos(a), y: center.y + r * sin(a))
            stamp(art, color, 11.8, SeasonPose(at, 0.94, 1, a))
        }
    }
}
