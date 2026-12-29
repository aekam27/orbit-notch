import AppKit

extension Motion {
    static func energyTint(_ status: Battery) -> Ink {
        if status.plugged { return green }
        switch status.level {
        case ...10: return Ink(hex: 0xff4e5f)
        case ...20: return Ink(hex: 0xff764c)
        case ...30: return Ink(hex: 0xffa54f)
        case ...40: return Ink(hex: 0xffcc63)
        default: return ice
        }
    }

    // The outer scale shows the precise value. The meniscus inside settles
    // as the circle lands, with two layers of liquid moving at different speeds.
    static let reservoirDuration = 1.6
    static func reservoir(
        _ status: Battery, _ center: Point, _ radius: CGFloat, _ age: Double, still: Bool = false
    ) {
        let age = min(age, reservoirDuration)
        let c = energyTint(status)
        let fraction = CGFloat(status.level) / 100
        let progress = still ? 1 : smooth((age - 0.08) / 0.72)
        let scale = still || age >= reservoirDuration ? 1 : (1 - 0.24 * exp(-6 * age) * cos(11 * age))
        let r = radius * scale
        let f = min(1, fraction + (1 - progress) * (status.plugged ? -min(fraction, 0.17) : 0.12))
        let t = still ? 1.7 : age
        glow(center, r * 1.82, c, 0.23 + 0.11 * (1 - progress))
        Paint.pill(.at(center.x, center.y, 2 * r, 2 * r), Ink(hex: 0x111215))
        for i in 0..<50 {
            let angle = Double(i) * 2 * .pi / 50
            let major = i % 5 == 0
            let on = CGFloat(i) / 50 < f
            let bottom = r - (major ? 5 : 3)
            func position(_ d: Double) -> Point {
                Point(x: center.x + sin(angle) * d, y: center.y - cos(angle) * d)
            }
            Paint.line(
                position(bottom), position(r), on ? c : Ink(white: major ? 0.38 : 0.22, alpha: 1),
                major ? 1.65 : 1.18)
        }
        let angle = f * 2 * .pi
        let tip = Point(x: center.x + sin(angle) * r, y: center.y - cos(angle) * r)
        glow(tip, 9, c, 0.95)
        Paint.pill(.at(tip.x, tip.y, 3.6, 3.6), .white)
        let inner = r - 7.5
        let circle = Box.at(center.x, center.y, 2 * inner, 2 * inner)
        Paint.save {
            let mask = NSBezierPath(ovalIn: circle)
            mask.addClip()
            Paint.gradient(circle, [c.withAlphaComponent(0.18), c.withAlphaComponent(0.04)], 78)
            // Use the area of a circular segment to locate the water line.
            var lo = 0.0
            var hi = Double.pi
            for _ in 0..<10 {
                let a = (lo + hi) / 2
                if (a - sin(a) * cos(a)) / .pi < f { lo = a } else { hi = a }
            }
            let line = center.y + cos((lo + hi) / 2) * inner
            let settling = still ? 0 : 1 - smooth((age - 0.8) / (reservoirDuration - 0.8))
            let amplitude = min(1, min(f, 1 - f) * 9) * (1.65 + 3.2 * (1 - progress)) * settling
            for j in 0..<2 {
                let back = j == 0
                let path = NSBezierPath()
                path.move(to: Point(x: circle.minX - 1, y: circle.maxY + 2))
                for i in 0...38 {
                    let u = CGFloat(i) / 38
                    let x = circle.minX - 1 + (circle.width + 2) * u
                    let phase = back ? 2.9 * t + 8 * u : -4 * t + 6.2 * u
                    let y = line + amplitude * (sin(phase) + 0.19 * cos(2.3 * phase))
                    path.line(to: Point(x: x, y: y))
                }
                path.line(to: Point(x: circle.maxX + 1, y: circle.maxY + 2))
                path.close()
                if back {
                    c.withAlphaComponent(0.50).setFill()
                    path.fill()
                } else {
                    let low = c.blended(withFraction: 0.44, of: .black) ?? c
                    NSGradient(colors: [low, c, c])?.draw(in: path, angle: -90)
                }
            }
            glow(Point(x: circle.minX + inner * 0.54, y: circle.minY + 1), inner, c, 0.15)
            let contrast: Ink = f > 0.58 ? Ink(white: 0, alpha: 0.82) : .white
            let symbol: String
            if !status.plugged {
                symbol = "laptopcomputer"
            } else if status.charging {
                symbol = "bolt.fill"
            } else {
                symbol = status.level >= 100 ? "checkmark" : "powerplug.fill"
            }
            // Align to quarter points to reuse symbols as the dial springs into place.
            let size = (inner * (status.plugged ? 0.74 : 0.63) * 4).rounded() / 4
            Paint.symbol(symbol, center.x, center.y, size, contrast, .medium)
        }
    }

