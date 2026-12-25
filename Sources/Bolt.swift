import AppKit
import QuartzCore

// One set of paths per connection. Keep every kink still while the charge
// moves, then retract the tail into the destination.
struct Bolt {
    static let arrival = 0.46
    static let lifetime = 1.06
    private struct Noise {
        var seed: UInt64
        mutating func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 32) / Double(UInt32.max) * 2 - 1
        }
        mutating func split(_ a: Point, _ b: Point, _ depth: Int, _ jitter: CGFloat, into vertices: inout [Point])
        {
            if depth == 0 {
                vertices.append(b)
                return
            }
            let x = b.x - a.x
            let y = b.y - a.y
            let offset = jitter * next() / max(1, hypot(x, y))
            let ratio = 0.5 + 0.11 * next()
            let m = Point(x: a.x + x * ratio - y * offset, y: a.y + y * ratio + x * offset)
            split(a, m, depth - 1, jitter * 0.56, into: &vertices)
            split(m, b, depth - 1, jitter * 0.56, into: &vertices)
        }
    }
    private struct Stroke {
        var path: CGPath
        var birth: Double
        var weight: CGFloat
    }

    let start: Point
    let target: Point
    private let trunk: Stroke
    private let forks: [Stroke]
    private static let teal = Ink(hex: 0x2df5d1)
    private static let blue = Ink(hex: 0x0099ff)

    init(from point: Point, to end: Point, seed: UInt64, returning: Bool = false) {
        start = returning ? end : point
        target = returning ? point : end
        var rng = Noise(seed: seed)
        let dx = end.x - point.x
        let dy = end.y - point.y
        let span = hypot(dx, dy)
        let side = dx > 0 ? 1.0 : -1.0
        var spine = [point]
        // A sweeping diagonal with three sharp switchbacks, mirrored for USB-C.
        let anchors: [(Double, Double)] = [
            (0.16, 0.11), (0.22, 0.29), (0.36, 0.35), (0.335, 0.445),
            (0.58, 0.57), (0.555, 0.63), (0.82, 0.78), (0.916, 0.9), (1, 1),
        ]
        for (i, v) in anchors.enumerated() {
            var p = Point(x: point.x + dx * v.0, y: point.y + dy * v.1)
            if i != anchors.count - 1 {
                p.x += rng.next() * span * 0.026
                p.y += rng.next() * span * 0.018
            }
            let a = spine.last ?? point
            let distance = hypot(a.x - p.x, a.y - p.y)
            rng.split(a, p, distance > span * 0.15 ? 5 : 4, distance * 0.116, into: &spine)
        }
        func path(_ points: [Point]) -> CGPath {
            let line = CGMutablePath()
            line.addLines(between: points)
            return line
        }
        if returning { spine.reverse() }
        trunk = Stroke(path: path(spine), birth: 0, weight: 1)
        var length = [0.0]
        var total = 0.0
        for (a, b) in zip(spine, spine.dropFirst()) {
            total += hypot(b.x - a.x, b.y - a.y)
            length.append(total)
        }
        var twigs = [Stroke]()
        for (index, ratio) in [0.084, 0.175, 0.246, 0.31, 0.44, 0.525, 0.64, 0.705, 0.825, 0.91].enumerated() {
            guard total > 0, let i = length.firstIndex(where: { $0 >= ratio * total }) else { continue }
            let root = spine[i]
            let radius = span * (0.092 + 0.04 * rng.next())
            let angle = index.isMultiple(of: 2) ? -1.6 + 0.4 * rng.next() : -0.05 + 0.32 * rng.next()
            let tip = Point(x: root.x + side * radius * cos(angle), y: root.y + radius * sin(angle))
            var twig = [root]
            rng.split(root, tip, 4, radius * 0.225, into: &twig)
            let birth = length[i] / total
            twigs.append(Stroke(path: path(twig), birth: birth, weight: 0.48))
            if index % 3 == 1 {
                let tip2 = Point(
                    x: twig[7].x + side * radius * 0.46 * cos(angle + 0.8),
                    y: twig[7].y + radius * 0.46 * sin(angle + 0.8))
                var fork = [twig[7]]
                rng.split(twig[7], tip2, 3, radius * 0.061, into: &fork)
                twigs.append(Stroke(path: path(fork), birth: birth + 0.06, weight: 0.28))
            }
        }
        forks = twigs
    }

    // Keyframes run on the compositor. A fixed time renders a still for tests.
    func install(on root: CALayer, at time: Double? = nil) {
        let end = Self.arrival
        func animate(_ layer: CALayer, _ key: String, _ keys: [(Double, Double)]) {
            if let time {
                var result = keys[0].1
                for (a, b) in zip(keys, keys.dropFirst()) where time >= a.0 {
                    result = a.1 + (b.1 - a.1) * min(1, (time - a.0) / (b.0 - a.0))
                }
                layer.setValue(result, forKeyPath: key)
                return
            }
            let anim = CAKeyframeAnimation(keyPath: key)
            anim.values = keys.map { $0.1 }
            anim.keyTimes = keys.map { NSNumber(value: $0.0 / Self.lifetime) }
            anim.duration = Self.lifetime
            anim.isRemovedOnCompletion = false
            anim.fillMode = .both
            layer.add(anim, forKey: key)
        }
        func draw(_ line: Stroke, _ width: Double, _ color: Ink, _ alpha: Double) {
            let branch = line.birth > 0
            let layer = CAShapeLayer()
            layer.frame = root.bounds
            layer.contentsScale = root.contentsScale
            layer.path = line.path
            layer.strokeColor = color.cgColor
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.lineWidth = width * line.weight
            layer.opacity = 0
            root.addSublayer(layer)
            if branch {
                let t = line.birth * end
                animate(layer, "strokeEnd", [(0, 0), (t, 0), (t + 0.094, 1), (Self.lifetime, 1)])
                animate(
                    layer, "opacity",
                    [
                        (0, 0), (t, 0), (t + 0.045, alpha), (t + 0.14, alpha * 0.62), (t + 0.34, 0),
                        (Self.lifetime, 0),
                    ])
            } else {
                animate(layer, "strokeEnd", [(0, 0), (end, 1), (Self.lifetime, 1)])
                animate(
                    layer, "strokeStart",
                    [(0, 0), (0.49, 0), (0.62, 0.21), (0.84, 0.86), (0.94, 1), (Self.lifetime, 1)])
                animate(
                    layer, "opacity",
                    [(0, 0), (0.045, alpha), (end, alpha), (0.66, alpha * 0.56), (0.93, 0), (Self.lifetime, 0)])
            }
        }
        func glow(_ center: Point, _ radius: Double, _ color: Ink, _ t: Double, _ peak: Double) {
            let layer = CAGradientLayer()
            layer.type = .radial
            layer.frame = .at(center.x, center.y, radius * 2, radius * 2)
            layer.startPoint = Point(x: 0.5, y: 0.5)
            layer.endPoint = Point(x: 1, y: 1)
            layer.colors = [
                Ink.white.cgColor, color.withAlphaComponent(0.6).cgColor, color.withAlphaComponent(0.0).cgColor,
            ]
            layer.locations = [0, 0.24, 1]
            layer.opacity = 0
            root.addSublayer(layer)
            animate(
                layer, "opacity",
                [(0, 0), (t, 0), (t + 0.085, peak), (t + 0.34, peak * 0.52), (t + 0.57, 0), (Self.lifetime, 0)])
            animate(
                layer, "transform.scale",
                [(0, 0.2), (t, 0.2), (t + 0.14, 0.92), (t + 0.57, 1.36), (Self.lifetime, 1.36)])
        }
        let back = start.y < target.y
        let cool = back ? Ink(hex: 0x843bea) : Self.blue
        let edge = back ? Ink(hex: 0xff6984) : Self.teal
        let core = back ? Ink(hex: 0xffc298) : Ink(hex: 0x96fffb)
        glow(start, 82, edge, 0.003, 0.87)
        for fork in forks {
            draw(fork, 8, cool, 0.16)
            draw(fork, 2.2, Ink(hex: 0xabffff), 0.83)
        }
        draw(trunk, 40, cool, 0.04)
        draw(trunk, 23, cool, 0.095)
        draw(trunk, 12, cool, 0.18)
        draw(trunk, 7, edge, 0.38)
        draw(trunk, 3.7, core, 0.88)
        draw(trunk, 1.9, .white, 1)
        // A bright travelling head follows the same arc-length clock as the bolt.
        let head = CAGradientLayer()
        head.type = .radial
        head.bounds = Box(x: 0, y: 0, width: 83, height: 83)
        head.startPoint = Point(x: 0.5, y: 0.5)
        head.endPoint = Point(x: 1, y: 1)
        head.colors = [
            Ink.white.cgColor, edge.withAlphaComponent(0.56).cgColor, cool.withAlphaComponent(0).cgColor,
        ]
        head.locations = [0, 0.255, 1]
        head.position = target
        head.opacity = 0
        root.addSublayer(head)
        if let time {
            var points = [Point]()
            trunk.path.applyWithBlock { points.append($0.pointee.points[0]) }
            let pairs = zip(points, points.dropFirst())
            let lengths = pairs.map { hypot($0.x - $1.x, $0.y - $1.y) }
            var d = min(1, max(0, time / end)) * lengths.reduce(0, +)
            for ((a, b), len) in zip(pairs, lengths) {
                if d <= len {
                    head.position = Point(x: a.x + (b.x - a.x) * d / len, y: a.y + (b.y - a.y) * d / len)
                    break
                }
                d -= len
            }
        } else {
            let travel = CAKeyframeAnimation(keyPath: "position")
            travel.path = trunk.path
            travel.duration = end
            travel.calculationMode = .paced
            head.add(travel, forKey: "flight")
        }
        animate(head, "opacity", [(0, 0), (0.035, 1), (end, 1), (end + 0.14, 0), (Self.lifetime, 0)])
        glow(target, 156, back ? Ink(hex: 0xffb233) : Motion.green, end - 0.09, 0.88)
    }
}
