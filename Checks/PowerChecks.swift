import Foundation

@main struct PowerChecks {
    static func main() {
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
        for repeatLevel in [38, 40, 41, 40, 39] { precondition(trip.sample(reading(repeatLevel)) == nil) }
        precondition(trip.sample(Battery()) == nil)
        precondition(trip.sample(reading(18)) == 20)
        precondition(trip.sample(reading(32, plugged: true)) == nil)
        precondition(trip.sample(reading(32)) == nil)
        precondition(trip.sample(reading(30)) == 30)
        precondition(trip.sample(reading(20)) == 20)
        precondition(trip.sample(reading(9)) == 10)
        var launched = BatterySteps()
        precondition(launched.sample(reading(18)) == nil)
        precondition(launched.sample(reading(10)) == 10)
        print("Battery marks, recharge, sleep jumps, repeated readings, missing data and low startup passed")
    }
}