    static func reserve(_ status: Battery, _ size: CGSize, _ age: Double, _ still: Bool, next: Int?) {
        let w = size.width
        let top = size.height - 62
        let tint = energyTint(status)
        let t = still ? 2.0 : age
        let shift = (1 - smooth((t - 0.1) / 0.35)) * 9
        let amount = status.level
        let title = amount <= 10 ? "Plug in soon" : (amount <= 20 ? "Low battery" : "On battery")
        let detail = status.estimate ?? next.map { "Next alert at \($0)%" } ?? "Connect your charger"
        reservoir(status, Point(x: 58, y: size.height / 2 - 1), 33, t, still: still)
        Paint.label("\(amount)%", w - 99, top / 2 + 1, 51, 14, .semibold, tint, .right, digits: true)
        Paint.battery(w - 30, top / 2 + 1, status)
        Paint.label(title, 111, top + 15 + shift, w - 181, 16, .semibold)
        Paint.label(detail, 111, top + 36 + shift, w - 181, 12.5, .regular, .secondaryText)
        let arrow = Point(x: w - 41, y: top + 26)
        Paint.pill(.at(arrow.x, arrow.y, 27, 27), tint.withAlphaComponent(0.13))
        let nudge = still ? 0 : exp(-pow((t - 0.84) * 5, 2)) * 2.6
        Paint.symbol("arrow.up.right", arrow.x + nudge, arrow.y - nudge, 11.5, tint)
        if !still {
            let path = NSBezierPath()
            let p = smooth((t - 0.20) / 0.94)
            path.move(to: Point(x: 107, y: size.height - 8))
            path.line(to: Point(x: 107 + (w - 155) * p, y: size.height - 8))
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            tint.withAlphaComponent((1 - p) * 0.63).setStroke()
            path.stroke()
        }
    }
}

// Recent display values. Keep only 80 sets of six level readings.
// Each slot carries its own timestamp so late callbacks leave a real gap.
struct LevelHistory {
    static let count = 80
    static let rate = MusicMeter.historyRate
    private struct Slot {
        var time = Int.min
        var value = MusicBands()
    }
    private var slots = [Slot](repeating: Slot(), count: count)
    private var newest = -1
    private var oldest = 0
    private var offset = 0
    private var resuming = false
    mutating func suspend() { resuming = newest >= 0 }
    private var lastSignal: Int?
    var hasSignal: Bool {
        guard let lastSignal else { return false }
        return lastSignal >= oldest
    }
    mutating func push(_ frame: MusicBands, at now: TimeInterval) {
        // Time spent paused is not part of the track. Put the next reading
        // right next to the last one, regardless of how long playback stopped.
        let clock = Int(now * Self.rate)
        if resuming || (newest >= 0 && clock - offset - newest > 1 && clock - offset - newest < Self.count) {
            // Short gaps between callbacks have no recorded samples either.
            offset = max(offset, clock - newest - 1)
            resuming = false
        }
        let stamp = clock - offset
        guard stamp >= 0, stamp >= newest else { return }
        if newest < 0 || stamp - newest >= Self.count { oldest = stamp }
        oldest = max(oldest, stamp - Self.count + 1)
        if frame.values.max() > 0.001 { lastSignal = stamp }
        let i = stamp % Self.count
        if newest == stamp {
            var values = slots[i].value.values
            for j in 0..<6 { values[j] = max(values[j], frame.values[j]) }
            slots[i].value.values = values
        } else {
            slots[i] = Slot(time: stamp, value: frame)
            newest = stamp
        }
    }
    private func slot(_ index: Int) -> Slot? {
        let stamp = newest - (Self.count - 1 - index)
        guard stamp >= 0, index >= 0 && index < Self.count else { return nil }
        let s = slots[stamp % Self.count]
        return s.time == stamp ? s : nil
    }
    subscript(_ index: Int) -> MusicBands { slot(index)?.value ?? MusicBands() }

