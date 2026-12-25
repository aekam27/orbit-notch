import AppKit

typealias Box = CGRect
typealias Point = CGPoint
typealias Ink = NSColor

extension Ink {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static let timerHand = Ink(hex: 0xff9f0a)
    static let secondaryText = Ink(white: 0.66, alpha: 1)
    static let quiet = Ink(white: 0.47, alpha: 1)
    static let panel = Ink(white: 0.14, alpha: 1)
    static let line = Ink(white: 0.25, alpha: 1)
    static let hover = Ink(white: 1, alpha: 0.1)
}

extension Box {
    var center: Point { Point(x: midX, y: midY) }
    static func at(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Box {
        Box(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }
}

enum Paint {
    static func save(_ work: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        work()
        NSGraphicsContext.restoreGraphicsState()
    }
    static func pill(_ rect: Box, _ fill: Ink, _ radius: CGFloat? = nil) {
        let r = radius ?? min(rect.width, rect.height) / 2
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
    }
    static func line(_ a: Point, _ b: Point, _ color: Ink, _ width: CGFloat) {
        let p = NSBezierPath()
        p.lineCapStyle = .round
        p.lineWidth = width
        p.move(to: a)
        p.line(to: b)
        color.setStroke()
        p.stroke()
    }
    private struct ParagraphKey: Hashable {
        let alignment: NSTextAlignment
        let middle: Bool
    }

    // Layout uses a small fixed set of styles. Cache immutable values on the drawing thread.
    private static var paragraphs: [ParagraphKey: NSParagraphStyle] = [:]
    private static func paragraph(_ alignment: NSTextAlignment, _ middle: Bool) -> NSParagraphStyle {
        let key = ParagraphKey(alignment: alignment, middle: middle)
        if let style = paragraphs[key] { return style }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = middle ? .byTruncatingMiddle : .byTruncatingTail
        style.alignment = alignment
        paragraphs[key] = style
        return style
    }

    static func label(
        _ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
        _ weight: NSFont.Weight = .medium, _ color: Ink = .white,
        _ alignment: NSTextAlignment = .left, digits: Bool = false, middle: Bool = false
    ) {
        let font =
            digits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
        let format = paragraph(alignment, middle)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: format, .foregroundColor: color,
        ]
        let h = ceil(font.ascender - font.descender + font.leading)
        (value as NSString).draw(
            in: Box(x: x, y: (y - h / 2).rounded(), width: width, height: h + 3), withAttributes: attributes)
    }

    private struct GlyphKey: Hashable {
        let name: String
        let size: CGFloat
        let weight: CGFloat
        let color: Ink
    }
    private static var glyphs = [GlyphKey: NSImage]()
    static func symbol(
        _ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
        _ color: Ink = .white, _ weight: NSFont.Weight = .semibold
    ) {
        let key = GlyphKey(name: name, size: size, weight: weight.rawValue, color: color)
        let img: NSImage
        if let cached = glyphs[key] {
            img = cached
        } else {
            let style = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
                .applying(.init(paletteColors: [color]))
            guard
                let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
                    style)
            else { return }
            img = icon
            if glyphs.count >= 160, let key = glyphs.keys.first { glyphs.removeValue(forKey: key) }
            glyphs[key] = img
        }
        img.draw(
            in: .at(x, y, img.size.width, img.size.height), from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: nil)
    }

    static func gradient(_ box: Box, _ colors: [Ink], _ angle: CGFloat) {
        NSGradient(colors: colors)?.draw(in: box, angle: angle)
    }

    static func mark(_ rect: Box) {
        save {
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            cg.translateBy(x: rect.minX, y: rect.minY)
            cg.scaleBy(x: rect.width / 100, y: rect.height / 100)
            let icon = Box(x: 0, y: 0, width: 100, height: 100)
            let outline = NSBezierPath(roundedRect: icon, xRadius: 23, yRadius: 23)
            outline.addClip()
            gradient(icon, [Ink(hex: 0xfafafa), Ink(hex: 0xc6c8ce), Ink(hex: 0x999ba1)], 80)
            let notch = NSBezierPath()
            notch.move(to: Point(x: 14, y: 0))
            notch.curve(
                to: Point(x: 20, y: 6), controlPoint1: Point(x: 18, y: 0), controlPoint2: Point(x: 20, y: 2))
            notch.line(to: Point(x: 20, y: 15))
            notch.curve(
                to: Point(x: 30, y: 24), controlPoint1: Point(x: 20, y: 21), controlPoint2: Point(x: 24, y: 24))
            notch.line(to: Point(x: 70, y: 24))
            notch.curve(
                to: Point(x: 80, y: 15), controlPoint1: Point(x: 76, y: 24), controlPoint2: Point(x: 80, y: 21))
            notch.line(to: Point(x: 80, y: 6))
            notch.curve(
                to: Point(x: 86, y: 0), controlPoint1: Point(x: 80, y: 2), controlPoint2: Point(x: 82, y: 0))
            notch.close()
            Ink(hex: 0x111214).setFill()
            notch.fill()
            pill(.at(50, 11, 7, 7), Ink(hex: 0x303236))
            pill(.at(50, 11, 4, 4), Ink(hex: 0x101215))
            pill(.at(50.6, 10.3, 1.4, 1.4), Ink(hex: 0x76808d))
            for (i, h) in [12, 26, 43, 22, 32, 18, 9].enumerated() {
                let x = CGFloat(20 + i * 10)
                pill(.at(x, 58, 6, CGFloat(h)), Ink(hex: 0x161719))
            }
            outline.lineWidth = 2
            Ink(white: 1, alpha: 0.35).setStroke()
            outline.stroke()
        }
    }

