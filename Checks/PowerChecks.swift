import Foundation
import IOKit.ps

@main struct PowerChecks {
    static func checkEstimates() {
        var source: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue, kIOPSIsChargingKey: false,
            kIOPSCurrentCapacityKey: 40, kIOPSMaxCapacityKey: 100,
            kIOPSTimeToEmptyKey: 1200, kIOPSTimeToFullChargeKey: 0,
        ]
        let now = Date(timeIntervalSince1970: 1_798_426_900)
        var controller: [String: Any] = [
            "ExternalConnected": false, "IsCharging": false, "AvgTimeToEmpty": 64,
            "AvgTimeToFull": 65535, "UpdateTime": now.timeIntervalSince1970 - 25,
        ]
        func read() -> Battery? { Battery.reading(source: source, controller: controller, now: now) }
        precondition(read()?.detail == "About 1 hr 4 min left")
        source[kIOPSCurrentCapacityKey] = 30
        controller["AvgTimeToEmpty"] = 41
        precondition(read()?.level == 30 && read()?.detail == "About 41 min left")
        controller["AvgTimeToEmpty"] = 60
        precondition(read()?.detail == "About 1 hr left")
        controller["UpdateTime"] = now.timeIntervalSince1970 - 600
        precondition(read()?.estimate == nil)
        controller["UpdateTime"] = nil
        for value in [-1, 0, 65534, 65535, Int.max] {
            controller["AvgTimeToEmpty"] = value
            precondition(read()?.estimate == nil)
        }
        controller["BatteryData"] = ["AvgTimeToEmpty": 38]
        precondition(read()?.minutesLeft == 38)
        controller["BatteryData"] = nil
        controller["TimeRemaining"] = 33
        precondition(read()?.minutesLeft == 33)
        controller["ExternalConnected"] = true
        precondition(read()?.estimate == nil)
        source[kIOPSTimeToEmptyKey] = 36
        precondition(read()?.minutesLeft == 36)
        controller = [:]
        precondition(read()?.minutesLeft == 36)
        source[kIOPSTimeToEmptyKey] = 1200
        precondition(read()?.detail == "Estimating time left…")

