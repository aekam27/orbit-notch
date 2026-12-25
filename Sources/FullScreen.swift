import AppKit

// Scope the decision to the display with Orbit, even when an app on a
// second screen has focus. Application overlays (type 3) are not desktops.
enum FullScreen {
    static func covers(_ frame: CGRect, _ screen: CGRect) -> Bool {
        abs(frame.minX - screen.minX) <= 1 && abs(frame.minY - screen.minY) <= 1
            && abs(frame.maxX - screen.maxX) <= 1 && abs(frame.maxY - screen.maxY) <= 1
    }

    // Borderless video players and games may remain in a regular Space.
    // Only compare the front app's window bounds. No screen pixels or titles.
    static func borderless(_ display: CGDirectDisplayID, pid: pid_t, safeTop: CGFloat) -> Bool {
        let screen = CGDisplayBounds(display)
        // Without Space metadata, a native full-screen window can start just below the camera.
        let inset = CGRect(
            x: screen.minX, y: screen.minY + safeTop, width: screen.width, height: screen.height - safeTop)
        guard
            let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]]
        else { return false }
        for row in rows where row[kCGWindowOwnerPID as String] as? Int32 == pid {
            guard let level = row[kCGWindowLayer as String] as? Int, level >= 0, level < 25,
                (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                let frame = row[kCGWindowBounds as String] as? [String: Double],
                let x = frame["X"], let y = frame["Y"], let w = frame["Width"], let h = frame["Height"]
            else { continue }
            let bounds = CGRect(x: x, y: y, width: w, height: h)
            if covers(bounds, screen) || (safeTop > 0 && covers(bounds, inset)) { return true }
        }
        return false
    }
}

final class SpaceObserver {
    var changed: ((Bool) -> Void)?
    private var revision = 0
    private var poll: Timer?
    private var retry: DispatchWorkItem?
    private let queue = DispatchQueue(label: "local.orbit.screen-state", qos: .utility)

    func update(notch: Notch, immediate: Bool) {
        guard
            let target = NSScreen.screens.first(where: {
                $0.frame.maxY == notch.top && ($0.frame.minX...$0.frame.maxX).contains(notch.center)
            }),
            let display = target.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else {
            stop()
            changed?(false)
            return
        }
        revision += 1
        let request = revision
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let safeTop = target.safeAreaInsets.top
        let native = immediate ? WindowCompatibility.nativeFullScreen(display) : nil
        if native == true {
            changed?(true)
        } else {
            queue.async { [weak self] in
                let state = immediate ? native : WindowCompatibility.nativeFullScreen(display)
                let value =
                    state == true
                    || (pid.map {
                        FullScreen.borderless(display, pid: $0, safeTop: state == nil ? safeTop : 0)
                    } ?? false)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.revision == request else { return }
                    self.changed?(value)
                }
            }
        }
        if immediate {
            retry?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.update(notch: notch, immediate: false) }
            retry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: work)
            poll?.invalidate()
            let timer = Timer(timeInterval: 1.15, repeats: true) { [weak self] _ in
                self?.update(notch: notch, immediate: false)
            }
            timer.tolerance = 0.18
            timer.fireDate = Date().addingTimeInterval(1.15)
            RunLoop.main.add(timer, forMode: .common)
            poll = timer
        }
    }
    func stop() {
        revision += 1
        retry?.cancel()
        poll?.invalidate()
        poll = nil
    }
    deinit { stop() }
}

/// A transparent full-screen notch passes clicks through to the front app.
/// Observe movement only while this hover target is active. No key, button,
/// scroll or gesture events are requested. No event object is retained.
final class EdgeHover {
    private var monitor: Any?
    private var fallback: Timer?
    private var dwell: DispatchWorkItem?

    func start(moved: @escaping () -> Void) {
        guard monitor == nil, fallback == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in moved() }
        guard monitor == nil else { return }
        // If AppKit cannot install a monitor, preserve the original detection rate.
        let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { _ in moved() }
        timer.tolerance = 0.006
        fallback = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func waitForDwell(_ reveal: @escaping () -> Void) {
        guard dwell == nil else { return }
        let job = DispatchWorkItem { [weak self] in
            self?.dwell = nil
            reveal()
        }
        dwell = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: job)
    }

    func cancelDwell() {
        dwell?.cancel()
        dwell = nil
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        fallback?.invalidate()
        fallback = nil
        cancelDwell()
    }

    deinit { stop() }
}
