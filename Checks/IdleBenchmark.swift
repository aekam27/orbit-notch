import AppKit

/// Exercise each quiet subsystem separately. The panel stays transparent and
/// the pointer is fixed for each scene. No system settings change.
@main enum IdleBenchmark {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        guard let notch = Notch.current else { fatalError("No display") }
        func observe(_ name: String) {
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            for _ in 0..<3 {
                let before = ProcessSample()
                RunLoop.main.run(until: Date().addingTimeInterval(12))
                ProcessSample().report(since: before, name: name)
            }
        }
        if Option.lidMotion.enabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            let builtIn = DisplayMonitor.builtIn
        {
            let sensor = DisplayMonitor()
            sensor.follow(builtIn)
            observe("hinge")
            sensor.follow(nil)
        }
        let orbit = Orbit(notch: notch, monitor: false)
        orbit.panel.alphaValue = 0
        orbit.pointerLocation = { NSPoint(x: notch.center, y: notch.top - 300) }
        orbit.setFullScreen(true)
        observe("hidden")
        orbit.setFullScreen(false)
        orbit.pointerLocation = { NSPoint(x: notch.center, y: notch.top - 10) }
        orbit.expand(page: .timer)
        observe("open")
        precondition(orbit.isOpen)
        orbit.fold()
        orbit.panel.shutDown()
        let spaces = SpaceObserver()
        spaces.update(notch: notch, immediate: true)
        observe("spaces")
        spaces.stop()
    }
}
