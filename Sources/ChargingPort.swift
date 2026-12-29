import Foundation
import IOKit

enum ChargingPort: String, CaseIterable {
    case automatic, magSafe, leftRear, leftFront, right, disabled

    static var preference: ChargingPort {
        get { UserDefaults.standard.string(forKey: "chargingPort").flatMap(Self.init(rawValue:)) ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "chargingPort") }
    }
    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .magSafe: return "MagSafe"
        case .leftRear: return "USB-C · Left rear"
        case .leftFront: return "USB-C · Left front"
        case .right: return "USB-C · Right"
        case .disabled: return "Off"
        }
    }

    // Map the chassis onto the closest edge of the panel. The hinge is
    // the bottom edge in this top-down screen coordinate system.
    func origin(in size: CGSize) -> CGPoint {
        let inset: CGFloat
        switch self {
        case .leftRear: inset = 0.073
        case .leftFront: inset = 0.144
        case .right: inset = 0.102
        default: inset = 0.018
        }
        return CGPoint(x: self == .right ? size.width : 0, y: size.height * (1 - inset))
    }
}

struct ChargingPorts {
    struct Reading {
        let connected: Bool
        let plugs: Int?
        var supplying = false

        var attached: Bool { connected || supplying }
    }
    struct Change: Equatable {
        let port: ChargingPort
        let connected: Bool
        // The connector moved while the Mac stayed on external power.
        var magSafeOnly = false
    }
    typealias Snapshot = [ChargingPort: Reading]
    private var baseline: Snapshot = [:]
    private var onAC: Bool?
    private var hasPowerContract = false
    private(set) var last: ChargingPort?
    private(set) var cable: ChargingPort?

