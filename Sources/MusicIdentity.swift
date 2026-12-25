import AppKit
import Security

/// A bundle ID is a discovery hint, never authority to open an audio tap.
/// This is the designated requirement of Apple's built-in Music application.
enum MusicIdentity {
    static let identifier = "com.apple.Music"
    private static let requirement: SecRequirement? = {
        let rule = "identifier \"com.apple.Music\" and anchor apple"
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else {
            return nil
        }
        return requirement
    }()

    /// Validate the registered application before launching a currently closed player.
    static func verifiedApplication(at url: URL) -> Bool {
        guard url.isFileURL, let requirement else { return false }
        var app: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &app) == errSecSuccess, let app else { return false }
        return SecStaticCodeCheckValidity(app, [], requirement) == errSecSuccess
    }

    static func verified(_ pid: pid_t) -> Bool {
        guard pid > 0, let requirement else { return false }
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        var guest: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest else {
            return false
        }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }

    // Main thread only. Cache the running instance, never a standalone PID that could be recycled.
    private static var trustedInstance: NSRunningApplication?
    static var current: NSRunningApplication? {
        dispatchPrecondition(condition: .onQueue(.main))
        if let trustedInstance, !trustedInstance.isTerminated { return trustedInstance }
        trustedInstance = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .first { !$0.isTerminated && verified($0.processIdentifier) }
        return trustedInstance
    }

    static func runningPlayer(_ id: String) -> NSRunningApplication? {
        if id == identifier { return current }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }
}
