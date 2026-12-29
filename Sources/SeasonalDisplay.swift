import AppKit

/// Opening the lid reveals a scene across the hinge. Login forms a much
/// smaller moving illustration beneath the camera. Both end at the notch.
struct SeasonalDisplay {
    let scene: Landscape
    let cue: DisplayCue
    let size: CGSize
    let tip: Point
    let motif: SeasonMotif
    let scale: Double

    init?(_ scene: Landscape, _ cue: DisplayCue, _ size: CGSize, _ tip: Point) {
        guard let motif = scene.motif else { return nil }
        self.scene = scene
        self.motif = motif
        self.cue = cue
        self.size = size
        self.tip = tip
        scale = min(1.4, max(0.6, min(size.width / 1512, size.height / 930)))
    }

    // Stable variations keep the preview, the tests and live playback in sync.
    private func seed(_ i: Int, _ n: Int) -> Double {
        let v = sin(Double(i * 31 + n * 113 + 7)) * 5821.239
        return v - floor(v)
    }
    private func ease(_ t: Double) -> Double {
        let u = min(1, max(0, t))
        return u * u * (3 - 2 * u)
    }
    private func offset(_ origin: Point, _ x: Double, _ y: Double) -> Point {
        Point(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    func install(on layer: CALayer, at time: Double? = nil) {
        let stage = SeasonStage(layer, time, scale, cue.duration, cue.rawValue)
        switch cue {
        case .lidUp:
            switch scene {
            case .winter, .christmas: flurry(stage)
            case .spring: blossom(stage)
            case .summer: sunrise(stage)
            case .autumn: leaves(stage)
            case .newYear, .holi: fireworks(stage)
            default: lanterns(stage)
            }
        case .login:
            gather(stage)
        }
        // The last few pieces fall clear of the cutout, then dissolve.
        let landing = cue == .lidUp ? 1.08 : 1.02
        stage.animate(.mist, motif.primary, 216, landing - 0.13, 0.57) { u in
            SeasonPose(tip, 0.74 * (1 - u), 0.34 + 1.2 * sqrt(u), 0, 1.6)
        }
        for i in 0..<17 {
            let x = (seed(i, 1) - 0.5) * 376
            let d = seed(i, 2)
            let shape: SeasonArt = i % 3 == 0 ? motif.small : .bead
            stage.animate(shape, motif.secondary, i % 3 == 0 ? 27 : 14, landing - 0.06 + 0.06 * d, 0.51) { u in
                let pt = offset(tip, x * (1 - pow(1 - u, 3)), (49 + 77 * d) * u)
                return SeasonPose(pt, 1, 1 - 0.38 * u, x * u * 0.009)
            }
        }
    }

    // Three depths of snow. The wind first lifts a whole bank off the bottom
    // edge and then draws it inward. The loose grains fall behind it.
    private func flurry(_ stage: SeasonStage) {
        let festive = scene == .christmas
        for i in 0..<168 {
            let v = (Double(i) + seed(i, 1)) / 168
            let side = v * 2 - 1
            let depth = seed(i, 2)
            let start = 0.19 * seed(i, 3) + 0.074 * (1 - abs(side))
            let phi = 6.28 * seed(i, 4)
            let powder = i % 4 == 0
            let fog = i % 11 == 1
            let ornament = festive && i % 9 == 3
            let crystal = i % 3 == 0
            let asset: SeasonArt =
                fog
                ? .mist : powder ? .powder : ornament ? .ornament : crystal ? (i % 2 == 0 ? .ice : .flake) : .bead
            let tint =
                ornament
                ? (i % 2 == 0 ? 0xff285b : 0x13cd89) : (festive ? 0xffde91 : i % 2 == 0 ? 0x5cdfff : 0x549eff)
            let width =
                fog ? 317 : powder ? 136 + 97 * depth : (crystal || ornament ? 23 + 47 * depth : 8 + 17 * depth)
            stage.animate(asset, tint, width, start, 1.24 + 0.12 * depth, steps: 28) { u in
                let lift = ease((u + 0.05) / 0.79)
                let gather = ease((u - 0.34) / 0.51)
                let t = sin(.pi * lift)
                let x =
                    side * size.width * 0.53 * (1 - gather) + scale * (74 * sin(phi + 5 * u) + 47 * cos(7 * u)) * t
                let y =
                    (size.height - tip.y + 38) * (1 - lift) + scale * t
                    * (155 * cos(side * 4 + u * 4) + 97 * (depth - 0.5))
                let pt = Point(x: tip.x + x, y: tip.y + y + scale * ease((u - 0.70) / 0.30) * (51 + 109 * depth))
                let angle = ornament ? 0.3 * sin(12 * u + phi) : phi + u * side * 3.2
                return SeasonPose(
                    pt, (fog ? 0.28 : 0.98) * (1 - ease((u - 0.66) / 0.28)), 1 - 0.58 * gather, angle)
            }
        }
    }

    // Buds open in pairs up a curved arch. They stay rooted while the
    // petals detach, float past one another and descend independently.
    private func blossom(_ stage: SeasonStage) {
        for sign in [-1.0, 1] {
            for i in 0..<19 {
                let v = Double(i) / 18
                let arch = 0.45 * (1 - pow(v, 2.0)) + 0.021 * sin(v * 4 * .pi)
                let origin = Point(
                    x: tip.x + sign * size.width * arch,
                    y: tip.y + (size.height - tip.y) * (1 - v) * (1 - v * 0.41))
                let start = 0.01 + v * 0.99
                let r = seed(i, sign > 0 ? 1 : 2)
                stage.animate(.mist, 0xff6f9a, 184, start, 0.48) { u in
                    SeasonPose(origin, 0.45, 0.22 + u)
                }
                stage.animate(.blossom, i % 3 == 0 ? 0xff87c1 : motif.primary, 52 + r * 52, start, 0.58) { u in
                    SeasonPose(origin, 1, 1 - exp(-7 * u) * cos(9 * u), 3 * r + sign * 0.48 * u)
                }
                for j in 0..<3 {
                    let a = seed(i, j + 3) * 6.28
                    let push = sign * (52 + 126 * seed(j, i))
                    stage.animate(.petal, j == 0 ? 0xff5795 : motif.secondary, 22 + 20 * r, start + 0.08, 0.74) {
                        u in
                        let pt = offset(
                            origin, -push * u + 47 * (sin(a + u * 5) - sin(a)), 49 * sin(u * 4 + a) + 159 * u * u)
                        return SeasonPose(
                            pt, 1, 1 - 0.27 * u, a + u * sign * 3.7, 0.27 + 0.73 * abs(cos(a + 6 * u)))
                    }
                }
            }
        }
    }

    private func sunrise(_ stage: SeasonStage) {
        // The sun lifts off the water. Moving horizontal glints beneath it
        // get progressively shorter as the horizon approaches the camera.
        func sun(_ seconds: Double) -> Point {
            let u = ease((seconds + 0.03) / 1.16)
            return Point(
                x: tip.x + scale * 156 * sin(Double.pi * u), y: tip.y + (size.height - tip.y + 29) * (1 - u))
        }
        for i in 0..<6 {
            let start = Double(i) * 0.157
            stage.animate(.ring, 0xffc728, 624, start, 0.56, steps: 22) { u in
                SeasonPose(sun(start + u * 0.56), 0.6 * (1 - u), 0.2 + u)
            }
        }
        for i in 0..<88 {
            let z = seed(i, 1)
            let a = seed(i, 2) * 6.28
            let start = seed(i, 3) * 0.86
            let star = i % 4 == 0
            let tint = i % 3 == 0 ? 0x37e6ed : 0xffc447
            stage.animate(star ? .glint : .bead, tint, star ? 57 : 16, start, 0.54) { u in
                let pt = sun(start + u * 0.54)
                let radius = (0.3 + z * 0.68) * (pt.y - tip.y + 265)
                let x = cos(a) * radius * 0.75
                let y = (0.13 + 0.43 * z) * radius + scale * 44 * sin(6 * u + a)
                return SeasonPose(
                    Point(x: pt.x + x, y: pt.y + y), 0.91, 1 - 0.5 * u, star ? u * 0.5 : 0, star ? 1 : 5 + 12 * z)
            }
        }
        for (asset, d, alpha) in [(SeasonArt.mist, 590.0, 0.72), (.sun, 207, 1)] {
            stage.animate(asset, motif.primary, d, 0, 1.42, steps: 40) { u in
                SeasonPose(sun(u * 1.42), alpha, 1 - 0.81 * ease((u - 0.42) / 0.43), u * 1.42)
            }
        }
    }

    private func leaves(_ stage: SeasonStage) {
        let colors = [0xff6b09, 0xffbb1e, 0xf53c25, 0xc71c32, 0xf68c16]
        for i in 0..<112 {
            let z = seed(i, 1)
            let angle = 6.28 * seed(i, 3)
            let spin = i % 2 == 0 ? 1.0 : -1.0
            let side = seed(i, 4) * 2 - 1
            let leaf = i % 3 != 2
            let art: SeasonArt = leaf ? .maple : (i % 5 == 2 ? .mist : .powder)
            stage.animate(art, colors[i % 5], leaf ? 33 + 48 * z : 148, 0.28 * seed(i, 5), 1.32, steps: 34) { u in
                let p = ease(u / 0.83)
                let a = angle + spin * u * 7.5
                let r = (34 + z * 164) * sin(.pi * p)
                let wind = side * 0.46 * (1 - p) + 0.17 * sin(p * 7) * sin(.pi * p)
                let x = tip.x + size.width * wind + scale * r * cos(a)
                let y =
                    tip.y + (size.height - tip.y + 46) * (1 - p) + scale
                    * (r * 0.68 * sin(a) + 85 * ease((u - 0.76) / 0.24))
                return SeasonPose(
                    Point(x: x, y: y), (leaf ? 1 : 0.41) * (1 - ease((u - 0.62) / 0.35)),
                    (0.87 + 0.21 * cos(a)) * (1 - 0.63 * p), a, 0.21 + 0.79 * abs(sin(9 * u + angle)))
            }
        }
    }

    private func fireworks(_ stage: SeasonStage) {
        let paint = scene == .holi
        let colors = [0x42dcff, 0xff4b87, 0xffab27, 0x9966ff, 0x29ffba, 0xff5386, 0xffd94a]
        for (i, x) in [-0.35, 0.37, -0.21, 0.19, -0.10, 0.08, 0.0].enumerated() {
            let start = 0.05 + 0.15 * Double(i)
            let spot = Point(x: tip.x + size.width * x, y: tip.y + (size.height - tip.y) * (6 - Double(i)) * 0.132)
            for j in 0..<24 {
                let a = Double(j) * Double.pi / 12
                let d = 93 + 160 * seed(i, j)
                let art: SeasonArt = paint ? (j % 2 == 0 ? .mist : .powder) : (j % 3 == 0 ? .glint : .bead)
                stage.animate(art, colors[i], paint ? 181 : 34, start, 0.62) { u in
                    let r = d * (1 - pow(1 - u, paint ? 2 : 3))
                    let pt = offset(spot, r * cos(a), r * sin(a) + 91 * u * u)
                    return SeasonPose(pt, 0.96, paint ? 0.41 + u : 1.22 - u, a, paint ? 1 : 3 - 2 * u)
                }
            }
        }
    }

    private func lanterns(_ stage: SeasonStage) {
        let bats = scene == .halloween
        let hearts = scene == .valentine
        for i in 0..<92 {
            let z = seed(i, 3)
            let a = 6.28 * seed(i, 4)
            let side = (seed(i, 6) - 0.5) * 0.98
            let main = i % 3 == 0
            let art: SeasonArt = bats ? (i == 0 ? .moon : .bat) : (main ? motif.main : motif.small)
            let d = bats ? (i == 0 ? 144 : 35 + 43 * z) : (main ? 61 + 35 * z : 23 + 17 * z)
            stage.animate(
                art, (bats ? i == 0 : main) ? motif.primary : motif.secondary, d, seed(i, 5) * 0.35, 1.25,
                steps: 36
            ) { u in
                let p = ease(u / 0.85)
                let sway =
                    sin(.pi * p)
                    * (bats ? sin(10 * u + a) * 143 : hearts ? sin(u * 5 + a) * 116 : sin(4 * u + a) * 67)
                let x = tip.x + size.width * side * (1 - p) + scale * sway
                let y = tip.y + (size.height - tip.y + 36) * (1 - p)
                let beat = hearts ? 0.9 + 0.18 * sin(15 * u + a) : 1
                let flap = art == .bat ? 0.74 + 0.26 * cos(45 * u + a) : 1
                return SeasonPose(
                    Point(x: x, y: y), 1 - ease((u - 0.66) / 0.29), beat * (1 - 0.65 * p), 0.17 * sin(9 * u + a),
                    flap)
            }
        }
    }

    // On unlock the small pieces resolve into an emblem before it folds
    // into the camera. Each shape is defined in local coordinates.
    private func gather(_ stage: SeasonStage) {
        let center = offset(tip, 0, 219)
        let tau = Double.pi * 2
        let snow = scene == .winter
        let wind = scene == .autumn
        let sunny = scene == .summer
        let count = snow ? 72 : 48
        for i in 0..<count {
            let a = Double(i) * tau / Double(count)
            let depth = seed(i, 1)
            var dx = cos(a) * 165
            var dy = sin(a) * 132
            var art = motif.small
            var d = 19 + 18 * depth
            var color = motif.secondary
            switch scene {
            case .winter:
                // Six arms of a snow crystal with paired side branches.
                let angle = Double(i / 12) * tau / 6
                let j = i % 12
                let along = j < 8 ? 51 + Double(j) * 22 : (j < 10 ? 126.0 : 171.0)
                let across = j < 8 ? 0.0 : (j % 2 == 0 ? 25.0 : -25.0)
                dx = along * cos(angle) - across * sin(angle)
                dy = along * sin(angle) + across * cos(angle)
                art = j == 7 || j == 3 ? .flake : .bead
                d = art == .flake ? 42 : 21
            case .spring:
                let r = 105 + 49 * cos(5 * a)
                dx = r * cos(a)
                dy = r * sin(a)
                if i % 4 == 0 {
                    art = .blossom
                    color = motif.primary
                    d = 56
                }
            case .summer:
                let r = i % 2 == 0 ? 151.0 : 105.0
                dx = r * cos(a)
                dy = r * sin(a)
                if i % 2 == 1 { art = .bead }
            case .autumn:
                let r = 56 + Double(i) * 3.9
                dx = r * cos(a * 2.4)
                dy = 0.59 * r * sin(a * 2.4)
                color = i % 3 == 0 ? 0xf52e18 : (i % 2 == 0 ? 0xeb6a15 : motif.secondary)
                d = 24 + 30 * depth
            case .valentine:
                dx = 173 * pow(sin(a), 3)
                dy = -10 * (13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a))
            case .christmas:
                let r = Double(i) / 47
                dx = 190 * r * sin(8 * a)
                dy = 248 * r - 113
                color = i % 2 == 0 ? 0x00dd88 : motif.secondary
            case .diwali:
                if i % 4 == 0 {
                    art = .lamp
                    d = 51
                }
                dy = 144 - 199 * pow(cos(a), 2)
            case .halloween: dy += 41 * sin(a * 4)
            case .newYear, .holi:
                color = [0xfc5865, 0xfeae20, 0x1ee2fc, 0xbc6dff][i % 4]
                dx *= 0.4 + depth
                dy *= 0.4 + depth
                if scene == .holi { d = 128 }
            case .classic: break
            }
            let begin = seed(i, 3) * 0.12
            let edge = i % 2 == 0 ? -1.0 : 1.0
            let start = Point(
                x: tip.x + edge * size.width * (0.21 + 0.32 * depth),
                y: tip.y + size.height * (0.04 + 0.49 * seed(i, 2)))
            stage.animate(art, color, d, begin, 1.19, steps: 30) { u in
                let settle = ease(u / 0.45)
                let fold = ease((u - 0.65) / 0.28)
                let turning = wind || snow || sunny || scene == .spring
                let curl = turning ? (wind ? 5.1 : snow ? 0.56 : 1.12) * (1 - u) + fold * 0.52 : 0
                let px = (dx * cos(curl) - dy * sin(curl)) * (1 - fold)
                let py = (dx * sin(curl) + dy * cos(curl)) * (1 - fold)
                let x = start.x + (center.x - start.x) * settle + scale * px * settle
                let y = start.y + (center.y - start.y) * settle + scale * py * settle - 219 * scale * fold
                let tilt = wind ? 0.2 + 0.8 * abs(cos(8 * u + a)) : 1
                return SeasonPose(
                    Point(x: x, y: y), 1 - ease((u - 0.61) / 0.27), 1 - 0.65 * fold,
                    wind ? a + 7 * u : (turning ? u + a : 0.14 * sin(a + 4 * u)), tilt
                )
            }
        }
        if sunny {
            for i in 0..<3 {
                stage.animate(.ring, 0xffbb3d, 403, 0.22 + 0.12 * Double(i), 0.61) { u in
                    SeasonPose(center, 0.88 * (1 - u), 0.29 + u)
                }
            }
        }
        for (art, d) in [(SeasonArt.mist, 340.0), (motif.main, sunny ? 154 : 123)] {
            stage.animate(art, motif.primary, d, 0.23, 1.12, steps: 28) { u in
                let close = ease((u - 0.45) / 0.36)
                let pt = offset(center, 0, -219 * close)
                let scale = (1 - exp(-9 * u) * cos(8 * u)) * (1 - 0.83 * close)
                let angle = snow || sunny || scene == .spring || wind ? 1.61 * u : 0
                return SeasonPose(pt, art == .mist ? 0.58 : 1, scale, angle)
            }
        }
    }
}
