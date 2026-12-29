import AppKit
import CoreBluetooth
import IOBluetooth

// Passive observation of paired accessories only. No discovery, pairing, or connection attempts.
final class Accessories: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    private var registering = false
    private var generation = 0
    var denied: Bool { CBManager.authorization == .denied || CBManager.authorization == .restricted }
    private var connect: IOBluetoothUserNotification?
    private var disconnect = [String: IOBluetoothUserNotification]()
    private var ready = false
    var signal: ((String, String, Bool) -> Void)?

    func start() {
        guard manager == nil, !denied else { return }
        // Wait asynchronously for the Bluetooth access decision. Initializing classic
        // Bluetooth synchronously before that decision can block the menu bar.
        manager = CBCentralManager(
            delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === manager else { return }
        guard central.state == .poweredOn, CBManager.authorization == .allowedAlways else {
            detach()
            return
        }
        guard connect == nil, !registering else { return }
        registering = true
        let ticket = generation
        DispatchQueue.global(qos: .utility).async { [weak self, weak central] in
            let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter {
                $0.isConnected()
            }
            DispatchQueue.main.async { [weak self, weak central] in
                guard let self, let central, self.manager === central, self.generation == ticket else { return }
                self.registering = false
                guard central.state == .poweredOn, CBManager.authorization == .allowedAlways, self.connect == nil
                else { return }
                self.connect = IOBluetoothDevice.register(
                    forConnectNotifications: self, selector: #selector(self.connected(_:device:)))
                for device in devices { self.observe(device) }
                self.ready = true
            }
        }
    }
    func stop() {
        manager?.delegate = nil
        manager = nil
        detach()
    }
    private func detach() {
        generation += 1
        registering = false
        ready = false
        connect?.unregister()
        connect = nil
        for notification in disconnect.values { notification.unregister() }
        disconnect.removeAll()
    }
    deinit { stop() }

    private func observe(_ device: IOBluetoothDevice) {
        guard let key = device.addressString, disconnect[key] == nil else { return }
        disconnect[key] = device.register(
            forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
    }
    private func report(_ device: IOBluetoothDevice, _ on: Bool) {
        let name = DisplayText.clean(device.name) ?? "Bluetooth device"
        let glyph = Self.glyph(name, device.classOfDevice)
        signal?(name, glyph, on)
    }
    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.connect === note, self.ready, let key = device.addressString,
                device.isPaired(), device.isConnected(), self.disconnect[key] == nil
            else { return }
            self.observe(device)
            self.report(device, true)
        }
    }
    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            // A delayed disconnect must not unregister a newer connection.
            guard let self, let key = device.addressString, self.disconnect[key] === note else { return }
            self.disconnect[key] = nil
            note.unregister()
            if device.isConnected() {
                self.observe(device)
            } else if self.ready {
                self.report(device, false)
            }
        }
    }

    static func glyph(_ name: String, _ kind: UInt32) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("keyboard") { return "keyboard" }
        if n.contains("mouse") { return "computermouse" }
        if n.contains("speaker") || n.contains("boom") { return "hifispeaker.fill" }
        if n.contains("controller") || n.contains("dualsense") { return "gamecontroller.fill" }
        if n.contains("iphone") { return "iphone" }
        if kind & 0x1F00 == 0x0500 {
            if kind & 0x0040 != 0 { return "keyboard" }
            if kind & 0x0080 != 0 { return "computermouse" }
        }
        if n.contains("beats") || n.contains("head") || n.contains("buds") || (kind & 0x1F00) == 0x0400 {
            return "headphones"
        }
        return "antenna.radiowaves.left.and.right"
    }
}
