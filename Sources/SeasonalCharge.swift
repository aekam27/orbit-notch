import AppKit

/// All seasonal charging effects use the same finite Core Animation playback.
/// Only Classic goes through the lightning renderers. Points start at the upper
/// left of the display, with an exact port and camera contact in both directions.
final class SeasonalCharge {
    static let duration = 1.72
    static let arrival = 0.98
    let scene: Landscape
    let connected: Bool
    let port: Point
    let tip: Point
    let scale: Double
    private let side: Double
    var cardDelay: Double { connected ? Self.arrival + 0.025 : 0.26 }

    init?(_ scene: Landscape, port: Point, tip: Point, connected: Bool) {
        guard scene != .classic else { return nil }
        self.scene = scene
        self.port = port
        self.tip = tip
        self.connected = connected
        side = tip.x > port.x ? 1 : -1
        scale = min(1.35, max(0.65, hypot(tip.x - port.x, tip.y - port.y) / 1190))
    }

    func position(_ phase: Double) -> Point {
        let v = min(1, max(0, connected ? phase : 1 - phase))
        let u = v * (0.59 + 0.41 * v * (3 - 2 * v))
        let wave = sin(.pi * u)
        let wind = sin(2 * .pi * u)
        var x = u
        var y = u
        switch scene {
        case .winter, .christmas:
            // The snowbanks lean in opposite directions on either side of the gust.
            x += 0.145 * wind * wave
            y -= 0.052 * wind
        case .spring:
            x -= 0.13 * wave
            y += 0.065 * sin(3 * .pi * u) * wave
        case .summer:
            x = 0.28 * u + 0.72 * (1 - cos(.pi * 0.5 * u))
            y = 0.28 * u + 0.72 * sin(.pi * 0.5 * u)
        case .autumn:
            x += 0.082 * wave * sin(4 * .pi * u)
            y -= 0.075 * wave * cos(4 * .pi * u)
        case .newYear, .diwali: x -= 0.17 * wave
        case .holi: y -= 0.1 * wave
        case .valentine: x += 0.105 * wind
        case .halloween: y += 0.042 * sin(5 * .pi * u)
        case .classic: break
        }
        return Point(x: port.x + x * (tip.x - port.x), y: port.y + y * (tip.y - port.y))
    }

