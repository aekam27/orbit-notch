import Darwin
import Foundation

@main
enum SessionChecks {
    static func main() throws {
        let manager = FileManager.default
        let base = TemporaryDirectory.unique()
        let root = base.appendingPathComponent("sessions")
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: base) }
        guard let files = SessionFiles(root: root) else { fatalError("Cannot open temporary directory") }

        func record(_ kind: String) -> Data {
            Data(
                "{\"timestamp\":\"2026-01-01T12:00:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(kind)\"}}\n"
                    .utf8)
        }
        let start = record("task_started")
        let done = record("task_complete")
        let abort = record("turn_aborted")
        let file = root.appendingPathComponent("rollout-test.jsonl")
        try (start + done.dropLast()).write(to: file)
        guard let fd = files.watchDescriptor(file.path) else { fatalError("Cannot watch synthetic file") }
        close(fd)
        precondition(files.event(at: file.path) == .working)
        precondition(files.event(at: file.path) == nil)
        let writer = try FileHandle(forWritingTo: file)
        try writer.seekToEnd()
        try writer.write(contentsOf: Data([10]))
        try writer.close()
        precondition(files.event(at: file.path) == .done)
        try abort.write(to: file)
        precondition(files.event(at: file.path) == .stopped)
        try (done + start).write(to: file, options: .atomic)
        precondition(files.event(at: file.path) == .working)
        precondition(TaskSignals.lifecycle(start + abort + done.dropLast()) == .stopped)
        precondition(TaskSignals.lifecycle(record("task_started_extra")) == nil)
        precondition(TaskSignals.lifecycle(start + record("unknown")) == .working)
        precondition(TaskSignals.lifecycle(Data(repeating: 32, count: 300) + start) == nil)
        let fragment = (Data(repeating: 32, count: 421) + done).dropFirst(421)
        precondition(TaskSignals.lifecycle(fragment) == .done)
        precondition(TaskSignals.lifecycle(Data("text ".utf8) + start) == nil)
        try (start + Data(repeating: 32, count: 600_000) + Data([10]) + done).write(to: file, options: .atomic)
        precondition(files.event(at: file.path) == .done)
        print("Session cursor, multiline, partial, replacement, truncation and bounded tail checks passed")

        func reject(_ path: String) {
            precondition(files.watchDescriptor(path) == nil)
            precondition(files.event(at: path) == nil)
        }
        let outside = base.appendingPathComponent("rollout-other.jsonl")
        try start.write(to: outside)
        reject(outside.path)
        reject(root.path + "/../" + outside.lastPathComponent)
        reject(file.path + "\0rollout-null.jsonl")
        let link = root.appendingPathComponent("rollout-symbolic.jsonl")
        try manager.createSymbolicLink(at: link, withDestinationURL: outside)
        reject(link.path)
        let directory = root.appendingPathComponent("nested")
        try manager.createSymbolicLink(at: directory, withDestinationURL: base)
        reject(directory.appendingPathComponent(outside.lastPathComponent).path)
        precondition(SessionFiles(root: directory) == nil)
        let hard = root.appendingPathComponent("rollout-hard.jsonl")
        try manager.linkItem(at: outside, to: hard)
        reject(hard.path)
        let pipe = root.appendingPathComponent("rollout-pipe.jsonl")
        precondition(mkfifo(pipe.path, 0o600) == 0)
        reject(pipe.path)
        let folder = root.appendingPathComponent("rollout-folder.jsonl")
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        reject(folder.path)
        print("Session ownership boundary, links, traversal, directories and FIFO rejection passed")
    }
}
