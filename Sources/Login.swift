import AppKit
import ServiceManagement

// The switch always reads macOS's actual state, including changes in System Settings.
enum Login {
    static var service: SMAppService { .mainApp }
    static var enabled: Bool { service.status == .enabled }
    static var status: String {
        switch service.status {
        case .enabled: return "enabled"
        case .notRegistered: return "not registered"
        case .requiresApproval: return "requires approval"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            if service.status == .notRegistered || service.status == .notFound { try service.register() }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }

    // A one-time setup command can opt in. Normal launches never override a user's later choice.
    static func handleSetup() {
        let args = CommandLine.arguments.dropFirst()
        guard args.count == 1, let flag = args.first,
            ["--login-status", "--enable-login", "--disable-login"].contains(flag)
        else { return }
        do {
            if flag != "--login-status" { try set(flag == "--enable-login") }
            print("Open at Login — \(status) (\(Bundle.main.bundlePath))")
            if (flag == "--enable-login" && !enabled) || (flag == "--disable-login" && enabled) { exit(2) }
            exit(0)
        } catch {
            print("Open at Login — \(status), \(error as NSError)")
            exit(1)
        }
    }
}

extension Orbit {
    func loginItem() -> NSMenuItem {
        let pending = Login.service.status == .requiresApproval
        let item = NSMenuItem(
            title: pending ? "Allow in Login Items…" : "Open at Login", action: #selector(toggleLogin),
            keyEquivalent: "")
        item.target = self
        item.state = pending ? .mixed : (Login.enabled ? .on : .off)
        return item
    }

    @objc private func toggleLogin() {
        if Login.service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        let turnOn = !Login.enabled
        do {
            try Login.set(turnOn)
            if Login.service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else if Login.enabled != turnOn {
                message("Check Login Items in System Settings")
            }
        } catch {
            message("Couldn’t change the login item")
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
