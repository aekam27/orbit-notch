import AppKit

// Small pieces of cutout art. Each distinct image is painted just once per
// gesture and shared by the moving layers, including on a Retina display.
enum SeasonArt: Int {
    case ice, flake, powder, blossom, petal, maple, sun, glint
    case heart, moon, bat, lamp, star, ornament, mist, bead, ring

    // Reuse the same drawings on the notch, on the charger and on wake.
    // Bound the cache even when the user previews every holiday in succession.
    private static let cache: NSCache<NSNumber, CGImage> = {
        let cache = NSCache<NSNumber, CGImage>()
        cache.totalCostLimit = 10 * 1024 * 1024
        return cache
    }()

    func image(tint hex: Int) -> CGImage? {
        let key = NSNumber(value: (rawValue << 24) | hex)
        if let image = Self.cache.object(forKey: key) { return image }
        let pixels = self == .powder ? 320 : 192
        let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let c = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let scale = Double(pixels) / 128
        c.scaleBy(x: scale, y: -scale)
        c.translateBy(x: 64, y: -64)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        let tint = Ink(hex: hex)
        let pearl = tint.blended(withFraction: 0.79, of: .white) ?? .white
        let shade = tint.blended(withFraction: 0.34, of: .black) ?? .black
        func p(_ x: Double, _ y: Double) -> Point { Point(x: x, y: y) }
        func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Ink) {
            c.setFillColor(color.cgColor)
            c.fillEllipse(in: .at(x, y, 2 * r, 2 * r))
        }
        func polygon(_ coordinates: [Point]) {
            c.addLines(between: coordinates)
            c.closePath()
        }
        func stroke(_ color: Ink, _ width: Double) {
            c.setStrokeColor(color.cgColor)
            c.setLineWidth(width)
            c.strokePath()
        }
        func radial(_ count: Int, _ draw: (Int) -> Void) {
            c.saveGState()
            for i in 0..<count {
                draw(i)
                c.rotate(by: 2 * .pi / Double(count))
            }
            c.restoreGState()
        }
        func paint(_ a: Ink, _ b: Ink, from: Double = -50, to: Double = 44) {
            let g = CGGradient(colorsSpace: rgb, colors: [a.cgColor, b.cgColor] as CFArray, locations: nil)!
            c.saveGState()
            c.clip()
            c.drawLinearGradient(
                g, start: p(-10, from), end: p(10, to),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        func glow(_ center: Ink, _ edge: Ink, _ r: Double) {
            let colors = [
                center.cgColor, edge.withAlphaComponent(0.42).cgColor, edge.withAlphaComponent(0).cgColor,
            ]
            let g = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: [0, 0.38, 1])!
            c.drawRadialGradient(
                g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: [])
        }
        func petal() {
            c.move(to: p(0, 1))
            c.addCurve(to: p(-6, -50), control1: p(-26, -12), control2: p(-24, -49))
            c.addLine(to: p(0, -44))
            c.addLine(to: p(6, -50))
            c.addCurve(to: p(0, 1), control1: p(26, -51), control2: p(24, -14))
            paint(.white, tint, from: -54, to: -7)
        }
        switch self {
        case .mist:
            glow(tint, tint, 64)
        case .bead:
            glow(pearl, tint, 64)
            dot(0, 0, 23, pearl)
        case .ring:
            c.addEllipse(in: .at(0, 0, 115, 115))
            stroke(pearl, 1.3)
        case .powder:
            // Separate grains of snow at three depths, with no connecting stroke.
            for i in 1...66 {
                let n = Double(i)
                let a = n * 2.39996 + 0.41 * sin(n * 1.238)
                let r = pow(n / 66, 0.72) * (42 + 17 * cos(n * 5.31))
                let k = 0.35 + 0.6 * abs(sin(4.03 * n))
                dot(r * cos(a), r * sin(a), 0.45 + 1.04 * k, (i % 3 == 0 ? shade : pearl).withAlphaComponent(k))
            }
        case .ice, .flake:
            glow(tint.withAlphaComponent(0.65), tint, 64)
            let lace = self == .ice
            func branches() {
                radial(6) { _ in
                    c.addLines(between: [p(0, 0), p(0, -51)])
                    for sign in [-1.0, 1] {
                        c.addLines(between: [p(0, -27), p(sign * 15, -41)])
                        if lace {
                            c.addLines(between: [p(0, -38), p(sign * 8, -46)])
                            c.addLines(between: [p(0, -22), p(sign * 13, -22), p(sign * 12, -9)])
                        }
                    }
                }
            }
            branches()
            stroke(shade, lace ? 7.4 : 10)
            branches()
            stroke(.white, lace ? 4.1 : 6.2)
            radial(6) { _ in
                if lace { dot(0, -51, 3.5, .white) }
                polygon([p(0, -7), p(5, -15), p(0, -26), p(-5, -15)])
                paint(.white, tint, from: -20, to: -6)
            }
            dot(0, 0, 7, pearl)
        case .petal:
            c.translateBy(x: 0, y: 36)
            c.scaleBy(x: 1.68, y: 1.58)
            petal()
        case .blossom:
            radial(5) { _ in
                petal()
                c.addLines(between: [p(0, -4), p(-2, -29)])
                stroke(pearl, 1.6)
            }
            dot(0, 0, 12, Ink(hex: 0xff607e))
            radial(10) { i in
                let d = i % 2 == 0 ? -17.0 : -12
                c.addLines(between: [p(0, 0), p(0, d)])
                stroke(.white, 1.4)
                dot(0, d, 2.7, Ink(hex: 0xffec90))
            }
            dot(0, 0, 5, Ink(hex: 0xffcf46))
        case .maple:
            c.addLines(between: [p(3, 18), p(-4, 55)])
            stroke(shade, 4)
            let lobe = [
                p(0, -56), p(11, -33), p(23, -40), p(18, -7), p(38, -26), p(40, -13), p(57, -16),
                p(50, 2), p(55, 6), p(27, 23), p(32, 33), p(0, 29),
            ]
            polygon(lobe + lobe.dropFirst().dropLast().reversed().map { p(-$0.x, $0.y) })
            paint(pearl, tint, from: -77, to: 9)
            polygon([
                p(0, -56), p(0, 29), p(32, 33), p(27, 23), p(55, 6), p(50, 2), p(57, -16), p(40, -13), p(38, -26),
                p(18, -7), p(23, -40), p(11, -33),
            ])
            paint(tint, shade, from: -10, to: 50)
            c.addLines(between: [p(0, 34), p(0, -44)])
            for side in [-1.0, 1] {
                c.addLines(between: [p(0, 20), p(40 * side, -6)])
                c.addLines(between: [p(0, 7), p(14 * side, -23)])
            }
            stroke(pearl.withAlphaComponent(0.78), 1.9)
        case .sun:
            glow(.white, tint, 64)
            radial(16) { i in
                c.addLines(between: [p(0, -36), p(0, i % 2 == 0 ? -54 : -43)])
                stroke(i % 2 == 0 ? pearl : tint, i % 2 == 0 ? 4.8 : 2.8)
            }
            dot(0, 0, 31, pearl)
            c.addEllipse(in: .at(0, 0, 56, 56))
            paint(.white, tint, from: -25, to: 25)
        case .glint:
            glow(pearl, tint, 64)
            c.move(to: p(0, -56))
            radial(4) { _ in c.addQuadCurve(to: p(56, 0), control: p(4, -4)) }
            c.setFillColor(pearl.cgColor)
            c.fillPath()
        case .star:
            let points = (0..<10).map { i in
                let a = Double(i) * .pi / 5
                let r = i % 2 == 0 ? 54.0 : 24
                return p(r * sin(a), -r * cos(a))
            }
            polygon(points)
            paint(.white, tint)
            radial(5) { _ in
                polygon([.zero, p(0, -54), p(14, -19)])
                paint(tint, shade, from: -55, to: 10)
            }
        case .heart:
            c.move(to: p(0, 48))
            c.addCurve(to: p(0, -25), control1: p(-103, -14), control2: p(-31, -70))
            c.addCurve(to: p(0, 48), control1: p(31, -70), control2: p(103, -14))
            paint(pearl, tint, from: -53, to: 16)
            dot(-24, -24, 6, pearl)
        case .moon:
            c.move(to: p(29, -46))
            c.addCurve(to: p(43, 35), control1: p(-72, -64), control2: p(-52, 93))
            c.addCurve(to: p(29, -46), control1: p(-10, 36), control2: p(-13, -22))
            paint(pearl, tint)
        case .bat:
            for sign in [-1.0, 1] {
                c.saveGState()
                c.scaleBy(x: sign, y: 1)
                c.move(to: p(0, 34))
                c.addLine(to: p(0, -14))
                c.addLine(to: p(9, -25))
                c.addLine(to: p(11, -10))
                c.addQuadCurve(to: p(60, -33), control: p(34, -38))
                c.addQuadCurve(to: p(48, 7), control: p(42, -13))
                c.addQuadCurve(to: p(24, 18), control: p(26, -3))
                c.addQuadCurve(to: p(0, 34), control: p(8, 9))
                paint(tint, Ink(hex: 0x160a33))
                dot(4, -4, 2.7, Ink(hex: 0xffc058))
                c.restoreGState()
            }
        case .lamp:
            glow(pearl, tint, 64)
            c.move(to: p(3, -55))
            c.addCurve(to: p(0, 6), control1: p(8, -31), control2: p(34, -10))
            c.addCurve(to: p(3, -55), control1: p(-27, 0), control2: p(-11, -34))
            paint(tint, pearl, from: -46, to: -6)
            c.move(to: p(-52, 5))
            c.addCurve(to: p(52, 5), control1: p(-37, 58), control2: p(36, 58))
            paint(tint, Ink(hex: 0xae1a13), from: 3, to: 38)
            c.addLines(between: [p(-52, 5), p(52, 5)])
            stroke(pearl, 6)
        case .ornament:
            c.addEllipse(in: .at(0, -43, 18, 24))
            stroke(Ink(hex: 0xffd074), 4)
            dot(0, 6, 42, shade)
            c.addEllipse(in: .at(0, 4, 81, 80))
            paint(pearl, tint, from: -43, to: 8)
            c.addLines(between: [p(-39, 1), p(39, 1)])
            stroke(Ink(hex: 0xffdf83), 9)
            dot(-16, -15, 6, pearl)
        }
        guard let result = c.makeImage() else { return nil }
        Self.cache.setObject(result, forKey: key, cost: result.bytesPerRow * result.height)
        return result
    }
}