    static func dial(_ center: Point, _ clock: FocusClock, _ now: Date) {
        let fraction = clock.remaining(now) / clock.total
        let active = clock.started
        let tint: Ink = active ? .timerHand : .white
        func polar(_ angle: CGFloat, _ radius: CGFloat) -> Point {
            Point(x: center.x + sin(angle) * radius, y: center.y - cos(angle) * radius)
        }
        if active {
            ring(center, 18.5, fraction, tint, width: 2.5)
        } else {
            for i in 0..<60 {
                let major = i % 5 == 0
                let radian = CGFloat(i) * .pi / 30
                line(
                    polar(radian, major ? 15.8 : 18.0), polar(radian, 19.6),
                    major ? .white : .quiet, major ? 1.25 : 0.7)
            }
        }
        let angle = active ? 2 * .pi * fraction : CGFloat(clock.minutes % 60) * .pi / 30
        line(polar(angle, -3.0), polar(angle, active ? 13.5 : 14.0), tint, 1.8)
        pill(.at(center.x, center.y, 4.8, 4.8), tint)
        pill(.at(center.x, center.y, 1.8, 1.8), .black)
    }

    static func battery(_ x: CGFloat, _ y: CGFloat, _ status: Battery) {
        let a = Box.at(x - 1.5, y, 21, 11)
        let color: Ink =
            status.charging ? .systemGreen : (!status.plugged && status.level <= 20 ? .systemRed : .white)
        let outer = NSBezierPath(roundedRect: a, xRadius: 3.2, yRadius: 3.2)
        color.withAlphaComponent(0.68).setStroke()
        outer.lineWidth = 1.15
        outer.stroke()
        pill(.at(a.maxX + 2.3, y, 1.6, 4.4), color.withAlphaComponent(0.68))
        var inside = a.insetBy(dx: 1.5, dy: 1.5)
        inside.size.width *= CGFloat(status.level) / 100
        pill(inside, color, min(1.8, inside.width / 2))
        if status.plugged {
            let b = NSBezierPath()
            b.move(to: Point(x: x - 0.2, y: y - 5.2))
            for (dx, dy) in [(-5.0, 0.8), (-1.8, 0.8), (-2.9, 5.2), (2.2, -0.9), (-1.0, -0.9)] {
                b.line(to: Point(x: x + dx, y: y + dy))
            }
            b.close()
            Ink.black.setFill()
            b.fill()
            if status.level < 60 {
                b.lineWidth = 0.85
                color.setStroke()
                b.stroke()
            }
        }
    }
    static func ring(_ point: Point, _ r: CGFloat, _ portion: CGFloat, _ color: Ink, width: CGFloat = 2.5) {
        let rect = Box.at(point.x, point.y, r * 2, r * 2)
        let bg = NSBezierPath(ovalIn: rect)
        bg.lineWidth = width
        color.withAlphaComponent(0.23).setStroke()
        bg.stroke()
        let arc = NSBezierPath()
        arc.lineWidth = width
        arc.lineCapStyle = .round
        arc.appendArc(
            withCenter: point, radius: r, startAngle: -90, endAngle: -90 + 359.99 * max(0, min(1, portion)),
            clockwise: false)
        color.setStroke()
        arc.stroke()
    }

    static func wave(_ x: CGFloat, _ y: CGFloat, _ time: Double, _ color: Ink = .white, bands: MusicBands? = nil) {
        // The old decorative loop is only for previews, other players and manual opt-out.
        let t = time.truncatingRemainder(dividingBy: 1_000_000)
        for i in 0..<6 {
            let d = Double(i) - 2.5
            if let bands {
                pill(.at(x + d * 3.95, y, 2.65, bands.height(i)), color.withAlphaComponent(1 - abs(d) * 0.068))
                continue
            }
            let carrier = sin(6.1 * t - 1.43 * d + 0.62 * sin(t * 2.7 + d))
            let counter = sin(t * (9.7 + d * 0.44) + d * 3.25)
            let amount = max(0.0, min(1.0, 0.54 + carrier * 0.31 + counter * 0.17))
            let h = 3.2 + (20 - abs(d) * 4.1) * amount
            pill(.at(x + d * 3.95, y, 2.65, h), color.withAlphaComponent(1 - abs(d) * 0.068))
        }
    }
}
