import AppKit
import IOKit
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

struct Battery: Equatable {
    var level = 0
    var plugged = false
    var charging = false
    var present = false
    var minutesLeft: Int?
    var minutesToFull: Int?

    var estimate: String? {
        guard present else { return nil }
        let duration: Int?
        if plugged {
            duration = charging && level < 100 ? minutesToFull : nil
        } else {
            duration = !charging && level > 0 ? minutesLeft : nil
        }
        guard let minutes = duration, minutes > 0 else { return nil }
        let h = minutes / 60
        let m = minutes % 60
        let value = h == 0 ? "\(m) min" : (m == 0 ? "\(h) hr" : "\(h) hr \(m) min")
        return charging ? "About \(value) to full" : "About \(value) left"
    }
    var caption: String {
        if !present { return "Power" }
        if !plugged { return "On battery" }
        if level >= 100 { return "Fully charged" }
        return charging ? "Charging" : "Plugged in"
    }
    var detail: String {
        if !present { return "Battery information unavailable" }
        if let estimate { return estimate }
        if !plugged { return level == 0 ? "Connect your charger" : "Estimating time left…" }
        if level >= 100 { return "Connected to power" }
        return charging ? "Estimating time to full…" : "Not charging"
    }

    // Use a single controller snapshot so a cable change cannot mix time-to-empty
    // from one sample with the charging state from another.
    private static func controllerSnapshot() -> [String: Any] {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return [:] }
        defer { IOObjectRelease(battery) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(battery, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS
        else { return [:] }
        return properties?.takeRetainedValue() as? [String: Any] ?? [:]
    }

    static func reading(source: [String: Any], controller: [String: Any], now: Date = Date()) -> Battery? {
        guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
            source[kIOPSIsPresentKey] as? Bool != false,
            let state = source[kIOPSPowerSourceStateKey] as? String,
            state == kIOPSBatteryPowerValue || state == kIOPSACPowerValue,
            let current = source[kIOPSCurrentCapacityKey] as? Int, current >= 0
        else { return nil }
        let capacity = source[kIOPSMaxCapacityKey] as? Int ?? 100
        guard capacity > 0 else { return nil }
        let level = Int((100 * Double(min(capacity, current)) / Double(capacity)).rounded())
        let plugged = state == kIOPSACPowerValue
        let charging = source[kIOPSIsChargingKey] as? Bool == true
        // A USB accessory can remain visible while IOPS still has its old AC
        // sample. Only a fresh, unambiguous controller disconnect overrides it.
        // A charge pause alone (including at 100%) is never an unplug.
        if plugged, controller["ExternalConnected"] as? Bool == false,
            controller["AppleRawExternalConnected"] as? Bool == false,
            controller["IsCharging"] as? Bool == false,
            let updated = controller["UpdateTime"] as? NSNumber,
            (-1...5).contains(now.timeIntervalSince1970 - updated.doubleValue)
        {
            return Battery(level: level, present: true)
        }
        var result = Battery(
            level: level, plugged: plugged, charging: plugged && charging && level < 100, present: true)
        guard (!plugged && !charging && level > 0) || result.charging else { return result }

        // Both sources below report minutes. The aggregate system estimate can
        // include a UPS and was stuck at 72,000 seconds on a draining MacBook.
        func minutes(_ raw: Any?) -> Int? {
            guard let value = raw as? Int, (1...48 * 60).contains(value) else { return nil }
            return value
        }
        let matches =
            controller["ExternalConnected"] as? Bool == plugged
            && controller["IsCharging"] as? Bool == charging
        // Ignore a frozen pre-sleep sample. Some controllers omit the timestamp.
        let fresh =
            (controller["UpdateTime"] as? NSNumber).map {
                (-5...180).contains(now.timeIntervalSince1970 - $0.doubleValue)
            } ?? true
        let hardware = matches && fresh ? controller : [:]
        let data = hardware["BatteryData"] as? [String: Any]
        // The per-source system field can repeat the same 20-hour reading.
        // Only trust that value when the controller independently reports it.
        let system = minutes(source[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey])
        let fallback = system == 20 * 60 ? nil : system
        if charging {
            // During charger negotiation macOS explicitly marks the time as
            // calculating (-1). The controller's initial average is still settling.
            guard source[kIOPSTimeToFullChargeKey] as? Int != -1 else { return result }
            // Once available, use the same charge estimate as the macOS battery menu.
            result.minutesToFull =
                fallback ?? minutes(hardware["AvgTimeToFull"]) ?? minutes(data?["AvgTimeToFull"])
        } else {
            result.minutesLeft =
                minutes(hardware["AvgTimeToEmpty"])
                ?? minutes(data?["AvgTimeToEmpty"])
                ?? minutes(hardware["TimeRemaining"])
                ?? fallback
        }
        return result
    }

    static func read() -> Battery {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return Battery()
        }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            if let battery = reading(source: d, controller: controllerSnapshot()) { return battery }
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

    func next(below level: Int) -> Int? {
        Self.marks.first { $0 < level && !sent.contains($0) }
    }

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
    private var sources = [CFRunLoopSource]()
    private var detailsTimer: Timer?
    var changed: ((Battery) -> Void)?
    init() {
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.changed?(.read())
        }
        // Subscribe to actual AC transitions as well as estimate changes.
        // A full or paused battery can have the same estimate on both sides.
        sources = [
            IOPSNotificationCreateRunLoopSource(callback, pointer)?.takeRetainedValue(),
            IOPSCreateLimitedPowerNotification(callback, pointer)?.takeRetainedValue(),
        ].compactMap { $0 }
        for source in sources {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }
    // The controller can update its estimate without a percentage change or
    // an IOPS notification. Only poll while someone is looking at the details.
    func setDetailsVisible(_ visible: Bool) {
        guard visible, changed != nil else {
            detailsTimer?.invalidate()
            detailsTimer = nil
            return
        }
        guard detailsTimer == nil else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.changed?(.read()) }
        timer.tolerance = 3
        detailsTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        changed?(.read())
    }
    deinit {
        detailsTimer?.invalidate()
        for source in sources { CFRunLoopSourceInvalidate(source) }
    }
}

