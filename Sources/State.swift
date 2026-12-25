import AppKit
import IOKit.ps

struct Notch: Equatable {
    var center: CGFloat
    var top: CGFloat
    var cutout: CGFloat
    var depth: CGFloat

    static var current: Notch? {
        let screens = NSScreen.screens
        guard let display = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first else {
            return nil
        }
        if display.safeAreaInsets.top > 0,
            let left = display.auxiliaryTopLeftArea,
            let right = display.auxiliaryTopRightArea,
            right.minX > left.maxX
        {
            return Notch(
                center: (left.maxX + right.minX) / 2, top: display.frame.maxY,
                cutout: ceil(right.minX - left.maxX), depth: ceil(display.safeAreaInsets.top))
        }
        // A small virtual notch when the lid is closed.
        return Notch(center: display.frame.midX, top: display.frame.maxY, cutout: 58, depth: 25)
    }

    var wide: CGFloat { max(414, cutout + 229) }
    var tall: CGFloat { max(32, depth) + 103 }
    func frame(for size: CGSize) -> CGRect {
        CGRect(x: center - size.width / 2, y: top - size.height, width: size.width, height: size.height)
    }
}

struct FocusClock: Equatable {
    private(set) var minutes: Int
    private(set) var held: TimeInterval
    private(set) var deadline: Date?

    init(minutes: Int = 25) {
        self.minutes = minutes
        self.held = TimeInterval(minutes * 60)
    }
    var total: TimeInterval { TimeInterval(minutes * 60) }
    var running: Bool { deadline != nil }
    var started: Bool { running || held < total }
    func remaining(_ now: Date = Date()) -> TimeInterval {
        max(0, min(total, deadline?.timeIntervalSince(now) ?? held))
    }
    func label(_ now: Date = Date()) -> String {
        let t = Int(ceil(remaining(now)))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }
    mutating func toggle(_ now: Date = Date()) {
        if running {
            held = remaining(now)
            deadline = nil
        } else {
            deadline = now.addingTimeInterval(held)
        }
    }
    mutating func reset() { self = FocusClock(minutes: minutes) }
    @discardableResult mutating func finishIfDue(_ now: Date = Date()) -> Bool {
        guard running, remaining(now) <= 0 else { return false }
        reset()
        return true
    }
}

struct Battery: Equatable {
    var level = 100
    var plugged = false
    var charging = false
    var present = false
    var minutesLeft: Int?
    var estimate: String? {
        guard let minutesLeft, minutesLeft > 0, !plugged else { return nil }
        let h = minutesLeft / 60
        let m = minutesLeft % 60
        let value = h == 0 ? "\(m) min" : (m == 0 ? "\(h) hr" : "\(h) hr \(m) min")
        return "About \(value) left"
    }
    var caption: String {
        if !present { return "Power" }
        if !plugged { return "On battery" }
        if charging { return "Charging" }
        return level >= 100 ? "Charged" : "Plugged in"
    }
    static func read() -> Battery {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return Battery()
        }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let value = d[kIOPSCurrentCapacityKey] as? Int
            else { continue }
            let capacity = max(1, d[kIOPSMaxCapacityKey] as? Int ?? 100)
            let seconds = IOPSGetTimeRemainingEstimate()
            return Battery(
                level: min(100, max(0, Int(round(100 * Double(min(capacity, max(0, value))) / Double(capacity))))),
                plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                charging: d[kIOPSIsChargingKey] as? Bool ?? false, present: true,
                minutesLeft: seconds.isFinite && seconds > 0 && seconds < 604800
                    ? max(1, Int((seconds / 60).rounded())) : nil)
        }
        return Battery()
    }
}

// A reading can jump over several marks after sleep. Send only the lowest
// one crossed. Only a recharge above a mark makes it eligible again.
struct BatterySteps {
    static let marks = [40, 30, 20, 10]
    private var previous: Battery?
    private var sent = Set<Int>()

    mutating func sample(_ value: Battery) -> Int? {
        guard value.present, (0...100).contains(value.level) else { return nil }
        defer { previous = value }
        if value.plugged || value.charging {
            sent = sent.filter { $0 >= value.level }
            return nil
        }
        guard let old = previous, old.level > value.level else { return nil }
        var lowest: Int?
        for mark in Self.marks where old.level > mark && value.level <= mark {
            if sent.insert(mark).inserted { lowest = mark }
        }
        return lowest
    }
}

