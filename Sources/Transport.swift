import AppKit

/// Playback commands are fixed at compile time. The UI is the only caller.
enum Transport {
    case previous, toggle, next
    var mediaKey: Int {
        switch self {
        case .previous: return 20
        case .toggle: return 16
        case .next: return 19
        }
    }
    // Each command is the direct result of a click. No automatic playback or background scripting.
    func perform(_ player: Player, denied: @escaping (String) -> Void) {
        if player.canScript {
            let vlc = player.id == "org.videolan.vlc"
            let code: String
            switch self {
            case .previous: code = vlc ? "VLC3" : "Prev"
            case .toggle: code = vlc ? "VLC1" : "PlPs"
            case .next: code = vlc ? "VLC4" : "Next"
            }
            guard let app = MusicIdentity.runningPlayer(player.id) else {
                denied("Player closed")
                return
            }
            let pid = app.processIdentifier
            DispatchQueue.global(qos: .userInitiated).async {
                let receiver = NSAppleEventDescriptor(processIdentifier: pid)
                let command = NSAppleEventDescriptor(
                    eventClass: appleEventCode(vlc ? "VLC#" : "hook"), eventID: appleEventCode(code),
                    targetDescriptor: receiver, returnID: -1, transactionID: 0)
                do {
                    let reply = try command.sendEvent(options: [.waitForReply, .canInteract], timeout: 30)
                    if let error = reply.paramDescriptor(forKeyword: appleEventCode("errn")), error.int32Value != 0
                    {
                        DispatchQueue.main.async { denied("Command unavailable") }
                    }
                } catch {
                    DispatchQueue.main.async { denied("Check Automation access") }
                }
            }
        } else if CGPreflightPostEventAccess() {
            for phase in [0xA, 0xB] {
                let event = NSEvent.otherEvent(
                    with: .systemDefined, location: .zero,
                    modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(phase << 8)), timestamp: 0,
                    windowNumber: 0,
                    context: nil, subtype: 8, data1: (mediaKey << 16) | (phase << 8), data2: -1)
                event?.cgEvent?.post(tap: .cghidEventTap)
            }
        } else {
            denied("Media keys")
        }
    }
}
