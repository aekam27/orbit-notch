import AppKit

final class NotchPanel: NSPanel {
    private var anchor: PanelAnchor?
    private let standard: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
    var displayPinned: Bool { anchor?.contains(self) == true }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init(rect: Box) {
        super.init(
            contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Orbit Notch"
        backgroundColor = .clear
        isOpaque = false
        isMovable = false
        hasShadow = false
        isFloatingPanel = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        anchor = WindowCompatibility.makeAnchor()
        collectionBehavior =
            anchor == nil ? standard.union([.canJoinAllSpaces, .canJoinAllApplications]) : standard
    }

    func reveal() {
        if !isVisible { orderFrontRegardless() }
        checkAttachment()
    }

    func checkAttachment() {
        guard isVisible, let anchor else { return }
        // A Space change normally requires no drawing or window operations.
        if anchor.pin(self) { return }
        orderOut(nil)
        anchor.close()
        self.anchor = nil
        collectionBehavior = standard.union([.canJoinAllSpaces, .canJoinAllApplications])
        orderFrontRegardless()
    }

    func shutDown() {
        orderOut(nil)
        anchor?.close()
        anchor = nil
    }
}

private final class AccessibleAction: NSAccessibilityElement {
    var pressed: (() -> Bool)?
    override func accessibilityPerformPress() -> Bool { pressed?() ?? false }
}

// Each adjustment uses the current value, even when an assistive client keeps
// the same element across several frames of playback.
private final class AccessibleSlider: NSAccessibilityElement {
    var read: () -> Double? = { nil }
    var write: (Double) -> Bool = { _ in false }
    var describe: (Double) -> String = { _ in "" }
    private let step = 5.0
    override func accessibilityValue() -> Any? { read() }
    override func accessibilityValueDescription() -> String? { read().map(describe) }
    override func setAccessibilityValue(_ value: Any?) {
        guard let number = value as? NSNumber else { return }
        _ = adjust(number.doubleValue)
    }
    override func accessibilityPerformIncrement() -> Bool { read().map { adjust($0 + step) } ?? false }
    override func accessibilityPerformDecrement() -> Bool { read().map { adjust($0 - step) } ?? false }
    private func adjust(_ value: Double) -> Bool {
        guard value.isFinite, write(value) else { return false }
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }
}

/// Transparent drawing layers. Surface owns all hit testing, accessibility and layout.
/// Only the middle layer receives the playback display clock.
private final class PlaybackView: NSView {
    weak var ui: Interface?
    enum Content { case motion, foreground }
    let content: Content
    init(_ content: Content) {
        self.content = content
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
        isHidden = true
    }
    required init?(coder: NSCoder) { return nil }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        guard let ui, !ui.playerDrawings.isEmpty else { return }
        let now = Date()
        Paint.save {
            Interface.path(bounds, expanded: 1).addClip()
            switch content {
            case .motion: for draw in ui.playerDrawings { draw(ui, now) }
            case .foreground: for draw in ui.foregroundDrawings { draw(ui, now) }
            }
        }
    }
}

final class Surface: NSView, NSDraggingSource {
    weak var orbit: Orbit?
    let ui: Interface
    var face: Face = .idle
    var opacity: CGFloat = 1
    var transitioning = false
    private var tracking: NSTrackingArea?
    private var down = Point.zero
    private var sending = false
    // Change only the six bar heights during playback. Leave the static artwork,
    // labels and background alone until the player or layout changes.
    private var ornament: CALayer?
    private var animationFace: Face?
    private var animationTint: Ink?
    private var animationScene: Landscape?
    private var musicDecoration: CALayer?
    private var metering = false
    private var sleeveLight: CALayer?

    private let playback = PlaybackView(.motion)
    private let foreground = PlaybackView(.foreground)
    var samplePlayback: (() -> Void)?
    @objc func displayFrame(_ link: CADisplayLink) {
        samplePlayback?()
        if playback.isHidden || ui.needsReadout(at: Date()) {
            needsDisplay = true
        } else {
            playback.needsDisplay = true
        }
    }

    func showLevels(_ bands: MusicBands) {
        guard ui.bands != nil else { return }
        ui.bands = bands
        // Expanded vinyl and size transitions already have their own frame clock.
        guard metering, face == .playing, !transitioning,
            let bars = ornament?.sublayers, bars.count == 6
        else { return }
        CATransaction.begin()
        // The envelope already smooths level changes. Drawing the latest
        // sample directly avoids a second interpolation on every frame.
        CATransaction.setDisableActions(true)
        sleeveLight?.opacity = min(1, 0.08 + max(bands.values[0], bands.values[1]) * 0.85)
        for (i, bar) in bars.enumerated() {
            let height = bands.height(i)
            if abs(bar.bounds.height - height) >= 0.08 || height == 2.8 {
                bar.bounds.size.height = height
            }
        }
        CATransaction.commit()
    }

