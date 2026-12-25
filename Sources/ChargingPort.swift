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
    }
    typealias Snapshot = [ChargingPort: Reading]
    private var baseline: Snapshot = [:]
    private(set) var last: ChargingPort?
    private(set) var cable: ChargingPort?

    static func snapshot() -> Snapshot {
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
            let active =
                (value("ConnectionActive") as? Bool == true) || ((value("PlugOrientation") as? Int ?? 0) > 0)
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
            if property("ExternalConnected") as? Bool == true,
                let contracts = property("PortControllerInfo") as? [[String: Any]]
            {
                markSource(contracts, in: &ports)
            }
        }
        return ports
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

    mutating func observe(plugged: Bool, ports: Snapshot = Self.snapshot(), preference: ChargingPort = .preference)
    {
        if plugged {
            if let jack = Self.detect(ports, since: baseline) { last = jack }
            cable = preference == .automatic || preference == .disabled ? (last ?? .magSafe) : preference
        }
        // The USB power contract disappears before the unplug notification.
        // Keep the original route even when another dock is still attached.
        baseline = ports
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
}
