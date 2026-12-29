import CoreAudio
import Foundation

struct MusicRoute: Equatable {
    let pid: pid_t
    let processes: [AudioObjectID]
    let output: AudioObjectID
    let revision: Int

    /// Recheck after the main-to-worker handoff and before reusing a parked device.
    var isTrusted: Bool {
        guard !processes.isEmpty, MusicIdentity.verified(pid) else { return false }
        var key = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return processes.allSatisfy { object in
            var owner: pid_t = 0
            var size = UInt32(MemoryLayout<pid_t>.size)
            return object != 0 && AudioObjectGetPropertyData(object, &key, 0, nil, &size, &owner) == noErr
                && size == MemoryLayout<pid_t>.size && owner == pid
        }
    }
}

// Access is serialized on the meter's setup queue. The private aggregate has
// only a Music process tap as input. It never becomes a system output device.
final class MusicTap {
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var callback: AudioDeviceIOProcID?
    private var started = false
    private var input: MusicInput?
    private var preparedRoute: MusicRoute?

    func prepare(_ route: MusicRoute) -> AudioStreamBasicDescription? {
        stop()
        guard route.isTrusted else { return nil }
        let description = CATapDescription(stereoMixdownOfProcesses: route.processes)
        description.name = "Orbit • Apple Music"
        description.isPrivate = true
        description.isExclusive = false
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != 0 else { return nil }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Orbit Music Meter",
            kAudioAggregateDeviceUIDKey: "local.aekam.OrbitNotch." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ] as [String: Any]
            ],
        ]
        guard AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate) == noErr,
            aggregate != 0
        else {
            stop()
            return nil
        }
        var key = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var bytes = UInt32(MemoryLayout.size(ofValue: format))
        guard AudioObjectGetPropertyData(aggregate, &key, 0, nil, &bytes, &format) == noErr,
            bytes == MemoryLayout<AudioStreamBasicDescription>.size,
            format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
            (1...2).contains(format.mChannelsPerFrame),
            format.mBytesPerFrame
                == (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
                    ? 4 : format.mChannelsPerFrame * 4),
            format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
            format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            (8000...384000).contains(format.mSampleRate)
        else {
            stop()
            return nil
        }
        return format
    }

    func start(_ route: MusicRoute) -> MusicInput? {
        guard let format = prepare(route) else { return nil }
        let input = MusicInput(rate: format.mSampleRate)
        let result = AudioDeviceCreateIOProcIDWithBlock(&callback, aggregate, nil) { _, buffers, _, _, _ in
            input.consume(buffers)
        }
        guard result == noErr, let callback, AudioDeviceStart(aggregate, callback) == noErr else {
            stop()
            return nil
        }
        started = true
        preparedRoute = route
        self.input = input
        return input
    }

    // Stop delivery immediately on pause, but keep the private device prepared
    // briefly so a quick toggle doesn't need a complete Core Audio rebuild.
    func suspendInput() {
        guard let callback, started else { return }
        guard AudioDeviceStop(aggregate, callback) == noErr else {
            stop()
            return
        }
        started = false
        _ = input?.read()
    }
    func resumeInput() -> MusicInput? {
        guard let callback, !started, let input, preparedRoute?.isTrusted == true,
            AudioDeviceStart(aggregate, callback) == noErr
        else { return nil }
        started = true
        return input
    }
    func stop() {
        preparedRoute = nil
        input = nil
        if let callback {
            if started { AudioDeviceStop(aggregate, callback) }
            AudioDeviceDestroyIOProcID(aggregate, callback)
        }
        callback = nil
        started = false
        if aggregate != 0 {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = 0
        }
        if tap != 0 {
            AudioHardwareDestroyProcessTap(tap)
            tap = 0
        }
    }

    deinit { stop() }
}

// Control and presentation live on the main thread. Only the serial worker
// touches the device, including when the system is asking for permission.
protocol MusicSource: AnyObject {
    func start(_ route: MusicRoute) -> MusicInput?
    func stop()
    func suspendInput()
    func resumeInput() -> MusicInput?
}
extension MusicSource {
    func suspendInput() { stop() }
    func resumeInput() -> MusicInput? { nil }
}
extension MusicTap: MusicSource {}

final class MusicMeter {
    enum State: Equatable { case idle, starting, live, quiet, unavailable }
    private(set) var state: State = .idle
    private(set) var bands = MusicBands()
    var changed: ((MusicBands) -> Void)?
    var sampled: ((MusicBands, TimeInterval) -> Void)?
    private let worker = DispatchQueue(label: "local.orbit.music-meter", qos: .userInitiated)
    private let source: MusicSource
    private var route: MusicRoute?
    private var generation = 0
    private var timer: Timer?
    private weak var currentInput: MusicInput?
    static let historyRate = 32.0
    enum Cadence { case hidden, compact, expanded }
    private var cadence = Cadence.compact
    private var stalled = false
    var sampleInterval: TimeInterval? {
        if stalled && cadence != .expanded { return 0.25 }
        switch cadence {
        case .hidden: return 1 / Self.historyRate
        case .compact: return 1 / 60
        case .expanded: return nil
        }
    }