    func syncOrnament() {
        // Fixed controls and time labels stay put while playback moves.
        let animatePlayer =
            (face == .record || face == .scope) && ui.player?.playing == true
            && !ui.reducedMotion && !transitioning
        if playback.isHidden == animatePlayer {
            playback.isHidden = !animatePlayer
            foreground.isHidden = !animatePlayer
            needsDisplay = true
        }
        let show =
            !transitioning && !ui.reducedMotion
            && ((face == .playing && ui.player?.playing != false && !ui.awaitingLevels) || face == .coding)
        let tint: Ink = face == .coding ? ui.taskTint : (ui.player?.cover?.accent ?? .white)
        let live = face == .playing && ui.bands != nil
        if show && animationFace == face && animationTint == tint && animationScene == ui.landscape
            && ornament != nil && metering == live
        {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        ornament?.removeFromSuperlayer()
        musicDecoration?.removeFromSuperlayer()
        musicDecoration = nil
        sleeveLight?.removeFromSuperlayer()
        sleeveLight = nil
        ornament = nil
        animationFace = nil
        metering = false
        ui.composited = false
        guard show, let layer else { return }
        let panel = CALayer()
        let right = bounds.width - ((bounds.width - ui.notch.cutout) / 2 + 8) / 2
        panel.frame = .at(right, bounds.midY, 56, 24)
        panel.contentsScale = window?.backingScaleFactor ?? 2
        let start = CACurrentMediaTime()
        if !live, let badge = ui.seasonalBadge {
            badge.activity(at: panel.bounds.center, for: face == .coding ? .coding : .music, on: panel)
        } else if face == .coding {
            for col in 0..<11 {
                for row in 0..<3 {
                    let dot = CALayer()
                    dot.frame = .at(28 + CGFloat(col - 5) * 4.8, 12 + CGFloat(row - 1) * 4.7, 3.1, 3.1)
                    dot.cornerRadius = 1.55
                    dot.backgroundColor = tint.cgColor
                    dot.contentsScale = panel.contentsScale
                    panel.addSublayer(dot)
                    let opacity = CAKeyframeAnimation(keyPath: "opacity")
                    opacity.values = [0.18, 0.24, 0.72, 1.0, 0.72, 0.24, 0.18]
                    opacity.calculationMode = .cubic
                    opacity.duration = 1.13
                    opacity.beginTime = start - 2.26 + Double(col) * 0.097 - Double(row) * 0.14
                    opacity.repeatCount = .infinity
                    dot.add(opacity, forKey: "scan")
                }
            }
        } else {
            // The six measured columns remain independent of the themed artwork.
            if let badge = ui.seasonalBadge {
                let art = CALayer()
                art.frame = panel.frame
                badge.activity(at: art.bounds.center, for: .meter, on: art)
                layer.addSublayer(art)
                musicDecoration = art
            }
            if live && ui.player?.cover != nil {
                let light = CALayer()
                let side = min(24, bounds.height - 7)
                light.frame = .at(bounds.width - right, bounds.midY, side + 1, side + 1)
                let path = CGPath(roundedRect: light.bounds, cornerWidth: 5.1, cornerHeight: 5.1, transform: nil)
                let halo = CAShapeLayer()
                halo.frame = light.bounds
                halo.path = path
                halo.strokeColor = tint.withAlphaComponent(0.5).cgColor
                halo.lineWidth = 0.8
                halo.fillColor = nil
                halo.shadowColor = tint.cgColor
                halo.shadowOffset = .zero
                halo.shadowRadius = 3.3
                halo.shadowOpacity = 1
                light.addSublayer(halo)
                light.opacity = 0.15
                layer.addSublayer(light)
                sleeveLight = light
            }
            for i in 0..<6 {
                let d = Double(i) - 2.5
                let bar = CALayer()
                bar.frame = .at(28 + d * 3.95, 12, 2.65, ui.bands?.height(i) ?? 7)
                bar.cornerRadius = 1.325
                bar.contentsScale = panel.contentsScale
                bar.backgroundColor = tint.withAlphaComponent(1 - abs(d) * 0.068).cgColor
                panel.addSublayer(bar)
                if live { continue }
                let curve = CAKeyframeAnimation(keyPath: "bounds.size.height")
                var samples = [CGFloat]()
                for frame in 0...90 {
                    let angle = Double(frame) * 2 * Double.pi / 90
                    let main = sin(3 * angle - 1.43 * d + 0.62 * sin(2 * angle + d))
                    let other = sin((i % 2 == 0 ? 5.0 : 4.0) * angle + d * 3.25)
                    let v = max(0.0, min(1.0, 0.54 + main * 0.31 + other * 0.17))
                    samples.append(3.2 + (20 - abs(d) * 4.1) * v)
                }
                curve.values = samples
                curve.duration = 3.04 + 0.08 * d
                curve.calculationMode = .linear
                curve.repeatCount = .infinity
                bar.add(curve, forKey: "meter")
            }
        }
        layer.addSublayer(panel)
        ornament = panel
        metering = live
        animationFace = face
        animationTint = tint
        animationScene = ui.landscape
        ui.composited = true
        needsDisplay = true
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(_ ui: Interface, frame: Box) {
        self.ui = ui
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        for view in [playback, foreground] {
            view.ui = ui
            view.frame = bounds
            addSubview(view)
        }
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Orbit Notch")
    }
    required init?(coder: NSCoder) { return nil }

    private func slider(_ action: Action) -> AccessibleSlider {
        let element = AccessibleSlider()
        element.setAccessibilityRole(.slider)
        element.setAccessibilityMinValue(0)
        if action == .volume {
            let device = ui.audio.outputID
            element.setAccessibilityLabel("Volume")
            element.setAccessibilityMaxValue(100)
            element.read = { [weak ui] in
                guard let ui, ui.audio.outputID == device, ui.audio.writable else { return nil }
                return Double(ui.audio.percent)
            }
            element.describe = { "\(Int($0))%" }
            element.write = { [weak self] value in
                guard let self, let orbit = self.orbit, self.hasControl(.volume),
                    self.ui.audio.outputID == device, self.ui.audio.writable
                else { return false }
                orbit.commitVolume(min(100, max(0, value)) / 100)
                return true
            }
        } else if let track = ui.timeline {
            element.setAccessibilityLabel("Playback position")
            element.setAccessibilityMaxValue(track.duration)
            element.read = { [weak ui] in
                guard let now = ui?.timeline, now.identity == track.identity else { return nil }
                return now.current(Date())
            }
            element.describe = { "\(SongPosition.label($0)) of \(SongPosition.label(track.duration))" }
            element.write = { [weak self] value in
                guard let self, let orbit = self.orbit, self.hasControl(.seek),
                    var now = self.ui.timeline, now.identity == track.identity
                else { return false }
                now.seconds = min(max(0, value), max(0, now.duration - 0.1))
                now.sampled = Date()
                orbit.commitSeek(now)
                return true
            }
        }
        return element
    }

    private func hasControl(_ action: Action, help: String? = nil) -> Bool {
        guard !transitioning, window?.isVisible == true else { return false }
        displayIfNeeded()
        return ui.hits.contains { $0.action == action && (help == nil || $0.help == help) }
    }

    override func accessibilityChildren() -> [Any]? {
        guard let window else { return [] }
        let output = ui.audio.outputID
        let player = ui.player?.id
        return ui.hits.map { hit -> NSAccessibilityElement in
            let frame = window.convertToScreen(convert(hit.rect, to: nil))
            if hit.action == .volume || hit.action == .seek {
                let control = slider(hit.action)
                control.setAccessibilityParent(self)
                control.setAccessibilityFrame(frame)
                return control
            }
            let element = AccessibleAction()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(hit.help)
            if hit.action == .energyPage, face.expanded && ui.power.present {
                element.setAccessibilityValue("\(ui.power.level)%, \(ui.power.caption), \(ui.power.detail)")
            }
            element.setAccessibilityFrame(frame)
            element.pressed = { [weak self] in
                // VoiceOver can retain a control after the underlying page changes.
                guard let self, let orbit = self.orbit, self.hasControl(hit.action, help: hit.help)
                else { return false }
                switch hit.action {
                case .mute: guard self.ui.audio.outputID == output else { return false }
                case .player, .play, .previous, .next, .visualizer:
                    guard self.ui.player?.id == player else { return false }
                default: break
                }
                orbit.act(hit.action)
                return true
            }
            return element
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        ui.draw(in: bounds, face: face, opacity: opacity, separatePlayback: !playback.isHidden && ui.banner == nil)
        if let action = ui.hovered {
            let help = ui.hits.first { $0.action == action }?.help
            if toolTip != help { toolTip = help }
            if help == nil { ui.hovered = nil }
        } else if toolTip != nil {
            toolTip = nil
        }
        if !playback.isHidden { playback.needsDisplay = true }
        if !foreground.isHidden { foreground.needsDisplay = true }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    private func local(_ event: NSEvent) -> Point { convert(event.locationInWindow, from: nil) }
    private func hover(_ action: Action?) {
        if ui.hovered != action {
            ui.hovered = action
            toolTip = ui.hits.first(where: { $0.action == action })?.help
            needsDisplay = true
        }
    }
    override func mouseEntered(with event: NSEvent) {
        if !face.expanded { orbit?.entered() }
        mouseMoved(with: event)
    }
    override func mouseExited(with event: NSEvent) {
        hover(nil)
        if !transitioning { orbit?.exited() }
    }
    override func mouseMoved(with event: NSEvent) {
        guard !transitioning else { return }
        if !face.expanded {
            orbit?.entered()
            return
        }
        hover(ui.hit(local(event)))
    }
    override func rightMouseDown(with event: NSEvent) { orbit?.options() }
    override func mouseDown(with event: NSEvent) {
        guard let orbit else { return }
        if !face.expanded {
            orbit.act(ui.hit(local(event)) ?? .expand)
            return
        }
        // A click during expansion should operate the control it lands on.
        // Finish layout in screen coordinates before resolving its hit region.
        let opening = transitioning
        if opening, let window {
            let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
            orbit.refresh(animated: false)
            displayIfNeeded()
            down = convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        } else {
            down = local(event)
        }
        ui.pressed = ui.hit(down)
        if opening && ui.pressed == .fold {
            ui.pressed = nil
            return
        }
        if ui.pressed == .seek { ui.seekPreview(down, begin: true) }
        if ui.pressed == .volume { changeVolume(down) }
        needsDisplay = true
    }
    private func changeVolume(_ p: Point) {
        guard ui.volumeRect.width > 0 else { return }
        orbit?.commitVolume((p.x - ui.volumeRect.minX) / ui.volumeRect.width)
    }
    override func mouseUp(with event: NSEvent) {
        guard let original = ui.pressed else { return }
        ui.pressed = nil
        needsDisplay = true
        if original == .seek {
            if let request = ui.releaseSeek(local(event)) { orbit?.commitSeek(request) }
            return
        }
        if original == .volume {
            changeVolume(local(event))
            return
        }
        if ui.hit(local(event)) == original { orbit?.act(original) }
    }
    override func mouseDragged(with event: NSEvent) {
        let p = local(event)
        if ui.pressed == .seek {
            ui.seekPreview(p)
            needsDisplay = true
            return
        }
        if ui.pressed == .volume {
            changeVolume(p)
            return
        }
        guard case .file(let url) = ui.pressed, hypot(down.x - p.x, down.y - p.y) > 3, !sending else { return }
        ui.pressed = nil
        guard FileManager.default.fileExists(atPath: url.path) else {
            orbit?.message("File moved or unavailable")
            return
        }
        sending = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(.at(p.x, p.y, 46, 46), contents: ui.fileIcon(url))
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .outsideApplication ? .copy : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        sending = false
        needsDisplay = true
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !sending, sender.draggingSourceOperationMask.contains(.copy),
            sender.draggingPasteboard.availableType(from: [.fileURL]) != nil
        else { return [] }
        guard !ui.shelf.full else {
            orbit?.message(Shelf.Drop.full.rawValue)
            return []
        }
        ui.receiving = true
        orbit?.expand(shelf: true)
        needsDisplay = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        ui.receiving && !ui.shelf.full && sender.draggingSourceOperationMask.contains(.copy) ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        ui.receiving = false
        needsDisplay = true
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggingUpdated(sender) == .copy
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        ui.receiving = false
        return receiveFiles(sender.draggingPasteboard)
    }
    func receiveFiles(_ board: NSPasteboard) -> Bool {
        guard let items = board.pasteboardItems else { return false }
        var count = 0
        var issue: Shelf.Drop?
        for item in items {
            let url = item.string(forType: .fileURL).flatMap { raw in
                raw.utf8.count <= 16384 ? URL(string: raw) : nil
            }
            if let failure = ui.shelf.insert(url) {
                if failure == .full {
                    issue = .full
                    break
                }
                if issue == nil || failure == .invalid { issue = failure }
            } else {
                count += 1
            }
        }
        if let issue {
            orbit?.message(issue.rawValue)
        } else if count > 0 {
            orbit?.flash(.files(count), seconds: 1.8)
        }
        needsDisplay = true
        return count > 0
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        ui.receiving = false
        needsDisplay = true
    }
}
