import CoreAudio
import Foundation

// Numerical transfer-function and UI tests only. No device is opened and
// these vectors are never saved, sent to an audio output or played.
@main struct MeterChecks {
    static func evaluate(_ values: inout [Float], channels: Int, input: MusicInput) {
        values.withUnsafeMutableBytes { bytes in
            let buffer = AudioBuffer(
                mNumberChannels: UInt32(channels), mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
            input.consume(&list)
        }
    }

    static func main() {
        let centers = [64.0, 170, 435, 1120, 2900, 7700]
        for rate in [44100.0, 48000, 96000, 192000] {
            for (expected, center) in centers.enumerated() {
                let count = Int(rate * 0.085)
                let input = MusicInput(rate: rate)
                var data = [Float](repeating: 0, count: 2 * count)
                for i in 0..<count {
                    let x = Float(cos(2 * .pi * center * Double(i) / rate))
                    data[2 * i] = x
                    data[2 * i + 1] = -x
                }
                evaluate(&data, channels: 2, input: input)
                let totals = input.read()
                precondition(totals.samples == count * 2 && input.read().samples == 0)
                let power = totals.energy / Float(totals.samples)
                precondition(power[expected] > 0.38 && power[expected] < 0.55)
                for i in 0..<6 where i != expected { precondition(power[i] < power[expected] * 0.14) }
                var envelope = MusicEnvelope()
                let result = envelope.measure(totals, elapsed: 0.025)
                precondition(result.values[expected] > 0.7)
                for i in 0..<6 where i != expected { precondition(result.values[i] < result.values[expected]) }
            }
            print("All six frequency responses and opposite-phase stereo passed at", Int(rate), "Hz")
        }
        var defective: [Float] = [0, .nan, .infinity, -.infinity, 0]
        let input = MusicInput(rate: 48000)
        evaluate(&defective, channels: 1, input: input)
        precondition(input.read().energy == .zero)
        var short = [Float](repeating: 1, count: 3)
        evaluate(&short, channels: 2, input: input)
        evaluate(&short, channels: 0, input: input)
        evaluate(&short, channels: 3, input: input)
        precondition(input.read().samples == 0)
        var envelope = MusicEnvelope()
        let loud = MusicInput.Totals(energy: .init(repeating: 10), samples: 1000)
        let quiet = MusicInput.Totals(energy: .init(repeating: 0.01), samples: 1000)
        let silent = MusicInput.Totals(energy: .zero, samples: 1000)
        let rest = envelope.measure(silent, elapsed: 0.025)
        let low = envelope.measure(quiet, elapsed: 0.025)
        let high = envelope.measure(loud, elapsed: 0.025)
        let tail = envelope.measure(silent, elapsed: 0.025)
        precondition(rest == MusicBands())
        for i in 0..<6 {
            precondition(low.height(i) > rest.height(i) && high.height(i) > low.height(i) + 5)
            precondition(tail.height(i) < high.height(i) && tail.height(i) > low.height(i))
        }
        for _ in 0..<30 { _ = envelope.measure(.init(), elapsed: 0.025) }
        precondition(envelope.measure(.init(), elapsed: 0.025) == rest)
        print("Quiet, attack, decay, silence, dropouts and nonfinite samples passed")
        checkLifecycle()
    }

    private final class Stub: MusicSource {
        let first = MusicInput(rate: 48000)
        let second = MusicInput(rate: 44100)
        var suspends = 0, resumes = 0, starts = 0
        var prepared: MusicInput?
        func suspendInput() {
            suspends += 1
            _ = prepared?.read()
        }
        func resumeInput() -> MusicInput? {
            resumes += 1
            return prepared
        }
        func start(_ route: MusicRoute) -> MusicInput? {
            starts += 1
            if route.output == 0 { return nil }
            prepared = route.output == 1 ? first : second
            return prepared
        }
        func stop() {}
    }

    static func checkLifecycle() {
        let source = Stub()
        let route = MusicRoute(pid: getpid(), processes: [11], output: 1, revision: 0)
        precondition(!route.isTrusted && !MusicIdentity.verified(getpid()))
        let meter = MusicMeter(source: source)
        var changes = 0
        meter.changed = { _ in changes += 1 }
        func wait(_ seconds: Double = 0.15) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
        var impulse = [Float](repeating: 0, count: 512)
        impulse[0] = 1
        evaluate(&impulse, channels: 1, input: source.first)
        meter.follow(route)
        wait()
        precondition(meter.state == .live && meter.bands != MusicBands() && changes > 1)
        var held = meter.bands
        meter.setCadence(.hidden)
        wait(0.04)
        precondition(meter.sampleInterval == 1.0 / 32 && meter.bands == held)
        meter.setCadence(.compact)
        precondition(meter.sampleInterval == 1.0 / 60 && meter.bands == held && source.starts == 1)
        meter.setCadence(.expanded)
        var readings = 0
        meter.sampled = { _, _ in readings += 1 }
        evaluate(&impulse, channels: 1, input: source.first)
        wait(0.05)
        precondition(meter.sampleInterval == nil && readings == 0)
        meter.displayFrame()
        meter.displayFrame()
        precondition(readings == 1 && source.starts == 1 && meter.state == .live)
        held = meter.bands
        meter.pause()
        meter.displayFrame()
        precondition(readings == 1 && meter.state == .idle)
        meter.follow(route)
        wait(0.04)
        meter.setCadence(.compact)
        precondition(meter.bands == held && source.starts == 1)
        meter.sampled = nil
        print("Hidden, compact and display-linked sampling, pause and input continuity passed")
        for _ in 0..<3 {
            meter.pause()
            wait(0.035)
            precondition(meter.suspended && meter.bands == held && meter.state == .idle)
            meter.follow(route)
            wait(0.045)
            precondition(meter.bands == held && !meter.suspended)
        }
        evaluate(&impulse, channels: 1, input: source.first)
        wait(0.05)
        precondition(meter.state == .live && source.resumes == 4 && source.suspends == 4 && source.starts == 1)
        wait(0.7)
        precondition(source.starts >= 2)
        let timeout = Date().addingTimeInterval(7)
        while meter.sampleInterval != 0.25 && Date() < timeout { wait(0.05) }
        precondition(source.starts == 4 && meter.state == .quiet && meter.sampleInterval == 0.25)
        meter.setCadence(.hidden)
        precondition(meter.sampleInterval == 0.25)
        evaluate(&impulse, channels: 1, input: source.first)
        wait(0.35)
        precondition(meter.state == .live && meter.sampleInterval == 1.0 / 32 && source.starts == 4)
        meter.setCadence(.compact)
        precondition(meter.sampleInterval == 1.0 / 60)
        print("Stalled input backs off after three retries and resumes at the selected rate")
        print(
            "One display-linked and three compact pauses, held levels, input reuse and recovery after missing callbacks passed"
        )
        meter.follow(.init(pid: getpid(), processes: [11], output: 2, revision: 1))
        evaluate(&impulse, channels: 1, input: source.first)
        wait()
        precondition(meter.state == .starting && meter.bands == MusicBands())
        evaluate(&impulse, channels: 1, input: source.second)
        wait()
        precondition(meter.state == .live && meter.bands != MusicBands())
        meter.follow(.init(pid: getpid(), processes: [11], output: 0, revision: 2))
        wait()
        precondition(meter.state == .unavailable && meter.bands == MusicBands())
        meter.follow(route)
        meter.follow(nil)
        wait()
        precondition(meter.state == .idle && meter.bands == MusicBands())
        print("Output switches, stale samples, failed input and immediate pause passed")
    }
}
