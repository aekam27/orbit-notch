import AppKit
import IOKit.hid

// Arm on a folded lid. No motion event is emitted on the way down.
struct DisplayChanges {
    private var folded = false
    mutating func opened(_ degrees: Double) -> Bool {
        guard degrees.isFinite, (0...180).contains(degrees) else { return false }
        if degrees <= 64 { folded = true }
        guard folded, degrees >= 81 else { return false }
        folded = false
        return true
    }
}

/// macOS can report wake and unlock in either order, and can send duplicate
/// notifications. A real sleep selects the lid effect. A launch or an unlock
/// while already awake selects the edge sweep. Only one cue can be pending.
struct DesktopArrival {
    private(set) var asleep = false
    private(set) var locked = false
    private(set) var pending: DisplayCue?
    var blocked: Bool { asleep || locked }

    mutating func launch() { pending = .login }
    mutating func lock() { locked = true }
    mutating func unlock() {
        guard locked else { return }
        locked = false
        if !asleep && pending == nil { pending = .login }
    }
    mutating func sleep() {
        asleep = true
        pending = nil
    }
    mutating func wake() {
        guard asleep else { return }
        asleep = false
        pending = .lidUp
    }

    /// A disabled effect is discarded. A busy screen or an unavailable panel
    /// leaves it pending until the next display or presentation change.
    mutating func next(lid: Bool, greet: Bool, reducedMotion: Bool, available: Bool) -> DisplayCue? {
        guard !blocked, let cue = pending else { return nil }
        guard !reducedMotion, cue == .lidUp ? lid : greet else {
            pending = nil
            return nil
        }
        return available ? cue : nil
    }

    mutating func didPresent(_ cue: DisplayCue) {
        if pending == cue { pending = nil }
    }
}

/// The lid must first pass 64° and then come back through 81° to trigger an
/// opening. Only back off when the screen is stationary and well above both
/// thresholds. A wake from sleep is delivered separately by NSWorkspace.
struct HingeCadence {
    private var lastAngle: Double?
    private var movingUntil = 0.0
    mutating func interval(degrees: Double?, now: TimeInterval) -> TimeInterval {
        guard let degrees else { return 2 }
        if let lastAngle, degrees != lastAngle { movingUntil = now + 0.42 }
        lastAngle = degrees
        if now < movingUntil { return 0.035 }
        return degrees >= 95 ? 0.25 : 0.125
    }
}

// A specific Apple lid sensor, with no keyboard or mouse monitoring.
private final class Hinge {
    private let device: IOHIDDevice
    init?() {
        guard let matching = IOServiceMatching("IOHIDDevice") else { return nil }
        let query = matching as NSMutableDictionary
        query[kIOHIDPrimaryUsagePageKey] = 0x20
        query[kIOHIDPrimaryUsageKey] = 0x8a
        query[kIOHIDVendorIDKey] = 0x05ac
        let service = IOServiceGetMatchingService(kIOMainPortDefault, query)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let sensor = IOHIDDeviceCreate(kCFAllocatorDefault, service),
            IOHIDDeviceOpen(sensor, 0) == kIOReturnSuccess
        else { return nil }
        device = sensor
    }
    deinit { IOHIDDeviceClose(device, 0) }
    private var buffer = [UInt8](repeating: 0, count: 8)
    func read() -> Double? {
        var n = buffer.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 1, &buffer, &n) == kIOReturnSuccess,
            n >= 3, buffer[0] == 1
        else { return nil }
        let degrees = UInt16(buffer[1]) + UInt16(buffer[2]) * 256
        return degrees <= 180 ? Double(degrees) : nil
    }
}

final class DisplayMonitor {
    static var builtIn: CGDirectDisplayID? {
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? CGDirectDisplayID,
                CGDisplayIsBuiltin(number) != 0
            {
                return number
            }
        }
        return nil
    }
    var opened: (() -> Void)?
    private let queue = DispatchQueue(label: "local.orbit.display", qos: .utility)
    private var setup: CGDirectDisplayID?
    private var source: DispatchSourceTimer?
    private var revision = 0

    func follow(_ new: CGDirectDisplayID?) {
        guard new != setup else { return }
        setup = new
        revision += 1
        let ticket = revision
        source?.cancel()
        source = nil
        guard new != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        source = timer
        var filter = DisplayChanges()
        var sensor: Hinge?
        var initial = true
        var cadence = HingeCadence()
        var interval = 0.125
        timer.setEventHandler { [weak self] in
            if initial {
                sensor = Hinge()
                initial = false
            }
            guard let sensor else {
                // Wake notifications still work on a Mac without a readable hinge.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.revision == ticket else { return }
                    self.source?.cancel()
                    self.source = nil
                }
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let degrees = sensor.read()
            let next = cadence.interval(degrees: degrees, now: now)
            if let degrees, filter.opened(degrees) {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.revision == ticket else { return }
                    self.opened?()
                }
            }
            guard interval != next else { return }
            interval = next
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == ticket else { return }
                self.source?.schedule(
                    deadline: .now() + next, repeating: next,
                    leeway: .milliseconds(next < 0.1 ? 4 : 20))
            }
        }
        timer.schedule(deadline: .now(), repeating: 0.125, leeway: .milliseconds(20))
        timer.resume()
    }
    deinit { source?.cancel() }
}
