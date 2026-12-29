import AppKit

extension Landscape {
    static let duration = 1.85
    var palette: (sky: Ink, horizon: Ink, accent: Ink) {
        let colors: (Int, Int, Int)
        switch self {
        case .spring: colors = (0x654582, 0xffb6bd, 0xffacca)
        case .summer: colors = (0x007995, 0xffd88d, 0x74e5cb)
        case .autumn: colors = (0x893d40, 0xffc066, 0xffb16a)
        case .winter: colors = (0x142c55, 0x7edbe2, 0xa8e5ff)
        case .newYear: colors = (0x141136, 0x785ab5, 0xffd679)
        case .valentine: colors = (0x90204a, 0xffabb4, 0xff97ac)
        case .holi: colors = (0x6234bb, 0xff845d, 0x79f7e6)
        case .diwali: colors = (0x331445, 0xcd571c, 0xffcf70)
        case .halloween: colors = (0x251341, 0xf48c42, 0xff9b4b)
        case .christmas: colors = (0x073939, 0x69bca8, 0xffcf8b)
        case .classic: colors = (0x141417, 0x35353b, 0xffffff)
        }
        return (Ink(hex: colors.0), Ink(hex: colors.1), Ink(hex: colors.2))
    }

    var symbol: String {
        switch self {
        case .spring: return "camera.macro"
        case .summer: return "sun.max.fill"
        case .autumn: return "leaf.fill"
        case .winter: return "snowflake"
        case .newYear: return "sparkles"
        case .valentine: return "heart.fill"
        case .holi: return "paintpalette.fill"
        case .diwali: return "flame.fill"
        case .halloween: return "moon.stars.fill"
        case .christmas: return "tree.fill"
        case .classic: return "calendar"
        }
    }

