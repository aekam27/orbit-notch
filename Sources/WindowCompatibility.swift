import AppKit

/// Only this file may depend on the private SkyLight framework. The app owns the
/// panels it passes here. A public-only build compiles out the entire binding.
protocol PanelAnchor: AnyObject {
    func contains(_ panel: NSPanel) -> Bool
    func pin(_ panel: NSPanel) -> Bool
    func close()
}

enum WindowCompatibility {
    static func makeAnchor() -> PanelAnchor? {
        #if ORBIT_PUBLIC_WINDOWS
            return nil
        #else
            return WindowAnchor()
        #endif
    }

    /// nil means unknown. Only then should the caller use the safe-area heuristic.
    static func nativeFullScreen(_ display: CGDirectDisplayID) -> Bool? {
        #if ORBIT_PUBLIC_WINDOWS
            return nil
        #else
            guard let api = WindowAnchor.bindings,
                let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
            else { return nil }
            let connection = api.connection()
            guard connection != 0,
                let all = api.spaces(connection)?.takeRetainedValue() as? [[String: Any]],
                let kind = activeKind(
                    all, uuid: CFUUIDCreateString(nil, uuid) as String,
                    main: CGDisplayIsMain(display) != 0)
            else { return nil }
            return kind == 4
        #endif
    }

    static func activeKind(_ list: [[String: Any]], uuid: String, main: Bool) -> Int? {
        let item =
            list.first { row in
                guard let id = row["Display Identifier"] as? String else { return false }
                return id.caseInsensitiveCompare(uuid) == .orderedSame || (id == "Main" && main)
            } ?? (list.count == 1 && main ? list.first : nil)
        return (item?["Current Space"] as? [String: Any])?["type"] as? Int
    }

}

#if !ORBIT_PUBLIC_WINDOWS
    // macOS includes ordinary all-Spaces panels in the desktop slide. A temporary
    // application overlay has display coordinates independent of the user's Spaces.
    // These entry points are private. Resolve them together and retain the regular
    // AppKit behavior if the OS doesn't provide a complete, working implementation.
    private final class WindowAnchor: PanelAnchor {
        typealias Connection = UInt32
        typealias OverlayID = UInt64
        struct API {
            let spaces: @convention(c) (Connection) -> Unmanaged<CFArray>?
            let connection: @convention(c) () -> Connection
            let create: @convention(c) (Connection, Int32, CFDictionary?) -> OverlayID
            let kind: @convention(c) (Connection, OverlayID) -> Int32
            let setLevel: @convention(c) (Connection, OverlayID, Int32) -> Void
            let show, hide: @convention(c) (Connection, CFArray) -> Void
            let move: @convention(c) (Connection, OverlayID, CFArray, UInt32) -> Void
            let membership: @convention(c) (Connection, UInt32, CFArray) -> Unmanaged<CFArray>?
            let destroy: @convention(c) (Connection, OverlayID) -> Void

            init?() {
                guard
                    let handle = dlopen(
                        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL)
                else { return nil }
                func lookup(_ name: String) -> UnsafeMutableRawPointer? { dlsym(handle, "SLS" + name) }
                guard let current = lookup("MainConnectionID"), let managed = lookup("CopyManagedDisplaySpaces"),
                    let newOverlay = lookup("SpaceCreate"),
                    let getKind = lookup("SpaceGetType"), let level = lookup("SpaceSetAbsoluteLevel"),
                    let reveal = lookup("ShowSpaces"), let conceal = lookup("HideSpaces"),
                    let attach = lookup("SpaceAddWindowsAndRemoveFromSpaces"),
                    let members = lookup("CopySpacesForWindows"), let dispose = lookup("SpaceDestroy")
                else {
                    dlclose(handle)
                    return nil
                }
                // All symbols come from the same system image. Keep the successful handle
                // open for the process lifetime so cached function pointers remain valid.
                spaces = unsafeBitCast(managed, to: Swift.type(of: spaces))
                connection = unsafeBitCast(current, to: Swift.type(of: connection))
                create = unsafeBitCast(newOverlay, to: Swift.type(of: create))
                kind = unsafeBitCast(getKind, to: Swift.type(of: kind))
                setLevel = unsafeBitCast(level, to: Swift.type(of: setLevel))
                show = unsafeBitCast(reveal, to: Swift.type(of: show))
                hide = unsafeBitCast(conceal, to: Swift.type(of: hide))
                move = unsafeBitCast(attach, to: Swift.type(of: move))
                membership = unsafeBitCast(members, to: Swift.type(of: membership))
                destroy = unsafeBitCast(dispose, to: Swift.type(of: destroy))
            }
        }
        static let bindings = API()
        private let api: API
        private let connection: Connection
        private let overlay: OverlayID
        private var open = true
        // Move only out of desktop spaces. Include overlays in the readback.
        private static let desktopMask: UInt32 = 7
        private static let includingOverlays: UInt32 = 15

        init?() {
            guard let functions = Self.bindings else { return nil }
            api = functions
            connection = functions.connection()
            guard connection != 0 else { return nil }
            // The application flag (1) creates a non-desktop space (type 3).
            // Only this connection's new overlay is ever shown or destroyed.
            // Absolute level 0 keeps it in the ordinary desktop session.
            overlay = functions.create(connection, 1, nil)
            guard overlay != 0 else {
                open = false
                return nil
            }
            guard functions.kind(connection, overlay) == 3 else {
                open = false
                functions.destroy(connection, overlay)
                return nil
            }
            functions.setLevel(connection, overlay, 0)
            functions.show(connection, [NSNumber(value: overlay)] as CFArray)
        }

        func contains(_ panel: NSPanel) -> Bool {
            guard open, panel.windowNumber > 0 else { return false }
            let windows = [NSNumber(value: panel.windowNumber)] as CFArray
            guard
                let list = api.membership(connection, Self.includingOverlays, windows)?.takeRetainedValue()
                    as? [NSNumber]
            else { return false }
            return list.count == 1 && list.first?.uint64Value == overlay
        }

        @discardableResult func pin(_ panel: NSPanel) -> Bool {
            guard open, panel.windowNumber > 0 else { return false }
            if contains(panel) { return true }
            api.move(connection, overlay, [NSNumber(value: panel.windowNumber)] as CFArray, Self.desktopMask)
            return contains(panel)
        }

        func close() {
            guard open else { return }
            open = false
            api.hide(connection, [NSNumber(value: overlay)] as CFArray)
            api.destroy(connection, overlay)
        }
        deinit { close() }
    }
#endif
