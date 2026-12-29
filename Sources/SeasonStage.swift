import AppKit

struct SeasonPose {
    var point: Point
    var opacity: Double
    var size: Double
    var angle: Double
    var tilt: Double
    init(_ point: Point, _ opacity: Double = 1, _ size: Double = 1, _ angle: Double = 0, _ tilt: Double = 1) {
        self.point = point
        self.opacity = opacity
        self.size = size
        self.angle = angle
        self.tilt = tilt
    }
    var transform: CATransform3D {
        CATransform3DScale(CATransform3DMakeRotation(angle, 0, 0, 1), size * tilt, size, 1)
    }
}

// The stage plays finite effects or compact activity loops. A fixed time samples the same movement
// for snapshots. Live effects play on the compositor without a frame timer.
struct SeasonStage {
    let root: CALayer
    let time: Double?
    let scale: Double
    let duration: Double
    let key: String
    let clock: Double

    init(_ root: CALayer, _ time: Double?, _ scale: Double, _ duration: Double, _ key: String) {
        self.root = root
        self.time = time
        self.scale = scale
        self.duration = duration
        self.key = key
        self.clock = root.convertTime(CACurrentMediaTime(), from: nil)
    }

    func animate(
        _ art: SeasonArt, _ color: Int, _ diameter: Double, _ start: Double, _ length: Double,
        steps: Int = 14, repeats: Bool = false, _ sample: (Double) -> SeasonPose
    ) {
        let span = min(length, duration - start)
        guard span > 0 else { return }
        if let time, time <= start || time >= start + span { return }
        let layer = CALayer()
        let d = diameter * scale
        layer.name = String(describing: art)
        layer.bounds = .at(d / 2, d / 2, d, d)
        layer.contents = art.image(tint: color)
        layer.opacity = 0
        root.addSublayer(layer)
        func pose(_ u: Double) -> SeasonPose {
            var value = sample(u)
            if repeats { return value }
            let f = min(1, u * 7, (1 - u) * 3.3)
            value.opacity *= f * f * (3 - 2 * f)
            return value
        }
        if let time {
            let frame = pose((time - start) / span)
            layer.position = frame.point
            layer.opacity = Float(frame.opacity)
            layer.transform = frame.transform
            return
        }
        let frames = (0...steps).map { pose(Double($0) / Double(steps)) }
        let path = CAKeyframeAnimation(keyPath: "position")
        path.values = frames.map { NSValue(point: $0.point) }
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = frames.map { $0.opacity }
        let turn = CAKeyframeAnimation(keyPath: "transform")
        turn.values = frames.map { NSValue(caTransform3D: $0.transform) }
        let group = CAAnimationGroup()
        group.animations = [path, opacity, turn]
        group.duration = span
        if repeats { group.repeatCount = .infinity }
        group.beginTime = clock + start
        layer.add(group, forKey: key)
    }

}
