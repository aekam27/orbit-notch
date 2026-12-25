import Foundation

/// macOS normally returns a temporary directory under the /var symlink.
/// Resolve only this system-provided parent before creating any test fixtures.
enum TemporaryDirectory {
    static func unique() -> URL {
        let path = FileManager.default.temporaryDirectory.path
        guard let resolved = realpath(path, nil) else { fatalError("Missing temporary directory") }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent(UUID().uuidString)
    }
}
