import AppKit
import QuartzCore

// Scene coordinates start at the upper left of the built-in panel. Paths and
// particles converge just inside the physical camera edge. The same paths and
// timing drive both the compositor and the offscreen preview.
struct DisplayMotion {
    let cue: DisplayCue
    let size: CGSize
    let tip: Point
    init(_ cue: DisplayCue, _ size: CGSize, _ tip: Point) {
        self.cue = cue
        self.size = size
        self.tip = tip
    }
    func install(on layer: CALayer, at seconds: Double? = nil) {
        let painter = Stage(layer, cue.duration, seconds)
        let w = size.width
        let h = size.height
        let x = tip.x
        let y = tip.y
        let scale = max(0.72, min(1.3, w / 1512))
        func p(_ a: Double, _ b: Double) -> Point { Point(x: a, y: b) }
        let gold = Ink(hex: 0xffbd62)
        let peach = Ink(hex: 0xff806c)
        let mint = Ink(hex: 0x67ffce)
        let blue = Ink(hex: 0x56caff)
        let lilac = Ink(hex: 0xafa0ff)
        // A small final reflection on the glass just below the camera.
        func land(_ tint: Ink, _ arrival: Double, _ force: Double = 1) {
            let pt = p(x, y + 3)
            for (width, height, amount) in [(370.0, 134.0, 0.40), (188, 32, 0.64), (55, 12, 0.88)] {
                let light = painter.glow(pt, width * scale, height * scale, tint)
                painter.track(
                    light, "opacity",
                    [
                        (0, 0), (arrival - 0.14, 0), (arrival, amount * force),
                        (arrival + 0.075, amount * 0.63 * force), (1, 0),
                    ])
                painter.track(
                    light, "transform.scale",
                    [(0, 0.28), (arrival - 0.14, 0.28), (arrival + 0.055, 1.04), (1, 0.2)])
            }
        }
        func rise() {
            let tint = gold
            // Luminous curved horizon rises off the lower bezel, then
            // contracts from the two sides to a single point under the lens.
            for i in 0...2 {
                let n = Double(i)
                let t = 0.035 * n
                let settle = 0.70 + t
                let amp = h * (0.218 + n * 0.049)
                let left = p(-w * 0.11, amp)
                let right = p(w * 1.11, amp)
                let center = p(x, 0)
                var arch = Stage.curve(left, p(0.08 * w, 0.056 * h), p(x - w * 0.25, 0), center)
                arch += Stage.curve(center, p(x + w * 0.25, 0), p(w * 0.92, 0.056 * h), right)
                let track = painter.group()
                let color = i == 0 ? tint : (i == 1 ? peach : lilac)
                let factors: [(Double, Double)] =
                    i == 0
                    ? [(86, 0.025), (41, 0.044), (19, 0.09), (7, 0.25), (2.1, 1)] : [(15, 0.06), (1.1, 0.65)]
                for (b, a) in factors {
                    let brush = painter.stroke(
                        arch, b * scale, b < 2.5 && i == 0 ? Ink(hex: 0xffefcc) : color, inside: track)
                    brush.opacity = Float(a)
                    painter.track(
                        brush, "strokeStart",
                        [(0, 0), (0.21 + t, 0), (0.42 + t, 0.13), (0.59 + t, 0.37), (settle, 0.5), (1, 0.5)])
                    painter.track(
                        brush, "strokeEnd",
                        [(0, 1), (0.21 + t, 1), (0.42 + t, 0.87), (0.59 + t, 0.63), (settle, 0.5), (1, 0.5)])
                }
                if i == 0 {
                    _ = painter.glow(center, w * 1.45, h * 0.47, color, inside: track, opacity: 0.23)
                    _ = painter.glow(center, w * 0.68, 112, peach, inside: track, opacity: 0.36)
                    _ = painter.glow(center, 161, 27, tint, inside: track, opacity: 0.86)
                }
                painter.track(
                    track, "position.y",
                    [
                        (0, h * 1.05), (0.055 + t, h * 1.015), (0.28 + t, h * 0.70), (0.53 + t, h * 0.23),
                        (settle, y), (1, y),
                    ])
                painter.track(
                    track, "opacity",
                    [(0, 0), (0.14 + t, 0.9), (settle - 0.035, 0.92), (settle + 0.055, 0), (1, 0)])
            }
            for j in 0..<24 {
                let d = Double(j)
                let u = (d + 0.5) / 24
                let path = Stage.curve(
                    p(w * u, h + 6), p(w * u, h * 0.77), p(x + (u - 0.5) * w * 0.84, h * 0.36), tip)
                painter.spark(
                    path, j % 2 == 0 ? gold : .white, 0.12 + 0.04 * sin(d * 4), 0.7 + 0.056 * cos(d * 3.4),
                    2.5 + 1.7 * cos(d))
            }
        }

        switch cue {
        case .lidUp:
            rise()
            land(gold, 0.75)
        case .login:
            // The original edge sweep starts at the bottom center. Two independent
            // trails round the glass corners and meet directly under the camera.
            let frost = Ink(hex: 0xc4efff)
            for side: Double in [-1, 1] {
                let color = side < 0 ? blue : mint
                painter.trail(
                    edgePath(side: side, inset: 5), color, 0.025, 0.74, 0.51, 0.92, scale * 2.15, glow: true)
                painter.trail(edgePath(side: side, inset: 10), frost, 0.071, 0.775, 0.29, 0.64, scale * 0.95)
                for i in 0..<9 {
                    let offset = Double(i)
                    let path = edgePath(side: side, inset: 13 + offset * 1.58)
                    painter.spark(
                        path, color, 0.05 + offset * 0.012, 0.72 + offset * 0.009,
                        (i % 3 == 0 ? 4 : 2) * scale)
                }
            }
            land(mint, 0.76)
        }
    }

