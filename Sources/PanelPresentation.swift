import AppKit

/// Main-thread presentation of a chosen face. Orbit owns the policy for choosing the face.
/// The panel never changes its top edge or midpoint while interpolating width and height.
final class PanelPresentation {
    private let panel: NotchPanel
    private let surface: Surface
    private var ui: Interface { surface.ui }
    private var motion: Timer?
    private var pulse: CADisplayLink?
    private var sceneFrames: Timer?

    // Render one short burst per reveal. The resting card needs no frame clock.
    private func syncScene(_ face: Face, blocked: Bool) {
        let show =
            !blocked && !ui.reducedMotion && face == .open && ui.page == .today
            && ui.landscape != .classic && Date().timeIntervalSince(ui.sceneStart) < Landscape.duration
        guard show else {
            sceneFrames?.invalidate()
            sceneFrames = nil
            return
        }
        guard sceneFrames == nil else { return }
        let frames = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] frame in
            guard let self else {
                frame.invalidate()
                return
            }
            self.surface.needsDisplay = true
            let age = Date().timeIntervalSince(self.ui.sceneStart)
            if age < 0 || age >= Landscape.duration {
                frame.invalidate()
                self.sceneFrames = nil
            }
        }
        sceneFrames = frames
        RunLoop.main.add(frames, forMode: .common)
    }
    var normalAlpha: CGFloat = 1
    var collapsed: (() -> Void)?

    init(panel: NotchPanel, surface: Surface) {
        self.panel = panel
        self.surface = surface
    }

    func pause() {
        sceneFrames?.invalidate()
        sceneFrames = nil
        pulse?.invalidate()
        pulse = nil
        motion?.invalidate()
        motion = nil
        surface.transitioning = false
    }

    deinit { pause() }

    func show(_ target: Face, animated: Bool, fullScreen: Bool, blocked: Bool) {
        if !fullScreen || target != .hidden {
            if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
            if panel.alphaValue == 0 && normalAlpha > 0 { panel.alphaValue = normalAlpha }
        }
        syncScene(target, blocked: blocked)
        let size = target.size(ui.notch)
        let before = panel.frame.size
        surface.needsDisplay = true
        if target != surface.face || !target.expanded { ui.cancelSeek() }
        let wave =
            !blocked && !ui.reducedMotion
            && ((target.moves && target != .playing && target != .coding)
                || ((target == .record || target == .scope) && ui.player?.playing == true)
                || (target == .open && ui.page == .energy))
        if wave && pulse == nil {
            // Schedule open-player painting at a display refresh boundary.
            let link = surface.displayLink(target: surface, selector: #selector(Surface.displayFrame(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            pulse = link
        } else if !wave {
            pulse?.invalidate()
            pulse = nil
        }
        if target == surface.face && animated
            && (surface.transitioning || panel.frame == ui.notch.frame(for: size))
        {
            surface.syncOrnament()
            return
        }
        motion?.invalidate()
        motion = nil
        surface.face = target
        surface.transitioning = true
        surface.syncOrnament()
        ui.hovered = nil
        ui.pressed = nil
        surface.toolTip = nil
        func finish(_ owner: PanelPresentation) {
            let invisible = fullScreen && target == .hidden
            owner.panel.ignoresMouseEvents = invisible
            owner.panel.alphaValue = invisible ? 0 : owner.normalAlpha
            owner.surface.opacity = 1
            owner.surface.transitioning = false
            owner.panel.setFrame(owner.ui.notch.frame(for: size), display: true)
            if !target.expanded {
                owner.collapsed?()
            }
            owner.surface.syncOrnament()
            owner.panel.hasShadow = target.expanded
            if target.expanded { owner.panel.invalidateShadow() }
            owner.surface.needsDisplay = true
            owner.motion = nil
        }
        if !animated || ui.reducedMotion || before == size {
            finish(self)
            return
        }
        panel.hasShadow = false
        surface.transitioning = true
        surface.opacity = 0
        let start = ProcessInfo.processInfo.systemUptime
        let duration = target.expanded ? 0.158 : 0.126
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let t = CGFloat((ProcessInfo.processInfo.systemUptime - start) / duration)
            if t >= 1 {
                timer.invalidate()
                finish(self)
                return
            }
            // Keep both sides on the same pixel grid, with no endpoint bounce.
            let s = 1 - pow(1 - t, 3)
            let w = before.width + (size.width - before.width) * s
            let h = before.height + (size.height - before.height) * s
            self.surface.opacity = min(1, max(0, (t - 0.08) * 2.25))
            self.surface.needsDisplay = true
            self.panel.setFrame(
                self.ui.notch.frame(for: CGSize(width: (w / 2).rounded() * 2, height: h.rounded())), display: true)
        }
        motion = timer
        RunLoop.main.add(timer, forMode: .common)
    }

}