    /// Draw at point resolution. Every flake and ray is a function of the same
    /// bounded phase, so a still frame is reproducible at either display scale.
    func draw(in box: Box, phase: Double) {
        Paint.save {
            NSBezierPath(roundedRect: box, xRadius: 14, yRadius: 14).addClip()
            let c = NSGraphicsContext.current!.cgContext
            c.translateBy(x: box.minX, y: box.minY)
            c.scaleBy(x: box.width / 121, y: box.height / 78)
            let sky = Box(x: 0, y: 0, width: 121, height: 78)
            let p = palette
            Paint.gradient(sky, [p.sky, p.horizon], 90)
            if self == .classic {
                Paint.symbol("calendar", 60, 39, 32, .white)
                return
            }
            let t = CGFloat(phase)
            let night = self == .winter || self == .christmas || self == .halloween
            let sun = night ? Ink(hex: 0xfff4d4) : Ink(hex: 0xffdf85)
            let horizon = 31 + pow(1 - t, 3) * 15
            if self != .newYear && self != .diwali && self != .holi {
                for d: CGFloat in [52, 39, 28] {
                    Paint.pill(.at(86, horizon, d, d), sun.withAlphaComponent(0.10))
                }
                Paint.pill(.at(86, horizon, 21, 21), sun)
            }
            func polygon(_ points: [Point], _ color: Ink) {
                let path = NSBezierPath()
                path.move(to: points[0])
                for pt in points.dropFirst() { path.line(to: pt) }
                path.close()
                color.setFill()
                path.fill()
            }
            let ground = Ink(hex: self == .summer ? 0x00394e : (self == .autumn ? 0x451621 : 0x11132d))
            for layer in 0...2 {
                var ridge = [Point(x: 0, y: 78)]
                for x in stride(from: 0, through: 126, by: 3) {
                    let a = CGFloat(x) * 0.073 + CGFloat(layer) * 3.2 + 0.45 * (1 - t)
                    let y = CGFloat(43 + layer * 11) + 5 * sin(a) + 2 * sin(2.5 * a)
                    ridge.append(Point(x: CGFloat(x), y: y))
                }
                ridge.append(Point(x: 126, y: 78))
                polygon(ridge, ground.withAlphaComponent(0.38 + 0.29 * CGFloat(layer)))
            }
            if self == .summer {
                for i in 0..<7 {
                    let x = 86 + sin(CGFloat(i) + 4 * t) * 4
                    Paint.pill(.at(x, 51 + CGFloat(i * 3), CGFloat(18 - 2 * i), 1), p.horizon)
                }
            } else if night || self == .autumn || self == .spring {
                for (x, h) in [(8, 25), (25, 43), (41, 31), (110, 20)] {
                    let apex = CGFloat(70 - h)
                    let mid = CGFloat(x)
                    Paint.line(Point(x: mid, y: apex + 8), Point(x: mid, y: 74), ground, 2)
                    if self == .autumn || self == .spring {
                        for j in 0..<8 {
                            let a = CGFloat(j) * 2.4
                            let fill =
                                self == .autumn
                                ? Ink(hex: j.isMultiple(of: 2) ? 0xbc3f22 : 0xf27620)
                                : Ink(hex: j.isMultiple(of: 2) ? 0xf585a8 : 0xffbdcf)
                            Paint.pill(.at(mid + cos(a) * 7, apex + 9 + sin(a) * 7, 13, 13), fill)
                        }
                    } else {
                        for j in 0..<3 {
                            let y = apex + CGFloat(j * 8)
                            let d = CGFloat(6 + 3 * j)
                            polygon(
                                [.init(x: mid, y: y), .init(x: mid - d, y: y + 15), .init(x: mid + d, y: y + 15)],
                                ground)
                            if self == .christmas {
                                Paint.pill(
                                    .at(mid + (j.isMultiple(of: 2) ? 2 : -3), y + 9, 3, 3),
                                    j == 1 ? .systemRed : sun)
                            }
                        }
                    }
                }
            }
            if self == .diwali {
                for i in 0...2 {
                    let x = CGFloat(24 + 36 * i)
                    let y: CGFloat = i == 1 ? 47 : 56
                    Paint.pill(.at(x, y - 10, 33, 33), sun.withAlphaComponent(0.19))
                    Paint.symbol("flame.fill", x + sin(t * 14) * (1 - t), y - 11, 17, sun)
                    Paint.pill(.at(x, y, 28, 10), Ink(hex: 0xef692b))
                    Paint.line(.init(x: x - 14, y: y - 3), .init(x: x + 14, y: y - 3), p.accent, 2)
                }
            }
            let colors = [p.accent, Ink(hex: 0xff628d), Ink(hex: 0x71eeec), Ink(hex: 0xffda75)]
            if self == .newYear || self == .holi {
                for i in 0...2 {
                    let u = min(1, max(0, (t - CGFloat(i) * 0.14) * 1.42))
                    let x = CGFloat(24 + 35 * i)
                    let y: CGFloat = i == 1 ? 24 : 40
                    for j in 0..<18 {
                        let a = CGFloat(j) * .pi / 9
                        let r = CGFloat(13 + j % 3 * 4) * (1 - pow(1 - u, 3))
                        let tip = Point(x: x + cos(a) * r, y: y + sin(a) * r + 4 * u * u)
                        let color = colors[(self == .holi ? j : i) % 4]
                        if self == .holi {
                            Paint.pill(.at(tip.x, tip.y, 6, 6), color.withAlphaComponent(0.75))
                        } else {
                            Paint.line(.init(x: x + cos(a) * r * 0.44, y: y + sin(a) * r * 0.44), tip, color, 0.85)
                            Paint.pill(.at(tip.x, tip.y, 2.6, 2.6), .white)
                        }
                    }
                }
                return
            }
            let badge = SeasonalBadge(self)
            for i in 0..<18 {
                let sign: CGFloat = self == .diwali || self == .valentine ? -1 : 1
                let x = CGFloat(i * 31 % 113 + 4) + 4 * sin(4 * t + CGFloat(i))
                let y = (CGFloat(i * 41 % 74) + 78 + sign * 38 * t).truncatingRemainder(dividingBy: 78)
                switch self {
                case .spring, .autumn, .valentine, .halloween:
                    if i.isMultiple(of: 2) {
                        let drift = self == .autumn ? 6 * sin(t * 6 + Double(i)) : 0
                        badge?.miniature(
                            at: Point(x: x + drift, y: y), index: self == .halloween ? i + 1 : i / 2, progress: t)
                    }
                case .winter where i.isMultiple(of: 4), .christmas where i.isMultiple(of: 4):
                    badge?.miniature(at: Point(x: x, y: y), index: i / 4, progress: t)
                default:
                    let d = CGFloat(1 + i % 3)
                    Paint.pill(.at(x, y, d, d), night ? .white : p.accent)
                }
            }
        }
    }
}
