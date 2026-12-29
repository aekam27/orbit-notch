import AppKit

enum Motion {
    static let green = Ink(hex: 0x73f5a3)
    static let blue = Ink(hex: 0x78ceff)
    static let ice = Ink(hex: 0xa3dbc9)
    static let amber = Ink(hex: 0xffc279)
    static func smooth(_ time: Double) -> CGFloat {
        let t = min(1, max(0, time))
        return t * t * (3 - 2 * t)
    }

    // A small original record sleeve used exclusively by the user-invoked visual preview.
    static let sample: Cover = {
        let fallback = Cover(image: NSImage(size: NSSize(width: 192, height: 192)), accent: .white)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 192, pixelsHigh: 192, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return fallback }
        Paint.save {
            NSGraphicsContext.current = context
            Paint.gradient(
                Box(x: 0, y: 0, width: 192, height: 192),
                [Ink(hex: 0xff9962), Ink(hex: 0xed5033), Ink(hex: 0x383651), Ink(hex: 0x0d1429)], 76)
            Paint.pill(.at(116, 93, 99, 99), Ink(hex: 0xffde99))
            for j in 0..<4 {
                let path = NSBezierPath()
                path.move(to: Point(x: -1, y: -1))
                for i in 0...193 {
                    let z = Double(i)
                    let v =
                        83 - 12 * Double(j) + 17 * sin(z / 38 + 1.3 * Double(j)) + 6 * cos(z / 14 + Double(j))
                        + 1.5 * sin(z / 2)
                    path.line(to: Point(x: z, y: v))
                }
                path.line(to: Point(x: 193, y: -1))
                path.close()
                Ink(hex: [0xb53d30, 0x712638, 0x351e37, 0x101328][j]).setFill()
                path.fill()
            }
        }
        guard let data = rep.representation(using: .png, properties: [:]) else { return fallback }
        return Cover(data: data) ?? fallback
    }()

    static func glow(_ at: Point, _ radius: CGFloat, _ color: Ink, _ alpha: CGFloat) {
        guard alpha > 0 else { return }
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
                locations: [0, 1])
        else { return }
        cg.drawRadialGradient(
            gradient, startCenter: at, startRadius: 0, endCenter: at, endRadius: radius, options: [])
    }

    static func cover(_ image: Cover, _ rect: Box, _ progress: Double = 1) {
        let f = smooth(progress)
        let s = rect.width * (0.84 + 0.16 * f)
        let box = Box.at(rect.midX, rect.midY, s, s)
        let r = CGFloat(s * 0.19)
        let shape = NSBezierPath(roundedRect: box, xRadius: r, yRadius: r)
        Paint.save {
            shape.addClip()
            image.image.draw(
                in: box, from: .zero, operation: .sourceOver, fraction: f, respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high.rawValue])
            shape.lineWidth = 1
            Ink(white: 1, alpha: 0.22 * f).setStroke()
            shape.stroke()
        }
    }

    // A record is three drawing passes. Its reflections rotate between the fixed
    // platter and the sleeve, so their shadow and occlusion remain correct.
    static func platter(_ c: Point) {
        let plate = Box.at(c.x, c.y, 85, 85)
        Paint.save {
            let p = NSBezierPath(ovalIn: plate)
            p.addClip()
            Paint.gradient(
                plate,
                [
                    Ink(hex: 0x111114), Ink(hex: 0x39393b), Ink(hex: 0x0a0a0c), Ink(hex: 0x2a2a2c),
                    Ink(hex: 0x101012),
                ], 63)
            for i in 0..<15 {
                let diameter = 83.0 - Double(i) * 3.35
                let groove = NSBezierPath(ovalIn: .at(c.x, c.y, diameter, diameter))
                groove.lineWidth = 0.6
                Ink(white: 0, alpha: 0.64).setStroke()
                groove.stroke()
            }
        }
    }

    static func reflections(_ c: Point, phase: Double) {
        Paint.save {
            NSBezierPath(ovalIn: .at(c.x, c.y, 85, 85)).addClip()
            for shift in [0.0, Double.pi] {
                let angle = phase * 1.55 + shift
                let sector = NSBezierPath()
                sector.move(to: c)
                sector.appendArc(
                    withCenter: c, radius: 44, startAngle: angle * 180 / .pi,
                    endAngle: angle * 180 / .pi + 20, clockwise: false)
                sector.close()
                Ink(white: 1, alpha: 0.095).setFill()
                sector.fill()
            }
            let angle = phase * 1.55
            Paint.pill(.at(c.x + 37 * cos(angle), c.y + 37 * sin(angle), 2.5, 2.5), .white)
        }
    }

    static func sleeve(_ point: Point, disc c: Point, cover sleeve: Cover) {
        Paint.save {
            let p = NSBezierPath(ovalIn: .at(c.x, c.y, 85, 85))
            p.addClip()
            Paint.pill(.at(c.x, c.y, 35, 35), sleeve.accent)
            Paint.pill(.at(c.x, c.y, 5, 5), .black)
            p.lineWidth = 1.45
            Ink(white: 1, alpha: 0.3).setStroke()
            p.stroke()
        }
        Paint.save {
            let sh = NSShadow()
            sh.shadowOffset = NSSize(width: 3, height: -2)
            sh.shadowBlurRadius = 6
            sh.shadowColor = Ink(white: 0, alpha: 0.55)
            sh.set()
            Paint.pill(.at(point.x, point.y, 89, 89), .black, 16)
        }
        cover(sleeve, .at(point.x, point.y, 90, 90))
    }

    static func record(
        _ art: Cover?, icon: NSImage?, _ l: CGFloat, _ r: CGFloat, _ y: CGFloat, _ t: Double, growth: Double,
        drawBars: Bool = true, bands: MusicBands? = nil
    ) {
        let tint = art?.accent ?? .white
        if let art {
            let edge = min(24.0, 2 * y - 7)
            glow(.init(x: l, y: y), edge * 0.91, tint, 0.22)
            cover(art, .at(l, y, edge, edge), growth)
        } else if let icon {
            icon.draw(
                in: .at(l, y, 25, 25), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                hints: nil)
        } else {
            Paint.symbol("music.note", l, y, 15, .white)
        }
        glow(.init(x: r, y: y), 18, tint, 0.09)
        if drawBars { Paint.wave(r, y, t, tint, bands: bands) }
    }

    // Two halves of the connector mechanically meet. The light front then crosses the cells.
    static func power(
        _ status: Battery, _ size: CGSize, _ t: Double, magSafe: Bool? = nil, accent: Ink? = nil,
        badge: SeasonalBadge? = nil
    ) {
        let w = size.width
        let y = (size.height - 48) / 2 + 2
        let incoming = magSafe ?? status.plugged
        let tint = accent ?? (incoming ? green : amber)
        let join = incoming ? smooth(t / 0.48) : 1 - smooth(t / 0.43)
        let flare = exp(-pow((t - 0.48) * 4.9, 2))
        let center: CGFloat = 57
        let shift = (1 - join) * 11
        glow(.init(x: center, y: y), 50, tint, 0.12 + 0.22 * flare)
        for side: CGFloat in [-1, 1] {
            let direction = side * shift
            let sign = side > 0 ? 1.0 : -1.0
            let x = center + direction
            Paint.line(
                .init(x: x + sign * 11, y: y), .init(x: center + sign * 30, y: y), tint.withAlphaComponent(0.55),
                2.4)
            Paint.pill(.at(x + sign * 6.6, y, 10.4, 12.5), tint, 2.75)
            Paint.pill(.at(x + sign * 1.3, y, 2, 14.5), tint, 1)
            if side < 0 {
                for dy: CGFloat in [-3, 3] {
                    Paint.line(.init(x: x, y: y + dy), .init(x: x + 6, y: y + dy), tint, 1.75)
                }
            }
        }
        if flare > 0.02 { glow(Point(x: center, y: y), 19, .white, flare * 0.8) }
        // A short burst at the contact point, followed by a pulse along the cable.
        let elapsed = (t - (incoming ? 0.36 : 0.12)) / 0.78
        if let badge {
            badge.burst(at: Point(x: center, y: y), x: 35, y: 12, progress: elapsed, inward: incoming)
        } else if elapsed > 0 && elapsed < 1 {
            for i in 0..<10 {
                let a = Double(i) * 2.39996
                let s = 1 - pow(1 - elapsed, 3)
                let d = (0.3 + s) * Double(14 + (i * 13) % 14)
                let x = center + cos(a) * d
                let cy = y + sin(a) * d * 0.52
                let dx = cos(a) * 5.2 * (1 - s)
                let dy = sin(a) * 2.8 * (1 - s)
                Paint.line(
                    Point(x: x, y: cy), Point(x: x + dx, y: cy + dy),
                    tint.withAlphaComponent(0.87 * (1 - elapsed)), 1.45)
            }
            for sign: Double in [-1, 1] {
                let x = center + sign * (11 + shift + 18 * (incoming ? 1 - elapsed : elapsed))
                glow(Point(x: x, y: y), 8, tint, 0.8 * sin(elapsed * .pi))
                Paint.pill(.at(x, y, 4, 2.1), Ink(white: 1, alpha: sin(elapsed * .pi)))
            }
        }
        Paint.label("\(status.level)%", w - 93, y, 46, 13, .semibold, tint, .right, digits: true)
        Paint.battery(w - 29, y, status)
        let low = size.height - 26
        let base: CGFloat
        if let magSafe {
            base = 184
            let title = magSafe ? "MagSafe connected" : "MagSafe removed"
            Paint.label(title, 27, low - 7, 150, 14, .semibold)
            let detail = !magSafe && status.charging ? "Charging via USB-C" : status.caption
            Paint.label(detail, 27, low + 10, 150, 11.5, .regular, .secondaryText)
        } else if let estimate = status.estimate {
            base = 184
            Paint.label(status.caption, 27, low - 7, 150, 14, .semibold)
            Paint.label(estimate, 27, low + 10, 150, 11.5, .regular, .secondaryText)
        } else {
            base = 157
            Paint.label(status.caption, 27, low, 122, 15, .semibold)
        }
        let steps = 32
        let pitch = (w - base - 26) / CGFloat(steps)
        let sweep = (t - 0.29) / 1.25
        let wave = incoming ? sweep : 1 - sweep
        let fraction = Double(status.level) / 100
        for i in 0..<steps {
            let u = (CGFloat(i) + 0.5) / CGFloat(steps)
            let top = exp(-pow((u - wave) * 9.5, 2))
            let active = u <= fraction
            let lamp = active ? tint.withAlphaComponent(0.82) : Ink(white: 0.21, alpha: 1)
            let glowColor = lamp.blended(withFraction: top * 0.86, of: .white) ?? lamp
            let x = base + u * (w - base - 26)
            Paint.pill(.at(x, low, max(2, pitch - 2), 11 + 10 * top), glowColor)
        }
    }

    static func connection(
        _ name: String, _ symbol: String, _ connected: Bool, _ size: CGSize, _ t: Double, accent: Ink? = nil,
        badge: SeasonalBadge? = nil
    ) {
        let w = size.width
        let y = (size.height - 48) / 2 + 2
        let tint = connected ? (accent ?? blue) : Ink(hex: 0xb1b5c2)
        let x: CGFloat = 47
        let ease = 1 - exp(-5 * t) * cos(10 * t)
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil ? "headphones" : symbol
        let lift = connected ? (1 - ease) * 8 : smooth(t / 0.7) * 2
        glow(.init(x: x, y: y), 47, tint, 0.22)
        Paint.symbol(icon, x, y + lift, 18, tint, .medium)
        if let badge {
            badge.burst(at: Point(x: x, y: y), x: 34, y: 13, progress: t / 1.46, inward: connected)
        } else {
            for i in 0..<3 {
                let step = (t * 0.97 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let phase = connected ? step : 1 - step
                let path = NSBezierPath()
                path.appendArc(
                    withCenter: .init(x: x, y: y), radius: 17 + phase * 17, startAngle: -33, endAngle: 33,
                    clockwise: false)
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                tint.withAlphaComponent(0.94 * sin(Double.pi * phase)).setStroke()
                path.stroke()
            }
            // A point of light follows each elliptical link during pairing.
            if t < 1.6 {
                let progress = smooth(t / 1.6)
                for i in 0...1 {
                    let angle = (connected ? 1 - progress : progress) * 5.6 + Double(i) * Double.pi
                    let reach = connected ? 1 - progress : progress
                    let p = Point(x: x + cos(angle) * (16 + reach * 18), y: y + sin(angle) * (10 + reach * 4))
                    let f = sin(progress * .pi)
                    glow(p, 9, tint, 0.7 * f)
                    Paint.pill(.at(p.x, p.y, 3, 3), Ink(white: 1, alpha: f))
                }
            }
        }
        let cx = w - 50
        Paint.ring(.init(x: cx, y: y), 10, connected ? smooth(t / 0.62) : 1 - smooth(t / 0.62), tint, width: 1.8)
        if connected {
            drawCheck(.init(x: cx, y: y), tint, smooth((t - 0.37) / 0.33))
        } else {
            Paint.symbol("minus", cx, y, 10, tint)
        }
        let low = size.height - 26
        Paint.label(name, 27, low, w - 165, 15, .semibold)
        Paint.label(connected ? "Connected" : "Disconnected", w - 139, low, 111, 13, .medium, tint, .right)
    }

    static func drawCheck(_ at: Point, _ ink: Ink, _ t: Double) {
        if t <= 0 { return }
        let a = Point(x: at.x - 4.5, y: at.y)
        let b = Point(x: at.x - 1.5, y: at.y + 3.1)
        let c = Point(x: at.x + 4.4, y: at.y - 3.1)
        func section(_ p: Point, _ q: Point, _ f: CGFloat) {
            Paint.line(p, Point(x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f), ink, 1.9)
        }
        section(a, b, min(1, t * 3))
        if t > 1 / 3 { section(b, c, min(1, t * 1.5 - 0.5)) }
    }

    // Paired brackets surround a travelling matrix of points while a local Codex turn is active.
    static func code(
        _ left: CGFloat, _ right: CGFloat, _ y: CGFloat, _ t: Double, finished: Bool? = nil, drawDots: Bool = true,
        accent: Ink = ice
    ) {
        let tint: Ink = finished == false ? .secondaryText : accent
        let x = left - 23
        let shift = finished == nil ? (1 + sin(t * 3.6)) * 0.65 : 0
        for d: CGFloat in [-1, 1] {
            let p = NSBezierPath()
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.lineWidth = 1.7
            p.move(to: .init(x: x + d * (4 + shift), y: y - 4))
            p.line(to: .init(x: x + d * (8 + shift), y: y))
            p.line(to: .init(x: x + d * (4 + shift), y: y + 4))
            tint.setStroke()
            p.stroke()
        }
        Paint.line(.init(x: x - 1.7, y: y + 6.5), .init(x: x + 1.7, y: y - 6.5), tint, 1.6)
        Paint.label("Codex", left - 7, y, 47, 12.5, .medium)
        if let finished {
            let origin = Point(x: right - 23, y: y)
            Paint.ring(origin, 8.4, smooth(t / 0.44), tint, width: 1.5)
            if finished {
                drawCheck(origin, tint, smooth((t - 0.20) / 0.26))
            } else {
                Paint.symbol("minus", origin.x, origin.y, 9, tint)
            }
            Paint.label(finished ? "Done" : "Stopped", right - 10, y, 54, 12, .medium, tint)
        } else if drawDots {
            for col in 0..<11 {
                for row in 0..<3 {
                    let angle = t * 5.8 - Double(col) * 0.58 + Double(row) * 0.87
                    let amount = pow((1 + cos(angle)) / 2, 2)
                    let size = 2.1 + 1.25 * amount
                    Paint.pill(
                        .at(right + CGFloat(col - 5) * 4.8, y + CGFloat(row - 1) * 4.7, size, size),
                        tint.withAlphaComponent(0.20 + 0.8 * amount))
                }
            }
        }
    }
}
