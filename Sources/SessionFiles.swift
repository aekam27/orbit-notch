import Darwin
import Foundation

/// One session directory per monitoring run. All operations run on the observer's serial queue.
/// Paths from FSEvents are hints. The open directory, not a string prefix, anchors every read.
final class SessionFiles {
    private let directory: Int32
    private let prefix: String
    private static let tailLimit = 512 * 1024
    private static let cursorLimit = 256

    private struct Cursor {
        let device: dev_t
        let inode: ino_t
        let offset: off_t
        let sequence: UInt64
    }
    private var sequence: UInt64 = 0
    private var cursors: [String: Cursor] = [:]

    init?(root: URL) {
        let fd = open(root.path, O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_uid == geteuid() else {
            close(fd)
            return nil
        }
        directory = fd
        prefix = root.path + "/"
    }
    deinit { close(directory) }

    /// Match raw path bytes before using openat. A relative path must never contain a parent step.
    private func relativePath(_ path: String) -> String? {
        guard path.utf8.starts(with: prefix.utf8), !path.utf8.contains(0) else { return nil }
        let relative = String(decoding: path.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard let file = parts.last, file.hasPrefix("rollout-"), file.hasSuffix(".jsonl"),
            parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { return nil }
        return relative
    }

    private func checkedFile(_ path: String, mode: Int32) -> (Int32, stat)? {
        guard let relative = relativePath(path) else { return nil }
        let flags = mode | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK | O_NOCTTY
        let fd = openat(directory, relative, flags)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
            info.st_nlink == 1, info.st_uid == geteuid(), info.st_size >= 0
        else {
            close(fd)
            return nil
        }
        return (fd, info)
    }

    /// Ownership transfers to the dispatch source. Its cancellation handler closes the descriptor.
    func watchDescriptor(_ path: String) -> Int32? {
        checkedFile(path, mode: O_EVTONLY)?.0
    }

    /// Read a bounded suffix and commit only complete lines. A rename or truncation resets the cursor.
    func event(at path: String) -> TaskSignals.Event? {
        guard let (fd, info) = checkedFile(path, mode: O_RDONLY) else { return nil }
        defer { close(fd) }
        let end = info.st_size
        let cursor = cursors[path]
        let saved =
            cursor.flatMap {
                $0.device == info.st_dev && $0.inode == info.st_ino && $0.offset <= end ? $0.offset : nil
            } ?? 0
        guard saved < end else { return nil }
        let start = max(saved, end - off_t(Self.tailLimit))
        var bytes = Data(count: Int(end - start))
        let count = bytes.withUnsafeMutableBytes { buffer in
            pread(fd, buffer.baseAddress, buffer.count, start)
        }
        guard count > 0 else { return nil }
        let available = bytes.prefix(count)
        guard let last = available.lastIndex(of: 10) else { return nil }
        if cursor == nil, cursors.count >= Self.cursorLimit,
            let oldest = cursors.min(by: { $0.value.sequence < $1.value.sequence })
        {
            cursors.removeValue(forKey: oldest.key)
        }
        sequence += 1
        cursors[path] = Cursor(
            device: info.st_dev, inode: info.st_ino,
            offset: start + off_t(last + 1), sequence: sequence)
        // The first row may be a fragment of a very long line. Never parse it as a header.
        let first = start == saved ? 0 : (available.firstIndex(of: 10) ?? last) + 1
        guard first <= last else { return nil }
        return TaskSignals.lifecycle(available[first...last])
    }
}