    /// One half of the perimeter, in top-down screen points. The final bend dips below
    /// the physical cutout so the last part stays visible as the two beams converge.
    func edgePath(side: Double, inset: Double) -> [Point] {
        let radius = 40.0
        let outer = side < 0 ? inset : size.width - inset
        let bottom = size.height - inset
        let corner = outer - side * radius
        var points = [Point(x: tip.x, y: bottom), Point(x: corner, y: bottom)]
        for j in 1...20 {
            let angle = Double(j) * .pi / 40
            points.append(Point(x: corner + side * radius * sin(angle), y: bottom - radius + radius * cos(angle)))
        }
        points.append(Point(x: outer, y: inset + radius))
        for j in 1...20 {
            let angle = Double(j) * .pi / 40
            points.append(Point(x: corner + side * radius * cos(angle), y: inset + radius - radius * sin(angle)))
        }
        let shoulder = Point(x: tip.x + side * 156, y: inset)
        points += Stage.curve(
            shoulder, Point(x: tip.x + side * 96, y: inset),
            Point(x: tip.x + side * 138, y: tip.y + 6),
            Point(x: tip.x + side * 73, y: tip.y + 6))
        points.append(tip)
        return points
    }
}

private struct Stage {
    let root: CALayer
    let seconds: Double
    let instant: Double?
    init(_ root: CALayer, _ length: Double, _ t: Double?) {
        self.root = root
        seconds = length
        instant = t.map { max(0, min(1, $0 / length)) }
    }
    func group() -> CALayer {
        let l = CALayer()
        l.anchorPoint = .zero
        l.frame = root.bounds
        root.addSublayer(l)
        return l
    }
    func track(_ l: CALayer, _ key: String, _ values: [(Double, Double)]) {
        guard let first = values.first else { return }
        if let instant {
            var v = first.1
            for (a, b) in zip(values, values.dropFirst()) where instant >= a.0 {
                v = a.1 + (b.1 - a.1) * min(1, (instant - a.0) / max(0.0001, b.0 - a.0))
            }
            l.setValue(v, forKeyPath: key)
            return
        }
        let a = CAKeyframeAnimation(keyPath: key)
        a.duration = seconds
        a.keyTimes = values.map { NSNumber(value: $0.0) }
        a.values = values.map { $0.1 }
        a.isRemovedOnCompletion = false
        a.fillMode = .both
        l.add(a, forKey: key)
    }
    static func curve(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> [Point] {
        var path = [Point]()
        for i in 0...60 {
            let t = Double(i) / 60.0
            let s = 1 - t
            let f = s * s * s
            let g = 3 * s * s * t
            let h = 3 * s * t * t
            let j = t * t * t
            path.append(Point(x: a.x * f + b.x * g + c.x * h + d.x * j, y: a.y * f + b.y * g + c.y * h + d.y * j))
        }
        return path
    }
    func travel(_ l: CALayer, _ path: [Point], _ start: Double, _ end: Double) {
        guard let first = path.first, let last = path.last else { return }
        var dist = [0.0]
        var cumulative = 0.0
        for (p, q) in zip(path, path.dropFirst()) {
            cumulative += hypot(q.x - p.x, q.y - p.y)
            dist.append(cumulative)
        }
        let total = max(0.001, cumulative)
        let stamps = dist.map { start + (end - start) * ($0 / total) }
        track(
            l, "position.x",
            [(0, Double(first.x))] + Array(zip(stamps, path.map { Double($0.x) })) + [(1, Double(last.x))])
        track(
            l, "position.y",
            [(0, Double(first.y))] + Array(zip(stamps, path.map { Double($0.y) })) + [(1, Double(last.y))])
    }
    func glow(_ pt: Point, _ w: Double, _ h: Double, _ color: Ink, inside: CALayer? = nil, opacity: Float = 1)
        -> CALayer
    {
        let l = CAGradientLayer()
        l.type = .radial
        l.frame = .at(pt.x, pt.y, w, h)
        l.startPoint = Point(x: 0.5, y: 0.5)
        l.endPoint = Point(x: 1, y: 1)
        l.colors = [
            Ink.white.cgColor, color.cgColor, color.withAlphaComponent(0.34).cgColor,
            color.withAlphaComponent(0.09).cgColor, color.withAlphaComponent(0).cgColor,
        ]
        l.locations = [0, 0.11, 0.39, 0.68, 1]
        l.opacity = opacity
        (inside ?? root).addSublayer(l)
        return l
    }
    func stroke(_ pts: [Point], _ width: Double, _ tint: Ink, inside: CALayer? = nil) -> CAShapeLayer {
        let layer = CAShapeLayer()
        let line = CGMutablePath()
        line.addLines(between: pts)
        let box = line.boundingBoxOfPath.insetBy(dx: -width - 1, dy: -width - 1)
        layer.frame = box
        var offset = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        layer.path = line.copy(using: &offset)
        layer.contentsScale = root.contentsScale
        layer.fillColor = nil
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.strokeColor = tint.cgColor
        layer.lineWidth = width
        (inside ?? root).addSublayer(layer)
        return layer
    }
    func spark(_ path: [Point], _ tint: Ink, _ start: Double, _ end: Double, _ radius: Double) {
        let l = glow(path[0], radius * 3.55, radius * 3.55, tint, opacity: 0)
        travel(l, path, start, end)
        track(
            l, "opacity",
            [(0, 0), (start, 0), (start + 0.09, 0.88), (end - 0.026, 0.92), (end + 0.045, 0), (1, 0)])
        track(l, "transform.scale", [(0, 0.46), (start, 0.46), (end - 0.1, 1.06), (end, 0.44), (1, 0.4)])
    }
    func trail(
        _ path: [Point], _ color: Ink, _ begin: Double, _ end: Double, _ len: Double, _ alpha: Double,
        _ width: Double, glow bright: Bool = false
    ) {
        let widths: [(Double, Double)] =
            bright ? [(17, 0.045), (8, 0.085), (3.6, 0.26), (1.7, 0.66), (0.76, 1)] : [(1, 1)]
        for (factor, weight) in widths {
            let tint = factor < 1 ? (color.blended(withFraction: 0.75, of: .white) ?? .white) : color
            let l = stroke(path, width * factor, tint)
            let strength = weight * alpha
            track(
                l, "opacity",
                [(0, 0), (begin, 0), (begin + 0.074, strength), (end, strength), (end + 0.12, 0), (1, 0)])
            track(l, "strokeEnd", [(0, 0), (begin, 0), (end, 1), (1, 1)])
            track(l, "strokeStart", [(0, 0), (begin + len * (end - begin), 0), (end + 0.11, 1), (1, 1)])
        }
        if bright {
            let point = glow(path[0], width * 31, width * 31, color, opacity: 0)
            travel(point, path, begin, end)
            track(
                point, "opacity",
                [(0, 0), (begin, 0), (begin + 0.09, alpha), (end, alpha), (end + 0.06, 0), (1, 0)])
        }
    }
}