    func install(on root: CALayer, at time: Double? = nil) {
        let stage = SeasonStage(root, time, scale, Self.duration, "charge")
        let arrival = Self.arrival
        let direction = connected ? 1.0 : -1.0
        let tau = 2 * Double.pi
        func offset(_ point: Point, _ x: Double, _ y: Double) -> Point {
            Point(x: point.x + side * scale * x, y: point.y + scale * y)
        }
        func seed(_ i: Int, _ slot: Int) -> Double {
            let v = sin(Double(i * 71 + slot * 137 + 19)) * 7381.429
            return v - floor(v)
        }
        func along(_ count: Int, _ body: (Int, Double, Double) -> Void) {
            for i in 0..<count {
                let phase = (Double(i) + seed(i, 1)) / Double(count)
                body(i, phase, phase * arrival)
            }
        }
        // A traveller is the first object to leave the port and the first to
        // land. Loose material continues to drift after it arrives.
        func lead(_ art: SeasonArt, _ color: Int, _ d: Double, turns: Double, alpha: Double = 1) {
            stage.animate(art, color, d, 0, arrival + 0.30, steps: 44) { t in
                let u = min(1, t * (arrival + 0.30) / arrival)
                let size = 0.76 + 0.24 * sin(.pi * u)
                return SeasonPose(position(u), alpha, size, turns * tau * direction * u)
            }
        }
        func puff(_ color: Int, _ width: Double = 280) {
            for (phase, start) in [(0.0, 0.0), (1.0, arrival - 0.08)] {
                stage.animate(.mist, color, width, start, 0.52) { u in
                    SeasonPose(position(phase), 0.74 * (1 - u), 0.32 + 1.28 * sqrt(u))
                }
            }
        }
        // Flecks catch the light between the larger petals and leaves.
        if scene == .spring || scene == .autumn {
            let spring = scene == .spring
            along(25) { i, f, start in
                let a = tau * seed(i, 2)
                let color = spring ? 0xff6d97 : 0xff9919
                let mist = i.isMultiple(of: 4)
                stage.animate(mist ? .mist : .powder, color, mist ? 192 : 93, start, 0.58) { u in
                    let r = 15 + 86 * u
                    let pt = offset(position(f + u * 0.072), r * cos(a + u), r * sin(a + u) + 55 * u * u)
                    return SeasonPose(pt, (mist ? 0.37 : 0.67) * (1 - u), 0.72 + 0.58 * u, a + u)
                }
            }
        }
        switch scene {
        case .winter, .christmas:
            let holiday = scene == .christmas
            let ice = holiday ? 0xffcf63 : 0x47baff
            puff(ice, 330)
            // As the gust crosses the notch, snow continues to fall on both
            // sides of the camera, even after the power card has opened.
            for i in 0..<30 {
                let d = seed(i, 3)
                let x = (seed(i, 4) - 0.5) * 302
                let time = (connected ? arrival - 0.12 : 0) + seed(i, 2) * 0.155
                let crystal = i.isMultiple(of: 5)
                stage.animate(
                    crystal ? .flake : .bead, ice, (crystal ? 20 : 8) + 11 * d, time, 0.56 + seed(i, 5) * 0.26
                ) { u in
                    let sway = x * (0.68 + 0.65 * u) + 17 * sin(6.2 * u + Double(i))
                    return SeasonPose(
                        offset(tip, sway, 4 + (58 + 107 * d) * u), 0.95, 1 - 0.36 * u, Double(i) + 1.57 * u)
                }
            }
            // Clouds of fine grains slow in the air. Each depth moves at a
            // different speed, with gravity continuing even on the uphill leg.
            along(42) { i, f, start in
                let a = seed(i, 2) * tau
                let depth = seed(i, 3)
                let radius = 24 + depth * 112
                let cloud = i.isMultiple(of: 3)
                stage.animate(
                    cloud ? .mist : .powder, cloud ? 0x409dff : 0x659eff,
                    cloud ? 219 : 88 + 108 * depth, start, 0.47 + 0.38 * depth
                ) { u in
                    let r = radius * (0.12 + 0.88 * sin(u * 1.9))
                    let drift = a + u * 1.9
                    let pt = position(f + 0.067 * (1 - pow(1 - u, 3)))
                    let center = offset(pt, r * cos(drift), 0.6 * r * sin(drift) + 102 * u * u)
                    return SeasonPose(center, (cloud ? 0.44 : 0.94) * (1 - 0.81 * u), 0.58 + u, a + 0.44 * u)
                }
            }
            along(104) { i, f, start in
                let drift = seed(i, 3) * 2 - 1
                let z = seed(i, 5)
                let a = tau * seed(i, 4)
                let big = i % 4 == 0
                let ornament = holiday && i % 12 == 0
                let art: SeasonArt = ornament ? .ornament : (big ? (i % 8 == 0 ? .ice : .flake) : .bead)
                let color = ornament ? (i % 24 == 0 ? 0xf12747 : 0x00ba82) : (i % 3 == 0 ? ice : 0x318ef2)
                let diameter = big ? 18 + 34 * z : 6 + 15 * z
                stage.animate(art, color, diameter, start, 0.54 + 0.43 * z) { u in
                    let gust = (1 - pow(1 - u, 3))
                    let pt = position(f + 0.088 * gust)
                    let dx = drift * (27 + 161 * gust) + 27 * (sin(a + 5 * u) - sin(a))
                    let dy = sin(a) * (26 + 83 * gust) + u * u * (96 + 89 * z)
                    return SeasonPose(
                        offset(pt, dx, dy), 0.96, 1 - 0.26 * u, (ornament ? 0.2 : a) + drift * u * 1.7)
                }
            }
            // A small flurry fans out from the receiving edge.
            for i in 0..<16 {
                let a = Double(i) * 2.4
                let r = 68 + 124 * seed(i, 2)
                stage.animate(i % 3 == 0 ? .flake : .bead, ice, i % 3 == 0 ? 32 : 16, arrival - 0.055, 0.64) { u in
                    let fan = r * (1 - pow(1 - u, 2))
                    let x = connected ? cos(a) : abs(cos(a))
                    let y = connected ? abs(sin(a)) * 0.46 : -abs(sin(a))
                    return SeasonPose(offset(position(1), fan * x, fan * y + 43 * u * u), 1, 1 - u * 0.6, a + u)
                }
            }
            lead(.mist, ice, 176, turns: 0, alpha: 0.7)
            lead(holiday ? .star : .ice, ice, 85, turns: 0.42)
        case .spring:
            puff(0xff88b1)
            // Flowers open in sequence and release petals into the breeze.
            along(12) { i, f, start in
                let spot = position(f)
                let dx = (seed(i, 2) - 0.5) * 136
                stage.animate(.mist, 0xff6ea5, 160, start, 0.61) { u in
                    SeasonPose(offset(spot, dx * u, 12 * u), 0.4, 0.5 + u)
                }
                stage.animate(.blossom, i % 3 == 0 ? 0xff84c5 : 0xff407d, 44 + 24 * seed(i, 3), start, 0.68) { u in
                    let bloom = 1 - exp(-7 * u) * cos(9 * u)
                    return SeasonPose(
                        offset(spot, dx * (0.5 + u), -38 * u + 67 * u * u), 1, bloom, dx * 0.1 + u * 0.91)
                }
            }
            along(75) { i, f, start in
                let a = tau * seed(i, 5)
                let dx = (seed(i, 3) - 0.5) * 223
                let color = [0xff589a, 0xffa3b0, 0xf880d0, 0xffcbdd][i % 4]
                stage.animate(.petal, color, 13 + 24 * seed(i, 4), start, 0.6 + 0.3 * seed(i, 2)) { u in
                    let nt = f + 0.14 * (1 - pow(1 - u, 3))
                    let x = dx * sin(2 * u) + 50 * (sin(a + 5 * u) - sin(a))
                    let pt = offset(position(nt), x, 56 * cos(a) * sin(4 * u) + 120 * u * u)
                    return SeasonPose(pt, 1, 1 - 0.2 * u, a + 3 * u, 0.32 + 0.68 * abs(cos(a + 5 * u)))
                }
            }
            lead(.blossom, 0xff4d89, 78, turns: 0.28)
        case .summer:
            // A rising or setting sun, expanding sun dogs and glints that
            // lift into the air in small groups on either side of its arc.
            let sun = 0xffba27
            puff(sun, 390)
            along(11) { i, f, start in
                stage.animate(.mist, i % 3 == 0 ? 0xff8d24 : 0xffff86, 213, start, 0.49) { u in
                    SeasonPose(offset(position(f), 26 * u, -40 * u), 0.46 * (1 - u), 0.6 + u)
                }
            }
            along(72) { i, f, start in
                let flare = i % 4 == 0
                let depth = seed(i, 5)
                let dx = (seed(i, 4) - 0.5) * 330
                let palette = [0xffce43, 0xff8c15, 0xfcee68, 0x36f8ed]
                stage.animate(
                    flare ? .glint : .bead, palette[i % 4], flare ? 22 + 37 * depth : 10 + 17 * depth,
                    start, 0.41 + 0.46 * depth
                ) { u in
                    let lift = u * (1.7 - u)
                    let shine = 0.75 + 0.25 * cos(14 * u + Double(i))
                    let pt = offset(position(f), dx * lift + 19 * sin(7 * u), 58 * lift - 205 * u * u * depth)
                    return SeasonPose(pt, shine, shine * (1.2 - u * 0.54), u * 0.66)
                }
            }
            lead(.mist, sun, 285, turns: 0, alpha: 0.94)
            for i in 0..<5 {
                let birth = 0.205 * Double(i)
                stage.animate(.ring, 0xffdc58, 207, birth, 0.49) { u in
                    SeasonPose(position((birth + 0.49 * u) / arrival), 0.85 * (1 - u), 0.29 + u)
                }
            }
            lead(.sun, sun, 109, turns: 0.24)
        case .autumn:
            // Leaves bank, turn edge-on and dip under their own weight.
            puff(0xfa771f)
            let reds = [0xfa4224, 0xffb110, 0xda1c2d, 0xfc6a12, 0xfac643]
            along(77) { i, f, start in
                let a = seed(i, 3) * tau
                let z = seed(i, 4)
                let r = 42 + 102 * z
                let spin = i % 2 == 0 ? 1.0 : -1.0
                let leaf = i % 3 != 1
                let color = reds[i % reds.count]
                stage.animate(
                    leaf ? .maple : .bead, color, leaf ? 23 + 38 * z : 18, start, 0.53 + 0.42 * z, steps: 22
                ) {
                    u in
                    let curl = a + spin * u * 5.9
                    let radius = r * sin(u * 2.4)
                    let pt = position(f + u * (0.25 - 0.11 * u))
                    let at = offset(pt, radius * cos(curl), radius * sin(curl) * 0.58 + 147 * u * u)
                    return SeasonPose(
                        at, 1, 0.92 + 0.19 * sin(curl), curl + u * spin, 0.29 + 0.71 * abs(cos(6 * u + a)))
                }
            }
            lead(.maple, 0xff6920, 89, turns: 0.87)
        case .newYear, .holi:
            // Fireworks open radially in staggered shells. Holi uses soft,
            // overlapping clouds of pigment with a slower expansion.
            let powder = scene == .holi
            let colors =
                powder
                ? [0xff3e86, 0x11efd4, 0xffcc22, 0xd459ff, 0x269aff]
                : [0xffce53, 0x5acbff, 0xff5b95, 0xaf8bff, 0xffe880]
            for i in 0...5 {
                let f = Double(i) / 5
                let center = position(f)
                let color = colors[i % colors.count]
                stage.animate(.mist, color, 260, f * arrival, 0.52) { u in
                    SeasonPose(center, 0.6 * (1 - u), 0.2 + 1.27 * sqrt(u))
                }
                for j in 0..<20 {
                    let a = Double(j) * tau / 20 + f
                    let radius = (powder ? 44 : 111) + 91 * seed(j, i)
                    let art: SeasonArt = powder ? (j % 3 == 0 ? .powder : .mist) : (j % 4 == 0 ? .glint : .bead)
                    stage.animate(art, color, powder ? 135 : 21, f * arrival, 0.63) { u in
                        let r = radius * (1 - pow(1 - u, powder ? 1.7 : 3.6))
                        let pt = offset(center, r * cos(a), r * sin(a) + 54 * u * u)
                        return SeasonPose(pt, 1, powder ? 0.46 + u : 1.52 - u, a + u)
                    }
                }
            }
            lead(powder ? .powder : .star, 0xffdd69, 83, turns: 0.4)
        case .valentine, .diwali, .halloween:
            let hearts = scene == .valentine
            let bats = scene == .halloween
            let color = hearts ? 0xff3164 : (bats ? 0xff922e : 0xffb21a)
            puff(color)
            along(80) { i, f, start in
                let fly = i % 3 == 0
                let a = seed(i, 4) * tau
                let z = seed(i, 2)
                let art: SeasonArt = fly ? (hearts ? .heart : (bats ? .bat : .lamp)) : .glint
                let tint = bats && fly ? 0x935bef : color
                stage.animate(art, tint, fly ? 33 + 34 * z : 9 + 17 * z, start, 0.53 + 0.34 * z, steps: 24) { u in
                    let steer = sin(a) * (bats ? 235 : 143)
                    let x = steer * sin(2.6 * u) + 19 * sin(6 * u)
                    let y = bats ? 46 * sin(a + 9 * u) : 23 * cos(a) - 167 * u * u
                    let pt = offset(position(f + (bats ? 0.34 : 0.058) * u), x, y)
                    let beat = hearts ? 1 - 0.21 * cos(12 * u) : 1
                    let wings = bats && fly ? 0.75 + 0.25 * cos(34 * u + a) : 1
                    return SeasonPose(pt, 1, beat, 0.25 * sin(a + 5 * u), wings)
                }
            }
            lead(hearts ? .heart : (bats ? .moon : .lamp), color, 83, turns: 0)
        case .classic: break
        }
    }
}