enum DisplayCue: String, CaseIterable, Equatable {
    case lidUp, login
    var duration: Double { self == .lidUp ? 1.62 : 1.56 }
    var title: String { self == .lidUp ? "Lid Opening" : "Login" }
}

enum Flash: Equatable {
    case power
    case magSafe(Bool)
    case reserve(Int)
    case output(String)
    case files(Int)
    case notice(String)
    case link(String, String, Bool)
    case task(Bool)
    case previewPower(Bool)
    case previewTrack, previewWork
    var powerChange: Bool {
        switch self {
        case .power, .magSafe: return true
        default: return false
        }
    }
    var powerDetails: Bool {
        switch self {
        case .previewPower, .reserve: return true
        default: return powerChange
        }
    }
    var tall: Bool {
        switch self {
        case .link: return true
        default: return powerDetails
        }
    }
    var wing: CGFloat {
        switch self {
        case .power, .previewPower, .magSafe: return 93
        case .reserve: return 101
        case .link: return 103
        case .previewTrack: return 48
        case .task, .previewWork: return 91
        case .output: return 120
        case .files: return 90
        case .notice: return 148
        }
    }
}

enum Face: Equatable {
    case open, record, scope, idle, hidden, playing, shelf, coding
    case flash(Flash)
    var expanded: Bool { self == .open || self == .record || self == .scope }
    func size(_ n: Notch) -> CGSize {
        var wing: CGFloat
        switch self {
        case .idle: wing = 57
        case .playing: wing = 48
        case .coding: wing = 91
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
    case hover, idle, lidMotion, greetings, charging, batterySteps, audio, artwork, liveWaves, bluetooth, codex,
        output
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
        case .output: return "Audio output changes"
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
    var full: Bool { urls.count >= Self.limit }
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
    enum Drop: String {
        case invalid = "Use local files or folders"
        case duplicate = "Already on shelf"
        case full = "Shelf full · five items maximum"
    }

    mutating func insert(_ url: URL?) -> Drop? {
        guard let url, Self.accepts(url) else { return .invalid }
        // Compare local paths without resolving symlinks or touching the file.
        func parts(_ file: URL) -> [Substring] {
            file.path(percentEncoded: false).split(separator: "/").filter { $0 != "." }
        }
        let path = parts(url)
        if urls.contains(where: { parts($0) == path }) { return .duplicate }
        guard !full else { return .full }
        urls.append(url)
        return nil
    }
    @discardableResult mutating func add(_ items: [URL]) -> Int {
        let old = urls.count
        for url in items {
            if full { break }
            _ = insert(url)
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
