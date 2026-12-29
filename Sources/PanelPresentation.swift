import AppKit

/// Main-thread presentation of a chosen face. Orbit owns the policy for choosing the face.
/// The panel never changes its top edge or midpoint while interpolating width and height.
final class PanelPresentation {
    private let panel: NotchPanel
    private let surface: Surface
    private var ui: Interface { surface.ui }
    private var motion: Timer?
    private var pulse: CADisplayLink?
    private var pulseEnd: DispatchWorkItem?
    private var drawingUntil: Date?
    var drawingFrames: Bool { pulse != nil }
    var normalAlpha: CGFloat = 1
    var collapsed: (() -> Void)?

    init(panel: NotchPanel, surface: Surface) {
        self.panel = panel
        self.surface = surface
    }

    func pause() {
        stopDrawing()
        motion?.invalidate()
        motion = nil
        surface.transitioning = false
    }

    deinit { pause() }

    private func stopDrawing() {
        pulseEnd?.cancel()
        pulseEnd = nil
        pulse?.invalidate()
        pulse = nil
        drawingUntil = nil
    }

    // Alert visibility and motion have different lifetimes. Once a checkmark,
    // sweep or gauge settles, only new data or user input needs another draw.
    private func updateDrawing(for target: Face, blocked: Bool) {
        guard !blocked, !ui.reducedMotion else { return stopDrawing() }
        let end: Date
        switch target {
        case .open where ui.page == .energy && ui.power.present:
            end = ui.energyStart.addingTimeInterval(Motion.reservoirDuration)
        case .flash(.reserve):
            end = ui.activityStart.addingTimeInterval(Motion.reservoirDuration)
        case .open where ui.page == .today && ui.landscape != .classic:
            end = ui.sceneStart.addingTimeInterval(Landscape.duration)
        case .flash(.task):
            end = ui.activityStart.addingTimeInterval(0.46)
        case .flash(.power), .flash(.magSafe), .flash(.previewPower):
            end = ui.activityStart.addingTimeInterval(1.9)
        case .flash(.output), .flash(.files), .flash(.notice):
            guard ui.seasonalBadge != nil else { return stopDrawing() }
            end = ui.activityStart.addingTimeInterval(1.12)
        case .flash(.link) where ui.seasonalBadge != nil:
            end = ui.activityStart.addingTimeInterval(1.46)
        case .flash(.link), .flash(.previewTrack), .flash(.previewWork):
            end = .distantFuture
        case .record, .scope:
            guard ui.player?.playing == true else { return stopDrawing() }
            end = .distantFuture
        default: return stopDrawing()
        }
        let remaining = end.timeIntervalSinceNow
        guard remaining > 0 else { return stopDrawing() }
        guard end != drawingUntil else { return }
        drawingUntil = end
        pulseEnd?.cancel()
        pulseEnd = nil
        if pulse == nil {
            let link = surface.displayLink(target: surface, selector: #selector(Surface.displayFrame(_:)))
            link.add(to: .main, forMode: .common)
            pulse = link
        }
        let rate: Float = target == .open && ui.page == .today ? 30 : 60
        pulse?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: rate, preferred: rate)
        if end != .distantFuture {
            let stop = DispatchWorkItem { [weak self] in
                guard let self, self.drawingUntil == end else { return }
                self.stopDrawing()
                self.surface.needsDisplay = true
            }
            pulseEnd = stop
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: stop)
        }
    }

    func show(_ target: Face, animated: Bool, fullScreen: Bool, blocked: Bool) {
        if !fullScreen || target != .hidden {
            if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
            if panel.alphaValue == 0 && normalAlpha > 0 { panel.alphaValue = normalAlpha }
        }
        let size = target.size(ui.notch)
        let before = panel.frame.size
        surface.needsDisplay = true
        if target != surface.face || !target.expanded { ui.cancelSeek() }
        updateDrawing(for: target, blocked: blocked)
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
