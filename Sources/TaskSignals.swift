import CoreServices
import Foundation

/// The main thread owns the observer's lifetime and delivers status to the UI.
/// A stopped run cannot publish a late signal to a new run.
final class TaskSignals {
    enum Event: Equatable { case working, done, stopped }
    private let root: URL
    private let queue = DispatchQueue(label: "local.orbit.task-status", qos: .utility)
    private var observer: SessionObserver?
    var status: ((Event) -> Void)?

    init(
        root: URL = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
            .appendingPathComponent(".codex/sessions")
    ) {
        self.root = root
    }

    func start() {
        guard observer == nil else { return }
        let run = SessionObserver(root: root, queue: queue)
        observer = run
        run.publish = { [weak self, weak run] event in
            DispatchQueue.main.async { [weak self, weak run] in
                guard let self, let run, self.observer === run else { return }
                self.status?(event)
            }
        }
        queue.async { run.start() }
    }

    func stop() {
        guard let run = observer else { return }
        observer = nil
        queue.async { run.stop() }
    }

    deinit { stop() }

    private static let prefix = Data("{\"timestamp\":\"".utf8)
    private static let mark = Data(",\"type\":\"event_msg\",\"payload\":{\"type\":\"".utf8)
    private static let kinds: [(Data, Event)] = [
        ("task_started", Event.working), ("token_count", .working),
        ("task_complete", .done), ("turn_aborted", .stopped),
    ].map { (Data(($0.0 + "\"").utf8), $0.1) }

    /// Compare only fixed headers in complete rows. Scan backward, since only the newest event matters.
    /// Do not decode or retain text, prompts, tool payloads or titles.
    static func lifecycle(_ bytes: Data) -> Event? {
        guard let end = bytes.lastIndex(of: 10) else { return nil }
        var upper = end
        // Look for a lifecycle marker before inspecting a row. Bound the look-back even
        // when an input contains a very long line without any separators.
        let headerLimit = 148
        while upper > bytes.startIndex,
            let match = bytes.range(of: mark, options: .backwards, in: bytes.startIndex..<upper)
        {
            upper = match.lowerBound
            let lower = max(bytes.startIndex, match.lowerBound - headerLimit)
            let newline = bytes[lower..<match.lowerBound].lastIndex(of: 10)
            guard newline != nil || lower == bytes.startIndex else { continue }
            let start = newline.map { $0 + 1 } ?? bytes.startIndex
            let limit = min(end, start + headerLimit)
            guard match.upperBound < limit, bytes[start..<match.lowerBound].starts(with: prefix) else { continue }
            if let kind = kinds.first(where: { bytes[match.upperBound..<limit].starts(with: $0.0) }) {
                return kind.1
            }
        }
        return nil
    }
}

/// FSEvents discovers new session files. Individual write notifications also catch
/// appends while the writer keeps its file open. Every mutable field is queue-confined.
private final class SessionObserver {
    private let root: URL
    private let queue: DispatchQueue
    private var files: SessionFiles?
    private let since = FSEventsGetCurrentEventId()
    private var stream: FSEventStreamRef?
    private var watchdog: DispatchSourceTimer?
    private var running = [String: Date]()
    private var watches = [String: DispatchSourceFileSystemObject]()
    private var order = [String]()
    var publish: ((TaskSignals.Event) -> Void)?

    init(root: URL, queue: DispatchQueue) {
        self.root = root
        self.queue = queue
    }

    func start() {
        guard let files = SessionFiles(root: root) else { return }
        // The stream retains its context until the last callback completes. stop() breaks ownership.
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<SessionObserver>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                if let pointer { Unmanaged<SessionObserver>.fromOpaque(pointer).release() }
            }, copyDescription: nil)
        let options = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard
            let source = FSEventStreamCreate(
                nil,
                { _, context, count, paths, flags, _ in
                    guard let context else { return }
                    let monitor = Unmanaged<SessionObserver>.fromOpaque(context).takeUnretainedValue()
                    let list = Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
                    for index in 0..<min(count, list.count)
                    where flags[index] & UInt32(kFSEventStreamEventFlagItemIsFile) != 0 {
                        if let path = list[index] as? String { monitor.changed(path) }
                    }
                }, &context, [root.path] as CFArray, since, 0.22, options)
        else { return }
        self.files = files
        stream = source
        FSEventStreamSetDispatchQueue(source, queue)
        guard FSEventStreamStart(source) else {
            stop()
            return
        }
        watchRecent()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            guard let self, !self.running.isEmpty else { return }
            let cutoff = Date().addingTimeInterval(-900)
            self.running = self.running.filter { $0.value > cutoff }
            if self.running.isEmpty { self.publish?(.stopped) }
        }
        watchdog = timer
        timer.resume()
    }

    func stop() {
        watchdog?.cancel()
        for watch in watches.values { watch.cancel() }
        watches.removeAll()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        files = nil
    }

    private func watchRecent() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard
            let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return }
        // Bound the startup index even when the archive contains years of sessions.
        var recent = [(path: String, date: Date)]()
        for case let url as URL in entries
        where url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("rollout-") {
            guard let attrs = try? url.resourceValues(forKeys: keys), attrs.isRegularFile == true,
                attrs.isSymbolicLink == false, let date = attrs.contentModificationDate
            else { continue }
            if recent.count == 32 {
                guard let oldest = recent.first, date > oldest.date else { continue }
                recent.removeFirst()
            }
            let index = recent.firstIndex { $0.date > date } ?? recent.endIndex
            recent.insert((url.path, date), at: index)
        }
        for file in recent { watch(file.path) }
    }

    private func watch(_ path: String) {
        guard watches[path] == nil, let fd = files?.watchDescriptor(path) else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete, .revoke], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let current = self.watches[path], current.handle == UInt(fd) else { return }
            if !current.data.intersection([.delete, .revoke, .rename]).isEmpty {
                current.cancel()
                self.watches[path] = nil
                self.order.removeAll { $0 == path }
            }
            // Reopen an atomic replacement, or retire just this session if it vanished.
            self.changed(path)
        }
        source.setCancelHandler { close(fd) }
        if order.count >= 48 { watches.removeValue(forKey: order.removeFirst())?.cancel() }
        watches[path] = source
        order.append(path)
        source.resume()
    }

    private func changed(_ path: String) {
        watch(path)
        let event: TaskSignals.Event
        if let next = files?.event(at: path) {
            event = next
        } else if watches[path] == nil, running[path] != nil {
            event = .stopped
        } else {
            return
        }
        if event == .working {
            let first = running.isEmpty
            guard running.count < 256 || running[path] != nil else { return }
            running[path] = Date()
            if first { publish?(.working) }
        } else if running.removeValue(forKey: path) != nil, running.isEmpty {
            publish?(event)
        }
    }
}