    /// The expanded player already has a display link. Read the latest totals
    /// immediately before its draw, instead of running a second 60 Hz timer.
    /// Switching clocks keeps the input, envelope and timeline intact.
    func setCadence(_ value: Cadence) {
        guard cadence != value else { return }
        cadence = value
        scheduleSamples()
    }

    func displayFrame() {
        if cadence == .expanded { sample() }
    }

    private var envelope = MusicEnvelope()
    private var lastTick = 0.0
    private var lastSignal = 0.0
    private var lastBuffer = 0.0
    private var reconnects = 0
    private var stableSince: Double?
    private var retry: DispatchWorkItem?
    private var parked = false
    private var dispose: DispatchWorkItem?
    private var warmingUntil = 0.0
    private(set) var suspended = false
    private(set) var hasReading = false

    init(source: MusicSource = MusicTap()) { self.source = source }

    func pause() {
        guard route != nil, !suspended else { return }
        stalled = false
        suspended = true
        generation += 1
        let token = generation
        timer?.invalidate()
        timer = nil
        currentInput = nil
        retry?.cancel()
        retry = nil
        state = .idle
        parked = true
        worker.async { [source] in source.suspendInput() }
        let release = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token, self.suspended else { return }
            self.parked = false
            self.worker.async { [source = self.source] in source.stop() }
        }
        dispose = release
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: release)
    }

    func follow(_ target: MusicRoute?, force: Bool = false) {
        if route == target && !force && !suspended { return }
        reconnects = 0
        connect(target)
    }

    private func connect(_ target: MusicRoute?) {
        stalled = false
        retry?.cancel()
        retry = nil
        dispose?.cancel()
        dispose = nil
        let resuming = suspended && target != nil && target == route
        let reuse = resuming && parked
        suspended = false
        parked = false
        route = target
        generation += 1
        let token = generation
        timer?.invalidate()
        timer = nil
        currentInput = nil
        state = target == nil ? .idle : .starting
        hasReading = resuming && bands != MusicBands()
        if !resuming {
            envelope = MusicEnvelope()
            bands = MusicBands()
            changed?(bands)
        }
        worker.async { [weak self, source] in
            guard let target else {
                source.stop()
                return
            }
            var input = reuse ? source.resumeInput() : nil
            if input == nil {
                source.stop()
                input = source.start(target)
            }
            let ready = input
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                guard let input = ready else {
                    self.state = .unavailable
                    if self.reconnects > 0 { self.recover() }
                    return
                }
                self.listen(input)
            }
        }
    }

    // A stopped audio callback is distinct from a valid buffer of silence.
    // Only the former is a reason to reconnect, with bounded retry delays.
    private func recover() {
        guard let route, retry == nil, reconnects < 3 else { return }
        let generation = self.generation
        let request = DispatchWorkItem { [weak self] in
            guard let self, self.generation == generation else { return }
            self.reconnects += 1
            self.connect(route)
        }
        retry = request
        DispatchQueue.main.asyncAfter(deadline: .now() + [0.015, 0.72, 2.1][reconnects], execute: request)
    }

    private func listen(_ input: MusicInput) {
        lastTick = ProcessInfo.processInfo.systemUptime
        lastSignal = lastTick
        lastBuffer = lastTick
        warmingUntil = lastTick + 0.20
        stableSince = nil
        currentInput = input
        scheduleSamples()
    }

    private func scheduleSamples() {
        timer?.invalidate()
        timer = nil
        guard currentInput != nil, let interval = sampleInterval else { return }
        let clock = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
        clock.tolerance = 0.001
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
    }

    private func sample() {
        guard let input = currentInput else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let totals = input.read()
        if totals.samples > 0 {
            if stalled {
                stalled = false
                scheduleSamples()
            }
            lastBuffer = now
            retry?.cancel()
            retry = nil
            if stableSince == nil { stableSince = now }
            if now - (stableSince ?? now) > 1.0 { reconnects = 0 }
        } else {
            // Missing input isn't a measurement. Never let it write zero
            // columns into the history or erase the last usable shape.
            if now - lastBuffer > 0.48 {
                stableSince = nil
                if reconnects < 3 {
                    recover()
                } else if !stalled {
                    // The stream is open but has delivered no frames even after
                    // reconnecting. Probe occasionally until a real buffer arrives.
                    stalled = true
                    state = .quiet
                    scheduleSamples()
                }
            }
            if now - lastSignal > 3 { state = .quiet }
            return
        }
        let signal = totals.samples > 0 && totals.energy.max() > Float(totals.samples) * 1e-10
        if signal { warmingUntil = 0 }
        // Do not insert artificial zeroes from a newly started stream.
        if !signal && now < warmingUntil {
            lastTick = now
            return
        }
        let next = envelope.measure(totals, elapsed: now - lastTick)
        hasReading = true
        sampled?(next, now)
        lastTick = now
        if signal {
            lastSignal = now
            state = .live
        } else if now - lastSignal > 3 {
            state = .quiet
        }
        if next != bands {
            bands = next
            changed?(next)
        }
    }

    deinit {
        retry?.cancel()
        dispose?.cancel()
        timer?.invalidate()
        worker.async { [source] in source.stop() }
    }
}
