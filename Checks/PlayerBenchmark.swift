import AppKit
import Darwin

/// Exercise an actual layer-backed view on the main run loop with deterministic local data.
/// The transparent panel never takes focus. Only the synthetic process is timed.
@main
enum PlayerBenchmark {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        guard let notch = Notch.current else { fatalError("No screen") }
        let ui = Interface(notch)
        ui.page = .media
        ui.power = Battery(level: 74, present: true)
        ui.player = Player(
            id: "com.apple.Music", name: "Music", icon: nil, title: "Artwork test",
            artist: "Sample artist", playing: true, cover: Motion.sample)
        ui.timeline = SongPosition(identity: "example", duration: 240, seconds: 85, sampled: Date(), playing: true)
        ui.scopeStart = Date.distantPast
        let frame = notch.frame(for: Face.record.size(notch))
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        let surface = Surface(ui, frame: CGRect(origin: .zero, size: frame.size))
        panel.contentView = surface
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let frames = 300
        var intervals = [Double]()
        var index = 0
        var start = ProcessSample()
        for face in [Face.record, .scope] {
            intervals.removeAll(keepingCapacity: true)
            index = 0
            surface.face = face
            panel.setFrame(notch.frame(for: face.size(notch)), display: true)
            surface.syncOrnament()
            surface.needsDisplay = true
            let clock = surface.displayLink(target: surface, selector: #selector(Surface.displayFrame(_:)))
            defer { clock.invalidate() }
            let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
                let tick = CACurrentMediaTime()
                var frame = MusicBands()
                for i in 0..<6 {
                    frame.values[i] = Float(0.5 + 0.35 * sin(Double(index) * 0.17 + Double(i)))
                }
                ui.bands = frame
                ui.history.push(frame, at: Double(index) / 60)
                surface.displayFrame(clock)
                surface.displayIfNeeded()
                CATransaction.flush()
                index += 1
                if index == 30 { start = ProcessSample() }
                if index > 30 {
                    intervals.append((CACurrentMediaTime() - tick) * 1000)
                    if intervals.count == frames {
                        let end = ProcessSample()
                        end.report(since: start, name: String(describing: face), frames: frames)
                        print("Draw and commit p95 ms", intervals.sorted()[frames * 95 / 100])
                        intervals.removeAll(keepingCapacity: true)
                        if index >= 30 + 2 * frames { timer.invalidate() }
                        start = ProcessSample()
                    }
                }
            }
            while timer.isValid {
                RunLoop.main.run(until: Date().addingTimeInterval(0.025))
            }
            precondition(ui.hit(ui.plot.center) == .seek)
            fflush(stdout)
        }
    }
}
