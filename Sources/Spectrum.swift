import CoreAudio
import Foundation
import os

// Six independent frequency bands. The extra two lanes are padding for the SIMD operations.
struct MusicBands: Equatable {
    var values: SIMD8<Float> = .zero

    func height(_ index: Int) -> CGFloat {
        let d = abs(CGFloat(index) - 2.5)
        return 2.8 + (20.9 - 3.35 * d) * CGFloat(values[index])
    }
}

// The audio callback owns all filter state. Each lane is a pair of constant-Q
// bandpass filters in series. Analyze left and right independently, so stereo
// signals of opposite polarity don't disappear in a mono sum.
private struct FilterBank {
    private let gain, a1, a2: SIMD8<Float>
    private struct Stage {
        var one = SIMD8<Float>.zero, two = SIMD8<Float>.zero
        @inline(__always)
        mutating func push(
            _ x: SIMD8<Float>, _ gain: SIMD8<Float>,
            _ a1: SIMD8<Float>, _ a2: SIMD8<Float>
        ) -> SIMD8<Float> {
            let b = x * gain
            let y = b + one
            one = two - a1 * y
            two = -b - a2 * y
            return y
        }
    }
    private var first = Stage(), second = Stage()

    init(rate: Double) {
        var g = SIMD8<Float>.zero
        var c1 = g
        var c2 = g
        let centers: [Double] = [64, 170, 435, 1120, 2900, 7700]
        for (i, center) in centers.enumerated() {
            let omega = 2 * Double.pi * min(rate * 0.41, center) / rate
            let alpha = sin(omega) / (2 * 0.84)
            g[i] = Float(alpha / (1 + alpha))
            c1[i] = Float(-2 * cos(omega) / (1 + alpha))
            c2[i] = Float((1 - alpha) / (1 + alpha))
        }
        gain = g
        a1 = c1
        a2 = c2
    }

    @inline(__always)
    mutating func power(_ samples: UnsafePointer<Float>, frames: Int, step: Int) -> SIMD8<Float> {
        var sum = SIMD8<Float>.zero
        for i in 0..<frames {
            let f = samples[i * step]
            let clean = f.isFinite ? min(8, max(-8, f)) : 0
            let band = first.push(.init(repeating: clean), gain, a1, a2)
            let y = second.push(band, gain, a1, a2)
            sum += y * y
        }
        return sum
    }
}

// Only energy totals cross threads. No audio is queued, retained or written.
// The real-time thread skips a publication if the UI is reading the counters.
final class MusicInput: @unchecked Sendable {
    struct Totals {
        var energy = SIMD8<Float>.zero
        var samples = 0
    }
    private let totals = OSAllocatedUnfairLock(initialState: Totals())
    private var left, right: FilterBank

    init(rate: Double) {
        left = FilterBank(rate: rate)
        right = left
    }

    func consume(_ list: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let first = buffers.first, let bytes = first.mData else { return }
        let stride = Int(first.mNumberChannels)
        guard (1...2).contains(stride) else { return }
        let frameBytes = MemoryLayout<Float>.stride * stride
        let frames = Int(first.mDataByteSize) / frameBytes
        guard (1...65536).contains(frames), Int(first.mDataByteSize).isMultiple(of: frameBytes),
            Int(bitPattern: bytes).isMultiple(of: MemoryLayout<Float>.alignment)
        else { return }
        let a = bytes.assumingMemoryBound(to: Float.self)
        var sum = left.power(a, frames: frames, step: stride)
        var count = frames
        if stride == 2 {
            sum += right.power(a + 1, frames: frames, step: 2)
            count += frames
        } else if buffers.count > 1, buffers[1].mNumberChannels == 1,
            buffers[1].mDataByteSize == first.mDataByteSize, let b = buffers[1].mData,
            Int(bitPattern: b).isMultiple(of: MemoryLayout<Float>.alignment)
        {
            sum += right.power(b.assumingMemoryBound(to: Float.self), frames: frames, step: 1)
            count += frames
        }
        totals.withLockIfAvailable { [sum, count] t in
            t.energy += sum
            t.samples += count
        }
    }

    func read() -> Totals {
        totals.withLock { t in
            defer { t = Totals() }
            return t
        }
    }
}

struct MusicEnvelope {
    private var peak = SIMD8<Float>(repeating: -22)
    private var frame = MusicBands()
    private var gap: Float = 0

    // Small tilt for the upper bands, where typical recordings carry less energy.
    // The moving reference lets a quiet passage keep its detail. The absolute
    // noise gate stops that sensitivity from turning silence into movement.
    mutating func measure(_ totals: MusicInput.Totals, elapsed: Double) -> MusicBands {
        let dt = Float(min(0.2, max(0.003, elapsed)))
        gap = totals.samples > 0 ? 0 : gap + dt
        if gap > 0 && gap < 0.11 { return frame }
        let power = totals.energy / Float(max(1, totals.samples))
        let tilt = SIMD8<Float>(0, 2, 4, 6, 9, 12, 0, 0)
        let rise = 1 - expf(-dt / 0.010)
        let fall = 1 - expf(-dt / 0.084)
        var levels = SIMD8<Float>(repeating: -120)
        for i in 0..<6 {
            levels[i] = 10 * log10f(max(1e-12, power[i])) + tilt[i]
            peak[i] = max(levels[i], -34, peak[i] - 4.6 * dt)
        }
        // Share part of the reference so bleed into adjacent filters stays
        // below the dominant band and all six bars don't track at full height.
        let overall = peak.max()
        for i in 0..<6 {
            let reference = 0.43 * peak[i] + 0.40 * overall - 0.17 * 16
            let db = levels[i]
            let level = db < -72 ? 0 : min(1, powf(10, (db - reference) * 0.035))
            let delta = level - frame.values[i]
            frame.values[i] += delta * (delta > 0 ? rise : fall)
            if frame.values[i] < 0.008 { frame.values[i] = 0 }
        }
        return frame
    }
}