struct SeasonMotif {
    let main: SeasonArt
    let small: SeasonArt
    let primary: Int
    let secondary: Int
    init(_ main: SeasonArt, _ small: SeasonArt, _ primary: Int, _ secondary: Int) {
        self.main = main
        self.small = small
        self.primary = primary
        self.secondary = secondary
    }
}

extension Landscape {
    var motif: SeasonMotif? {
        switch self {
        case .winter: return SeasonMotif(.ice, .flake, 0x49baff, 0x369bff)
        case .spring: return SeasonMotif(.blossom, .petal, 0xff4589, 0xff9bc9)
        case .summer: return SeasonMotif(.sun, .glint, 0xffb723, 0xff9038)
        case .autumn: return SeasonMotif(.maple, .maple, 0xff5712, 0xffbc29)
        case .christmas: return SeasonMotif(.star, .ornament, 0xffcc5e, 0xf31944)
        case .halloween: return SeasonMotif(.moon, .bat, 0xff9921, 0x9d64ff)
        case .newYear: return SeasonMotif(.star, .glint, 0xffd156, 0xff65a6)
        case .valentine: return SeasonMotif(.heart, .heart, 0xff275b, 0xff88bd)
        case .holi: return SeasonMotif(.powder, .mist, 0xff4188, 0x00e4e0)
        case .diwali: return SeasonMotif(.lamp, .glint, 0xffb51d, 0xff8f29)
        case .classic: return nil
        }
    }
}
