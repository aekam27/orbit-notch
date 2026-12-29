import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var orbit: Orbit?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let screen = Notch.current {
            orbit = Orbit(notch: screen)
            orbit?.show(expanded: false)
            orbit?.observeActivities()
        } else {
            NotificationCenter.default.addObserver(
                self, selector: #selector(attach),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
    }
    @objc func attach() {
        guard orbit == nil, let screen = Notch.current else { return }
        orbit = Orbit(notch: screen)
        orbit?.show(expanded: false)
        orbit?.observeActivities()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        orbit?.show()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        orbit?.effects.stop()
        orbit?.panel.shutDown()
    }
}
if CommandLine.arguments.dropFirst().first == "--replay" {
    exit(DayReplay.run() ? 0 : 1)
}
Login.handleSetup()
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