final class PowerMonitor {
    private var source: CFRunLoopSource?
    var changed: ((Battery) -> Void)?
    init() {
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(
            { context in
                guard let context else { return }
                let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.changed?(.read())
            }, pointer)?.takeRetainedValue()
        {
            self.source = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }
    deinit { if let source { CFRunLoopSourceInvalidate(source) } }
}

enum DisplayCue: String, CaseIterable, Equatable {
    case lidUp, login
    var duration: Double { self == .lidUp ? 1.62 : 1.56 }
    var title: String { self == .lidUp ? "Lid Opening" : "Login" }
}

enum Flash: Equatable {
    case power
    case reserve(Int)
    case complete
    case files(Int)
    case notice(String)
    case link(String, String, Bool)
    case task(Bool)
    case previewPower(Bool)
    case previewTrack, previewWork
    var powerDetails: Bool {
        switch self {
        case .power, .previewPower, .reserve: return true
        default: return false
        }
    }
    var tall: Bool {
        switch self {
        case .power, .previewPower, .reserve, .link: return true
        default: return false
        }
    }
    var moves: Bool {
        switch self {
        case .power, .previewPower, .reserve, .link, .previewTrack, .previewWork, .task, .complete: return true
        default: return false
        }
    }
    var wing: CGFloat {
        switch self {
        case .power, .previewPower: return 93
        case .reserve: return 101
        case .link: return 103
        case .previewTrack: return 48
        case .task, .previewWork: return 91
        case .complete: return 98
        case .files: return 90
        case .notice: return 148
        }
    }
}

enum Face: Equatable {
    case open, record, scope, idle, hidden, playing, timer, shelf, coding
    case flash(Flash)
    var moves: Bool {
        switch self {
        case .playing, .coding: return true
        case .flash(let value): return value.moves
        default: return false
        }
    }
    var expanded: Bool { self == .open || self == .record || self == .scope }
    func size(_ n: Notch) -> CGSize {
        var wing: CGFloat
        switch self {
        case .idle: wing = 57
        case .playing: wing = 48
        case .coding: wing = 91
        case .timer: wing = 60
        case .shelf: wing = 43
        case .flash(let event):
            if case .reserve = event {
                return CGSize(
                    width: ceil(max(380, n.cutout + 2 * event.wing) / 2) * 2, height: max(32, n.depth) + 62)
            }
            if event.tall {
                return CGSize(width: ceil(max(375, n.cutout + 2 * event.wing) / 2) * 2, height: n.depth + 48)
            }
            wing = event.wing
        case .hidden: return CGSize(width: 2 * ceil(n.cutout / 2 + 2), height: n.depth + 1)
        case .open: return CGSize(width: n.wide, height: n.tall)
        case .record: return CGSize(width: n.wide, height: n.tall + 82)
        case .scope: return CGSize(width: n.wide, height: n.tall + 100)
        }
        return CGSize(width: ceil(n.cutout / 2 + wing) * 2, height: n.depth + 2)
    }
}

enum Option: String, CaseIterable {
    case hover, idle, lidMotion, greetings, charging, batterySteps, audio, artwork, liveWaves, bluetooth, codex
    var title: String {
        switch self {
        case .hover: return "Open on hover"
        case .idle: return "Show battery when idle"
        case .lidMotion: return "Lid opening"
        case .greetings: return "Login and unlock animation"
        case .charging: return "Show power changes"
        case .batterySteps: return "Battery alerts at 40, 30, 20 and 10%"
        case .audio: return "Show playing audio"
        case .artwork: return "Apple Music album covers"
        case .liveWaves: return "Live Apple Music waves"
        case .bluetooth: return "Bluetooth connections"
        case .codex: return "Codex activity"
        }
    }
    var enabled: Bool {
        get { (UserDefaults.standard.object(forKey: rawValue) as? Bool) ?? (self != .idle) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
}

struct Shelf {
    static let limit = 5
    private(set) var urls = [URL]()
    /// The shelf retains local references only. It never resolves aliases or opens dropped files.
    static func accepts(_ url: URL) -> Bool {
        guard url.isFileURL, url.baseURL == nil, url.user == nil, url.password == nil,
            url.port == nil, url.query == nil, url.fragment == nil,
            url.absoluteString.utf8.count <= 16384
        else { return false }
        let host = url.host?.lowercased() ?? ""
        let path = url.path(percentEncoded: false)
        return (host.isEmpty || host == "localhost") && path.hasPrefix("/") && !path.hasPrefix("//")
            && !path.utf8.contains(0)
    }
    @discardableResult mutating func add(_ items: [URL]) -> Int {
        let old = urls.count
        for url in items {
            if urls.count >= Self.limit { break }
            guard Self.accepts(url), !urls.contains(url) else { continue }
            urls.append(url)
        }
        return urls.count - old
    }
    mutating func forget(_ item: URL) { urls.removeAll { $0 == item } }
    mutating func clear() { urls.removeAll() }
}

/// Bound unsolicited metadata before measuring or drawing it. Keep Unicode text and emoji,
/// including joiners, while dropping line controls and explicit direction overrides.
enum DisplayText {
    static func clean(_ input: String?) -> String? {
        guard let input else { return nil }
        var result = ""
        for scalar in input.unicodeScalars.prefix(512) {
            switch scalar.value {
            case 0...31, 127...159, 0x2028...0x202E, 0x2066...0x2069: continue
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result.isEmpty ? nil : result
    }
}