        source[kIOPSPowerSourceStateKey] = kIOPSACPowerValue
        source[kIOPSIsChargingKey] = true
        source[kIOPSTimeToEmptyKey] = 41
        source[kIOPSTimeToFullChargeKey] = 85
        precondition(read()?.minutesLeft == nil && read()?.detail == "About 1 hr 25 min to full")
        controller = [
            "ExternalConnected": false, "AppleRawExternalConnected": false, "IsCharging": false,
            "UpdateTime": now.timeIntervalSince1970 - 1,
        ]
        precondition(read()?.caption == "On battery" && read()?.estimate == nil)
        controller["AppleRawExternalConnected"] = true
        precondition(read()?.plugged == true)
        controller["AppleRawExternalConnected"] = false
        controller["UpdateTime"] = now.timeIntervalSince1970 - 60
        precondition(read()?.plugged == true)
        controller = ["ExternalConnected": true, "IsCharging": true, "AvgTimeToFull": 81, "TimeRemaining": 41]
        precondition(read()?.detail == "About 1 hr 25 min to full")
        source[kIOPSTimeToFullChargeKey] = nil
        precondition(read()?.detail == "About 1 hr 21 min to full")
        controller["AvgTimeToFull"] = 488
        source[kIOPSTimeToFullChargeKey] = -1
        precondition(read()?.detail == "Estimating time to full…")
        source[kIOPSTimeToFullChargeKey] = 195
        precondition(read()?.detail == "About 3 hr 15 min to full")
        controller["AvgTimeToFull"] = 65535
        for value in [-1, 0, 1200, 65535, Int.max] {
            source[kIOPSTimeToFullChargeKey] = value
            precondition(read()?.detail == "Estimating time to full…")
        }
        controller["AvgTimeToFull"] = 28
        source[kIOPSCurrentCapacityKey] = 80
        source[kIOPSIsChargingKey] = false
        precondition(read()?.detail == "Not charging" && read()?.estimate == nil)
        source[kIOPSCurrentCapacityKey] = 100
        source[kIOPSIsChargingKey] = true
        precondition(read()?.caption == "Fully charged" && read()?.estimate == nil)
        source[kIOPSPowerSourceStateKey] = kIOPSBatteryPowerValue
        source[kIOPSCurrentCapacityKey] = 20
        precondition(read()?.charging == false && read()?.estimate == nil)
        source[kIOPSIsChargingKey] = false
        precondition(read()?.minutesLeft == 41 && read()?.minutesToFull == nil)
        source[kIOPSMaxCapacityKey] = 50
        precondition(read()?.level == 40)
        source[kIOPSMaxCapacityKey] = 0
        precondition(read() == nil)
        source[kIOPSMaxCapacityKey] = 100
        source[kIOPSIsPresentKey] = false
        precondition(read() == nil)
        source[kIOPSIsPresentKey] = true
        source[kIOPSTypeKey] = kIOPSUPSType
        precondition(read() == nil && Battery().estimate == nil)
        print("Stuck system time, controller updates, stale readings, time to full, pauses and unplug passed")
    }

    static func main() {
        checkEstimates()
        checkMagSafe()
        func reading(_ level: Int, plugged: Bool = false) -> Battery {
            Battery(level: level, plugged: plugged, charging: plugged, present: true)
        }
        let screen = CGSize(width: 1512, height: 982)
        var empty = ChargingPorts.Snapshot()
        for port in [ChargingPort.magSafe, .leftRear, .leftFront, .right] {
            empty[port] = .init(connected: false, plugs: 3)
            let source = port.origin(in: screen)
            precondition(source.y > 0.8 * screen.height && source.y < screen.height)
            precondition(source.x == (port == .right ? screen.width : 0))
        }
        precondition(ChargingPorts.detect(empty) == nil && ChargingPorts.detect([:]) == nil)
        for port in empty.keys {
            var connected = empty
            connected[port] = .init(connected: true, plugs: 4)
            precondition(ChargingPorts.detect(connected, since: empty) == port)
            precondition(ChargingPorts.detect(connected) == port)
            var route = ChargingPorts()
            route.observe(plugged: false, ports: empty, preference: .automatic)
            route.observe(plugged: true, ports: connected, preference: .automatic)
            precondition(route.path(connected: true, preference: .automatic) == port)
            var after = empty
            after[port == .right ? .leftRear : .right] = .init(connected: true, plugs: 25)
            route.observe(plugged: false, ports: after, preference: .automatic)
            precondition(route.path(connected: false, preference: .automatic) == port)
            precondition(route.path(connected: false, preference: .disabled) == .disabled)
            route.observe(plugged: true, ports: empty, preference: .right)
            route.observe(plugged: false, ports: [:], preference: .automatic)
            precondition(route.path(connected: false, preference: .automatic) == .right)
        }
        var dock = empty
        dock[.leftRear] = .init(connected: true, plugs: 5)
        var charging = dock
        charging[.right] = .init(connected: true, plugs: 4)
        precondition(ChargingPorts.detect(charging, since: dock) == .right)
        precondition(ChargingPorts.detect(charging) == nil)
        charging[.magSafe] = .init(connected: true, plugs: 6)
        precondition(ChargingPorts.detect(charging, since: dock) == .magSafe)
        let supply = [
            "PortControllerMaxPower": 67800, "PortControllerFetStatus": 140, "PortControllerLoserReason": 0,
        ]
        let off = ["PortControllerMaxPower": 0, "PortControllerFetStatus": 0, "PortControllerLoserReason": 1]
        for (i, port) in [ChargingPort.leftRear, .leftFront, .right, .magSafe].enumerated() {
            var contracts = Array(repeating: off, count: 4)
            contracts[i] = supply
            var ports = dock
            ChargingPorts.markSource(contracts, in: &ports)
            precondition(ChargingPorts.detect(ports, since: empty) == port)
        }
        var unclear = empty
        ChargingPorts.markSource([supply, supply, off, off], in: &unclear)
        precondition(ChargingPorts.detect(unclear) == nil)
        ChargingPorts.markSource([supply, off], in: &unclear)
        precondition(ChargingPorts.detect(unclear) == nil)
        print("Charging port selection, power contracts, geometry, extra dock and missing data passed")
        var trip = BatterySteps()
        precondition((0...100).reversed().compactMap { trip.sample(reading($0)) } == [40, 30, 20, 10])
        precondition((0...100).compactMap { trip.sample(reading($0, plugged: true)) }.isEmpty)
        precondition(trip.sample(reading(93)) == nil)
        precondition(trip.sample(reading(50)) == nil)
        precondition(trip.sample(reading(38)) == 40)
        precondition(trip.next(below: 41) == 30)
        for repeatLevel in [38, 40, 41, 40, 39] { precondition(trip.sample(reading(repeatLevel)) == nil) }
        precondition(trip.sample(Battery()) == nil)
        precondition(trip.sample(reading(18)) == 20)
        precondition(trip.sample(reading(32, plugged: true)) == nil)
        precondition(trip.next(below: 32) == 30)
        precondition(trip.sample(reading(32)) == nil)
        precondition(trip.sample(reading(30)) == 30)
        precondition(trip.sample(reading(20)) == 20)
        precondition(trip.sample(reading(9)) == 10)
        var launched = BatterySteps()
        precondition(launched.sample(reading(18)) == nil)
        precondition(launched.sample(reading(10)) == 10)
        print("Battery marks, recharge, sleep jumps, repeated readings, missing data and low startup passed")
    }

    static func checkMagSafe() {
        typealias Change = ChargingPorts.Change
        for usb in [ChargingPort.leftFront, .leftRear, .right] {
            for primary in [ChargingPort.magSafe, usb] {
                var route = ChargingPorts()
                var both: ChargingPorts.Snapshot = [
                    .magSafe: .init(connected: true, plugs: 3, supplying: primary == .magSafe),
                    usb: .init(connected: true, plugs: 4, supplying: primary == usb),
                ]
                var dock = both
                dock[.magSafe] = .init(connected: false, plugs: 4)
                dock[usb]?.supplying = true
                func sample(_ ports: ChargingPorts.Snapshot, ac: Bool = true) -> Change? {
                    route.observe(plugged: ac, ports: ports, preference: .automatic)
                }
                // Launch with both cables, and ignore a missing read during negotiation.
                precondition(sample(both) == nil && sample([:]) == nil)
                precondition(sample(dock) == Change(port: .magSafe, connected: false, magSafeOnly: true))
                precondition(sample(dock) == nil && route.last == usb)
                both[.magSafe] = .init(connected: true, plugs: 5, supplying: primary == .magSafe)
                precondition(sample(both) == Change(port: .magSafe, connected: true, magSafeOnly: true))
                precondition(sample(both) == nil)
                precondition(sample(dock) == Change(port: .magSafe, connected: false, magSafeOnly: true))
                precondition(sample([:], ac: false) == Change(port: usb, connected: false))
                precondition(sample([:], ac: false) == nil)
            }
        }
        var route = ChargingPorts()
        var data: ChargingPorts.Snapshot = [
            .magSafe: .init(connected: true, plugs: 5, supplying: true),
            .right: .init(connected: false, plugs: 0),
        ]
        precondition(route.observe(plugged: true, ports: data, preference: .automatic) == nil)
        data[.right] = .init(connected: true, plugs: 1)
        precondition(route.observe(plugged: true, ports: data, preference: .automatic) == nil)
        // The controller loses its contract, then the contact opens, then
        // the power notification arrives. The USB-C accessory is data-only.
        data[.magSafe]?.supplying = false
        precondition(route.observe(plugged: true, ports: data, preference: .automatic) == nil)
        data[.magSafe] = .init(connected: false, plugs: 6)
        precondition(route.observe(plugged: true, ports: data, preference: .automatic) == nil)
        precondition(
            route.observe(plugged: false, ports: data, preference: .automatic)
                == Change(port: .magSafe, connected: false))
        precondition(route.observe(plugged: false, ports: data, preference: .automatic) == nil)
        data[.right]?.supplying = true
        precondition(
            route.observe(plugged: true, ports: data, preference: .automatic)
                == Change(port: .right, connected: true))
        data[.magSafe] = .init(connected: true, plugs: 7)
        precondition(route.observe(plugged: true, ports: data, preference: .disabled)?.port == .disabled)
        data[.magSafe] = .init(connected: false, plugs: 8)
        precondition(route.observe(plugged: true, ports: data, preference: .leftFront)?.port == .leftFront)
        // A power-only charger can have no USB data link. Its new power
        // contract can arrive a sample later than the mechanical unplug.
        let mag: ChargingPorts.Snapshot = [.magSafe: .init(connected: true, plugs: 1, supplying: true)]
        let pending: ChargingPorts.Snapshot = [
            .magSafe: .init(connected: false, plugs: 2), .right: .init(connected: false, plugs: 6),
        ]
        for handoff in [true, false] {
            var fast = ChargingPorts()
            precondition(fast.observe(plugged: true, ports: mag, preference: .automatic) == nil)
            precondition(fast.observe(plugged: true, ports: pending, preference: .automatic) == nil)
            var final = pending
            final[.right]?.supplying = handoff
            let out = fast.observe(plugged: handoff, ports: final, preference: .automatic)
            precondition(out == Change(port: .magSafe, connected: false, magSafeOnly: handoff))
            precondition(fast.observe(plugged: handoff, ports: final, preference: .automatic) == nil)
            if handoff { precondition(fast.path(connected: false, preference: .automatic) == .right) }
        }
        print(
            "MagSafe with USB-C power, standby charger, data accessories, duplicate signals and overrides passed")
    }
}