    // While the history fills, stretch only the measurements that exist.
    // Leading zeroes used to hide most of the wave following a song change.
    func plotted(_ index: Int) -> MusicBands {
        guard newest >= 0 else { return .init() }
        let extent = newest - oldest
        if extent >= Self.count - 1 { return self[index] }
        let t = Double(index) * Double(extent) / Double(Self.count - 1)
        let i = Int(t)
        let a = self[Self.count - 1 - extent + i]
        if i >= extent { return a }
        let b = self[Self.count - extent + i]
        return MusicBands(values: a.values + (b.values - a.values) * Float(t - Double(i)))
    }

}

extension Motion {
    // Fixed positions are shared by every frame. Each of the three sectors
    // repeats exactly the same frequencies, tint and opacity in the same order.
    private static let rimDirections: [Point] = (0..<84).map { index in
        let angle = Double(index) * (2 * Double.pi / 84) - Double.pi / 2
        return Point(x: cos(angle), y: sin(angle))
    }

    static func turntable(
        _ c: Point, _ art: Cover?, _ frame: MusicBands, _ time: Double, _ open: CGFloat, _ hot: Bool
    ) {
        // Composite the record and its light as a single small image. Shading
        // and blending each path directly into a wide-color window is costly.
        guard let destination = NSGraphicsContext.current?.cgContext else { return }
        let scale = abs(destination.convertToDeviceSpace(CGSize(width: 1, height: 0)).width)
        let radius: CGFloat = 103
        let pixels = ceil(2 * radius * scale)
        guard (1...1024).contains(pixels) else { return drawTurntable(c, art, frame, time, open, hot) }
        let side = Int(pixels)
        guard
            let buffer = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return drawTurntable(c, art, frame, time, open, hot) }
        buffer.translateBy(x: 0, y: CGFloat(side))
        buffer.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: buffer, flipped: true)
        drawTurntable(Point(x: radius, y: radius), art, frame, time, open, hot)
        NSGraphicsContext.restoreGraphicsState()
        guard let disc = buffer.makeImage() else { return drawTurntable(c, art, frame, time, open, hot) }
        destination.saveGState()
        destination.translateBy(x: c.x, y: c.y)
        destination.scaleBy(x: 1, y: -1)
        destination.draw(disc, in: .at(0, 0, radius * 2, radius * 2))
        destination.restoreGState()
    }

    // Each third of the ring walks from bass to treble and back again. Its
    // geometry has no clock-driven noise. Silence leaves a compact, even rim.
    private static func drawTurntable(
        _ c: Point, _ art: Cover?, _ frame: MusicBands, _ time: Double, _ open: CGFloat, _ hot: Bool
    ) {
        let tint = art?.accent ?? ice
        let low = CGFloat(max(frame.values[0], frame.values[1]))
        let inner = 48.0 + low * 1.6 + (hot ? 1.8 : 0)
        let bright = tint.blended(withFraction: 0.51, of: .white) ?? tint
        glow(c, 103, tint, 0.12 + low * 0.27)
        let ray = NSBezierPath()
        ray.lineCapStyle = .round
        ray.lineWidth = 2.15
        let start = inner + 4.6
        for i in 0..<28 {
            let fraction = Double(i) / 14.0
            let band = (1 - abs(1 - fraction)) * 5.0
            let left = min(4, Int(band))
            let f = band - Double(left)
            let value = Double(frame.values[left]) * (1 - f) + Double(frame.values[left + 1]) * f
            let length = 2.1 + 16.6 * value * value * open
            let ink = (i % 7 == 0 ? bright : tint).withAlphaComponent(0.24 + 0.76 * value)
            ray.removeAllPoints()
            for sector in 0..<3 {
                let unit = rimDirections[i + sector * 28]
                ray.move(to: Point(x: c.x + unit.x * start, y: c.y + unit.y * start))
                ray.line(to: Point(x: c.x + unit.x * (start + length), y: c.y + unit.y * (start + length)))
            }
            ink.setStroke()
            ray.stroke()
        }
        let rect = Box.at(c.x, c.y, inner * 2, inner * 2)
        Paint.save {
            let disc = NSBezierPath(ovalIn: rect)
            disc.addClip()
            Paint.gradient(rect, [Ink(hex: 0x07080a), Ink(hex: 0x24262a), Ink(hex: 0x090a0d)], 54)
            for i in 0..<10 {
                let d = 2 * inner - CGFloat(i) * 3.35
                let groove = NSBezierPath(ovalIn: Box.at(c.x, c.y, d, d))
                groove.lineWidth = 0.65
                Ink(white: 0, alpha: 0.68).setStroke()
                groove.stroke()
            }
            for opposite in [0.0, 180] {
                let a = (time * 28).truncatingRemainder(dividingBy: 360) + opposite
                let wedge = NSBezierPath()
                wedge.move(to: c)
                wedge.appendArc(
                    withCenter: c, radius: inner + 1, startAngle: a, endAngle: a + 29, clockwise: false)
                wedge.close()
                Ink(white: 1, alpha: 0.105).setFill()
                wedge.fill()
            }
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            cg.translateBy(x: c.x, y: c.y)
            cg.rotate(by: time * 0.47 + 1.1 * (1 - open))
            let album = Box.at(0, 0, 67, 67)
            NSBezierPath(ovalIn: album).addClip()
            if let art {
                art.image.draw(
                    in: album, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                Paint.pill(album, tint)
                Paint.symbol("music.note", 0, 0, 26, .black)
            }
            Paint.pill(.at(0, 0, 7, 7), Ink(white: 1, alpha: 0.72))
            Paint.pill(.at(0, 0, 4.8, 4.8), .black)
        }
        if hot {
            Paint.pill(.at(c.x, c.y, 33, 33), Ink(white: 0, alpha: 0.80))
            Paint.symbol("rectangle.compress.vertical", c.x, c.y, 13, .white)
        }
    }

    static func timeline(
        _ plot: Box, _ data: LevelHistory, _ ink: Ink,
        _ progress: CGFloat?, _ hot: Bool, _ dragging: Bool
    ) {
        let pitch = plot.width / CGFloat(LevelHistory.count)
        let bright = ink.blended(withFraction: 0.42, of: .white) ?? ink
        let muted = Ink(white: hot ? 0.43 : 0.32, alpha: 1)
        let x0 = plot.minX + (progress ?? 0) * plot.width
        let root: CGFloat = data.hasSignal ? 2.5 : (hot ? 6 : 4)
        // The rounded bars do not overlap. Submit one path per color while
        // retaining all 80 measurements, the exact playhead and drag geometry.
        let normalBars = NSBezierPath()
        let brightBars = NSBezierPath()
        let mutedBars = NSBezierPath()
        let width = pitch * 0.67
        for i in 0..<LevelHistory.count {
            let v = data.plotted(i).values
            let rms = sqrt(CGFloat((v * v).sum()) / 6)
            let strength = min(1, 0.68 * rms + 0.32 * CGFloat(v.max()))
            let x = plot.minX + (CGFloat(i) + 0.5) * pitch
            let h = root + (plot.height - root - 2) * pow(strength, 1.5)
            let played = v[4] + v[5] > v[0] + v[1] ? brightBars : normalBars
            let path = progress == nil || x <= x0 ? played : mutedBars
            let radius = min(width, h) / 2
            path.appendRoundedRect(.at(x, plot.midY, width, h), xRadius: radius, yRadius: radius)
        }
        ink.setFill()
        normalBars.fill()
        bright.setFill()
        brightBars.fill()
        muted.setFill()
        mutedBars.fill()
        if progress != nil {
            glow(Point(x: x0, y: plot.midY), hot ? 16 : 10, ink, dragging ? 0.58 : 0.23)
            let height = plot.height + (hot ? 5 : 1)
            Paint.pill(.at(x0, plot.midY, hot ? 5 : 3.5, height + 1), Ink(white: 0, alpha: 0.56))
            Paint.pill(.at(x0, plot.midY, hot ? 3 : 1.9, height), .white)
            if hot { Paint.pill(.at(x0, plot.midY - height / 2, 5.5, 5.5), .white) }
        }
    }
}