    static func snapshot(expectAC: Bool = false) -> Snapshot {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleHPMInterface"), &iterator)
                == KERN_SUCCESS
        else { return [:] }
        defer { IOObjectRelease(iterator) }
        var ports = Snapshot()
        while case let port = IOIteratorNext(iterator), port != 0 {
            defer { IOObjectRelease(port) }
            func value(_ property: String) -> Any? {
                IORegistryEntryCreateCFProperty(port, property as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue()
            }
            guard let type = value("PortTypeDescription") as? String else { continue }
            let side: ChargingPort
            if type.hasPrefix("MagSafe") {
                side = .magSafe
            } else if type == "USB-C" {
                let location = IORegistryEntrySearchCFProperty(
                    port, kIOServicePlane, "port-location" as CFString, kCFAllocatorDefault,
                    IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively))
                let name: String =
                    (location as? String) ?? (location as? Data).map {
                        String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
                    } ?? ""
                if name.hasPrefix("right") {
                    side = .right
                } else if name == "left-front" {
                    side = .leftFront
                } else if name.hasPrefix("left") {
                    side = .leftRear
                } else {
                    // Fallback for the three USB-C connectors on Mac15,6.
                    switch value("PortNumber") as? Int {
                    case 1: side = .leftRear
                    case 2: side = .leftFront
                    case 3: side = .right
                    default: continue
                    }
                }
            } else {
                continue
            }
            guard let active = contact(port) else { continue }
            ports[side] = Reading(connected: active, plugs: value("Plug Event Count") as? Int)
        }
        // A power-only cable can charge while ConnectionActive remains false.
        // Read the power contracts, independently of USB data connections.
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if battery != 0 {
            defer { IOObjectRelease(battery) }
            func property(_ name: String) -> Any? {
                IORegistryEntryCreateCFProperty(battery, name as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue()
            }
            let external = property("ExternalConnected") as? Bool
            // The controller sometimes reports a genuine loss of AC before
            // IOPS. Wait for that notification instead of announcing a handoff.
            if expectAC && external == false { return [:] }
            if external == true,
                let contracts = property("PortControllerInfo") as? [[String: Any]]
            {
                markSource(contracts, in: &ports)
            }
        }
        return ports
    }

    // A missing property during power negotiation is not a disconnect.
    static func contact(_ port: io_service_t) -> Bool? {
        func value(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(port, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        let active = value("ConnectionActive") as? Bool
        if active == true { return true }
        if let orientation = value("PlugOrientation") as? Int { return orientation > 0 }
        return active
    }

    static func markSource(_ controllers: [[String: Any]], in ports: inout Snapshot) {
        // This Mac's three USB-C controllers in device tree order, then MagSafe.
        // Ignore unknown topologies or incomplete contracts during negotiation.
        let layout: [ChargingPort] = [.leftRear, .leftFront, .right, .magSafe]
        guard controllers.count == layout.count, layout.allSatisfy({ ports[$0] != nil }) else { return }
        let elected = controllers.indices.filter { i in
            let info = controllers[i]
            return (info["PortControllerMaxPower"] as? Int ?? 0) > 0
                && (info["PortControllerFetStatus"] as? Int ?? 0) > 0
                && info["PortControllerLoserReason"] as? Int == 0
        }
        if elected.count == 1, let index = elected.first { ports[layout[index]]?.supplying = true }
    }

    static func detect(_ ports: Snapshot, since previous: Snapshot = [:]) -> ChargingPort? {
        if let jack = ports.first(where: { $0.value.supplying })?.key { return jack }
        let active = ports.filter { $0.value.connected }
        let changed = ports.filter { key, value in
            guard let old = previous[key], let before = old.plugs, let now = value.plugs else { return false }
            return before != now
        }
        let new = active.filter { previous[$0.key]?.connected == false }
        if new.count == 1 { return new.keys.first }
        if active[.magSafe] != nil { return .magSafe }
        let inserted = active.filter { changed[$0.key] != nil }
        if inserted.count == 1 { return inserted.keys.first }
        if changed.count == 1 { return changed.keys.first }
        if active.count == 1 { return active.keys.first }
        return nil
    }

    @discardableResult
    mutating func observe(
        plugged: Bool, ports: Snapshot = Self.snapshot(), preference: ChargingPort = .preference
    ) -> Change? {
        let previous = onAC
        let wasAttached = baseline[.magSafe]?.attached
        let attached = ports[.magSafe]?.attached
        let source = ports.first { $0.value.supplying }?.key
        if previous != true { hasPowerContract = false }
        if plugged && source != nil { hasPowerContract = true }
        // The port can open before the replacement USB-C contract is published.
        // Once this Mac has reported a contract, a data connection alone cannot
        // prove a handoff. Wait for the new supplier or the switch to battery.
        if previous == true, plugged, wasAttached == true, attached == false,
            source == nil, hasPowerContract || !ports.values.contains(where: { $0.connected })
        {
            return nil
        }
        defer {
            onAC = plugged
            // Keep the last good contact through a partial registry read.
            if previous == plugged { baseline.merge(ports) { _, new in new } } else { baseline = ports }
        }
        guard plugged else {
            // Power contracts disappear before the AC notification. Keep the latched route.
            guard previous == true else { return nil }
            return Change(port: path(connected: false, preference: preference), connected: false)
        }

        let automatic = preference == .automatic || preference == .disabled
        if previous != true {
            if let jack = Self.detect(ports, since: baseline) { last = jack }
            cable = automatic ? (last ?? .magSafe) : preference
            guard previous != nil else { return nil }
            return Change(port: path(connected: true, preference: preference), connected: true)
        }

        // A USB data device coming or going must never steal the return path.
        // Only a confirmed power source or a MagSafe edge may change it on AC.
        if let source, source != last {
            last = source
            cable = automatic ? source : preference
        }
        guard let wasAttached, let attached, wasAttached != attached else { return nil }
        if source == nil {
            if attached {
                last = .magSafe
            } else {
                let remaining = ports.filter { $0.key != .magSafe && $0.value.connected }
                if remaining.count == 1 { last = remaining.keys.first }
            }
            if automatic { cable = last }
        }
        // Use the connector that moved for this animation, even if a different
        // controller won the power election both before and after the change.
        return Change(
            port: preference == .automatic ? .magSafe : preference, connected: attached, magSafeOnly: true)
    }

    func path(connected: Bool, preference: ChargingPort = .preference) -> ChargingPort {
        if preference == .disabled { return .disabled }
        if !connected, let cable { return cable }
        return preference == .automatic ? (last ?? .magSafe) : preference
    }

    var selected: ChargingPort {
        let pref = ChargingPort.preference
        return pref == .automatic ? (last ?? .magSafe) : pref
    }

    mutating func forgetContact() {
        baseline[.magSafe] = nil
    }
}

// IOPS can stay silent when two adapters are attached. While on AC, read
// just the MagSafe contact on a cached service. A physical edge is the only
// reason to fetch a new power/port snapshot between IOPS notifications.
final class MagSafeMonitor {
    var changed: (() -> Void)?
    private var service: io_service_t = 0
    private var timer: Timer?
    private var settle: DispatchWorkItem?

    func follow(_ enabled: Bool) {
        guard enabled else {
            timer?.invalidate()
            timer = nil
            settle?.cancel()
            settle = nil
            if service != 0 { IOObjectRelease(service) }
            service = 0
            return
        }
        guard timer == nil else { return }
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("AppleHPMInterface"), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while case let port = IOIteratorNext(iterator), port != 0 {
            let type =
                IORegistryEntryCreateCFProperty(
                    port, "PortTypeDescription" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                as? String
            guard type?.hasPrefix("MagSafe") == true else {
                IOObjectRelease(port)
                continue
            }
            service = port
            var last = ChargingPorts.contact(port)
            let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
                guard let self, let current = ChargingPorts.contact(self.service), current != last else { return }
                last = current
                // Give the power controller and IOPS a chance to finish the handoff.
                self.settle?.cancel()
                let job = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.changed?()
                    // The original contract can outlive the mechanical contact.
                    // Reconcile once after negotiation, even without another IOPS event.
                    guard self.timer != nil else { return }
                    let retry = DispatchWorkItem { [weak self] in self?.changed?() }
                    self.settle = retry
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: retry)
                }
                self.settle = job
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: job)
            }
            timer.tolerance = 0.06
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
            return
        }
    }

    deinit { follow(false) }
}
