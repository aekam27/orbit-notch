import AppKit

private final class EffectView: NSView {
    var metal = false
    override var isFlipped: Bool { !metal }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// All effects share one temporary, transparent, non-interactive overlay.
// The notch panel remains pinned independently, above the arriving light.
final class ScreenOverlay {
    var landscape = Landscape.classic
    private(set) var panel: NotchPanel?
    private(set) var cue: DisplayCue?
    var didFinish: (() -> Void)?
    private var finish: DispatchWorkItem?
    private var playback: PrismPlayback?

    private func display(_ notch: Notch) -> NSScreen? {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        return NSScreen.screens.first { screen in
            guard
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                CGDisplayIsBuiltin(id) != 0
            else { return false }
            return screen.frame.maxY == notch.top && (screen.frame.minX...screen.frame.maxX).contains(notch.center)
        }
    }

    // Let the effect reach or leave the notch before the power card
    // covers the lip of the camera. No animation means no delay for the card.
    @discardableResult
    func play(_ port: ChargingPort, notch: Notch, connected: Bool = true) -> TimeInterval? {
        guard port != .disabled, let screen = display(notch) else { return nil }
        let full = screen.frame
        let tip = Point(x: notch.center - full.minX, y: notch.depth - 1)
        let socket = port.origin(in: full.size)
        if let animation = SeasonalCharge(landscape, port: socket, tip: tip, connected: connected) {
            present(full, lifetime: SeasonalCharge.duration, cue: nil) { animation.install(on: $0) }
            return animation.cardDelay
        }
        if let engine = Prism.ready {
            let scene = PrismScene.charging(port: socket, connected: connected)
            let light = PrismPlayback(
                engine: engine, scene: scene, screen: screen, tip: tip, cutout: notch.cutout)
            present(full, lifetime: scene.duration, cue: nil, light: light) { _ in }
            return connected ? 0.84 : 0.29
        }
        let left = port == .right ? max(full.minX, notch.center - 230) : full.minX
        let right = port == .right ? full.maxX : min(full.maxX, notch.center + 230)
        let region = Box(x: left, y: full.minY, width: right - left, height: full.height)
        let bolt = Bolt(
            from: port.origin(in: region.size), to: Point(x: notch.center - left, y: notch.depth - 2),
            seed: 42719, returning: !connected)
        present(region, lifetime: Bolt.lifetime, cue: nil) {
            bolt.install(on: $0)
        }
        return connected ? Bolt.arrival + 0.08 : 0.23
    }

    @discardableResult
    func play(_ scene: DisplayCue, notch: Notch) -> Bool {
        guard let screen = display(notch) else { return false }
        let frame = screen.frame
        let target = Point(x: notch.center - frame.minX, y: notch.depth - 1)
        if let art = SeasonalDisplay(landscape, scene, frame.size, target) {
            present(frame, lifetime: scene.duration, cue: scene) { art.install(on: $0) }
        } else if let engine = Prism.ready, scene == .lidUp {
            let light = PrismPlayback(
                engine: engine, scene: .opening, screen: screen, tip: target, cutout: notch.cutout)
            present(frame, lifetime: scene.duration, cue: scene, light: light) { _ in }
        } else {
            let art = DisplayMotion(scene, frame.size, target)
            present(frame, lifetime: scene.duration, cue: scene) { art.install(on: $0) }
        }
        return panel?.isVisible == true
    }

    private func present(
        _ region: Box, lifetime: Double, cue: DisplayCue?, light: PrismPlayback? = nil,
        draw: (CALayer) -> Void
    ) {
        stop()
        let panel = NotchPanel(rect: region)
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = false
        panel.setAccessibilityElement(false)
        let stage = EffectView(frame: Box(origin: .zero, size: region.size))
        if let light {
            stage.metal = true
            stage.layer = light.layer
        }
        stage.wantsLayer = true
        panel.contentView = stage
        guard let root = stage.layer else {
            panel.shutDown()
            return
        }
        self.panel = panel
        self.cue = cue
        self.playback = light
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.reveal()
        draw(root)
        CATransaction.commit()
        light?.play(in: stage)
        scheduleRemoval(panel, after: light.map { $0.end - CACurrentMediaTime() } ?? lifetime)
    }
    private func scheduleRemoval(_ panel: NotchPanel, after lifetime: Double) {
        finish?.cancel()
        let done = DispatchWorkItem { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            self.stop()
            self.didFinish?()
        }
        finish = done
        DispatchQueue.main.asyncAfter(deadline: .now() + lifetime + 0.025, execute: done)
    }
    func stop() {
        finish?.cancel()
        finish = nil
        playback?.stop()
        playback = nil
        panel?.shutDown()
        panel = nil
        cue = nil
    }
    deinit { stop() }
}
