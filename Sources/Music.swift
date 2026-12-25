import AppKit
import ImageIO

// Retain a small thumbnail for the current track, never a library or an audio file.
struct Cover {
    let image: NSImage
    let accent: Ink

    init(image: NSImage, accent: Ink) {
        self.image = image
        self.accent = accent
    }

    static func accepts(width: Int, height: Int) -> Bool {
        (2...16384).contains(width) && (2...16384).contains(height) && width * height <= 64_000_000
    }

    init?(data: Data) {
        guard (32...32_000_000).contains(data.count),
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            Self.accepts(width: width, height: height),
            let thumb = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 180,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { return nil }
        let edge = min(thumb.width, thumb.height)
        guard edge > 1,
            let square = thumb.cropping(
                to: Box(
                    x: (thumb.width - edge) / 2, y: (thumb.height - edge) / 2,
                    width: edge, height: edge))
        else { return nil }
        image = NSImage(cgImage: square, size: NSSize(width: edge, height: edge))
        accent = Self.tint(square)
    }

    // Weight hue by both area and chroma. Dark and neutral covers stay legible on the bezel.
    private static func tint(_ image: CGImage) -> Ink {
        let n = 20
        guard
            let ctx = CGContext(
                data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self)
        else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: Box(x: 0, y: 0, width: n, height: n))
        var weights = Array(repeating: CGFloat.zero, count: 24)
        var h = weights
        var sat = weights
        var brightness = weights
        for i in stride(from: 0, to: n * n * 4, by: 4) where pixels[i + 3] > 160 {
            let c = Ink(
                srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            let s = c.saturationComponent
            let b = c.brightnessComponent
            guard b > 0.15 && s > 0.11 else { continue }
            let hue = c.hueComponent
            let index = min(23, Int(hue * 24))
            let score = s * s * b * b
            weights[index] += score
            h[index] += hue * score
            sat[index] += s * score
            brightness[index] += b * score
        }
        guard let i = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[i] > 1 else { return .white }
        let w = weights[i]
        let hue = h[i] / w
        let blue = hue > 0.58 && hue < 0.78
        return Ink(
            calibratedHue: hue, saturation: min(blue ? 0.46 : 0.68, sat[i] / w * 0.86),
            brightness: max(0.93, brightness[i] / w), alpha: 1)
    }
}

private typealias Descriptor = NSAppleEventDescriptor
func appleEventCode(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

// Typed Apple Events addressed to an already-running Music process.
// Property and object codes come from Music's scripting dictionary.
struct TrackInfo {
    let title: String
    let artist: String
    let album: String
    var key: String { [title, artist, album].joined(separator: "\u{001F}") }
}

struct MusicReader {
    let pid: pid_t
    private static func object(_ type: String, _ form: String, _ selector: Descriptor, _ parent: Descriptor)
        -> Descriptor
    {
        let d = Descriptor.record()
        d.setDescriptor(Descriptor(typeCode: appleEventCode(type)), forKeyword: appleEventCode("want"))
        d.setDescriptor(Descriptor(enumCode: appleEventCode(form)), forKeyword: appleEventCode("form"))
        d.setDescriptor(selector, forKeyword: appleEventCode("seld"))
        d.setDescriptor(parent, forKeyword: appleEventCode("from"))
        return d.coerce(toDescriptorType: appleEventCode("obj ")) ?? d
    }
    private static func property(_ name: String, _ owner: Descriptor = .null()) -> Descriptor {
        object("prop", "prop", Descriptor(typeCode: appleEventCode(name)), owner)
    }
    private func get(_ target: Descriptor) throws -> Descriptor? {
        let event = Descriptor(
            eventClass: appleEventCode("core"), eventID: appleEventCode("getd"),
            targetDescriptor: Descriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        event.setParam(target, forKeyword: appleEventCode("----"))
        let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 5)
        if let err = reply.paramDescriptor(forKeyword: appleEventCode("errn")), err.int32Value != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(err.int32Value))
        }
        return reply.paramDescriptor(forKeyword: appleEventCode("----"))
    }

    func state() throws -> Bool? {
        guard let value = try get(Self.property("pPlS")) else { return nil }
        let state = value.enumCodeValue
        if state == appleEventCode("kPSS") || state == appleEventCode("kPSp") { return false }
        if [appleEventCode("kPSP"), appleEventCode("kPSF"), appleEventCode("kPSR")].contains(state) {
            return true
        }
        return nil
    }

    private var track: Descriptor { Self.property("pTrk") }
    func info() -> TrackInfo? {
        func value(_ name: String) -> String {
            DisplayText.clean(try? get(Self.property(name, track))?.stringValue) ?? ""
        }
        let title = value("pnam")
        guard !title.isEmpty else { return nil }
        return TrackInfo(title: title, artist: value("pArt"), album: value("pAlb"))
    }

    func artwork() -> Cover? {
        let art = Self.object("cArt", "indx", Descriptor(int32: 1), track)
        for key in ["pRaw", "pPCT"] {
            if let raw = try? get(Self.property(key, art))?.data, let cover = Cover(data: raw) { return cover }
        }
        return nil
    }
}

// Artwork can arrive after Music's notification. Recheck on a serial queue, cancel stale
// requests on skips and poll only during active playback for stations that omit notifications.
final class MusicArtwork {
    private let worker = DispatchQueue(label: "local.orbit.cover", qos: .userInitiated)
    private var revision = 0
    private var next: DispatchWorkItem?
    private var attempts = 0
    private var known = ""
    private var active = false
    private(set) var denied = false
    var update: ((TrackInfo?, Cover?, Bool) -> Void)?

    func stop() {
        active = false
        revision += 1
        next?.cancel()
        next = nil
        known = ""
    }

    func follow(changed: Bool = false) {
        guard Option.audio.enabled, Option.artwork.enabled else {
            stop()
            return
        }
        if active && !changed { return }
        revision += 1
        active = true
        denied = false
        attempts = 0
        if changed { known = "" }
        schedule(after: changed ? 0.13 : 0.04)
    }

    private func schedule(after delay: Double) {
        next?.cancel()
        let ticket = revision
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.active, self.revision == ticket,
                let app = MusicIdentity.current
            else { return }
            let reader = MusicReader(pid: app.processIdentifier)
            let last = self.known
            let retry = self.attempts
            self.worker.async { [weak self] in
                var isPlaying: Bool?
                var denied = false
                do { isPlaying = try reader.state() } catch {
                    denied = [-1743, -1744].contains((error as NSError).code)
                }
                let info = isPlaying == true ? reader.info() : nil
                var image: Cover?
                if let info, info.key != last, retry < 4 || retry % 6 == 0 {
                    image = reader.artwork()
                    if image != nil && reader.info()?.key != info.key { image = nil }
                }
                let result = (isPlaying, denied, info, image)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.active, self.revision == ticket else { return }
                    if result.1 {
                        self.denied = true
                        self.stop()
                        return
                    }
                    if result.0 == false {
                        if retry == 0 && last.isEmpty {
                            self.attempts += 1
                            self.schedule(after: 0.5)
                            return
                        }
                        self.stop()
                        self.update?(nil, nil, false)
                        return
                    }
                    if let track = result.2, track.key != last {
                        if result.3 != nil { self.known = track.key }
                        self.update?(track, result.3, true)
                    }
                    self.attempts = (result.2?.key == self.known && !self.known.isEmpty) ? 0 : self.attempts + 1
                    let wait: Double = (1...3).contains(self.attempts) ? [0, 0.55, 1.15, 2.5][self.attempts] : 5
                    self.schedule(after: wait)
                }
            }
        }
        next = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }
}

// Timestamps come from the local Music app. Track identity is checked again
// just before a seek, including a persistent ID when the track supplies one.
struct SongPosition {
    let identity: String
    let duration: TimeInterval
    var seconds: TimeInterval
    var sampled: Date
    var playing: Bool

    func current(_ now: Date) -> Double {
        min(duration, max(0, seconds + (playing ? max(0, now.timeIntervalSince(sampled)) : 0)))
    }
    func at(_ fraction: CGFloat) -> Double {
        min(max(0, duration - 0.1), max(0, Double(fraction) * duration))
    }
    static func label(_ interval: TimeInterval) -> String {
        let s = interval.isFinite ? Int(max(0, min(604800, interval))) : 0
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension MusicReader {
    private func number(_ key: String, _ target: Descriptor = .null()) -> Double? {
        guard let reply = try? get(Self.property(key, target)),
            let n = reply.coerce(toDescriptorType: appleEventCode("doub"))?.doubleValue, n.isFinite
        else { return nil }
        return n
    }
    private func identity() -> String? {
        let identifier = (try? get(Self.property("pPIS", track))?.stringValue) ?? ""
        if !identifier.isEmpty && identifier.utf8.count <= 128 && identifier != "0000000000000000" {
            return "id-" + identifier
        }
        return info()?.key
    }
    func position() -> SongPosition? {
        guard let key = identity(), let duration = number("pDur", track), duration > 0.5, duration < 604800,
            let playing = try? state(), let seconds = number("pPos"), seconds >= 0,
            seconds <= duration + 1, key == identity()
        else { return nil }
        return SongPosition(
            identity: key, duration: duration, seconds: min(seconds, duration), sampled: Date(), playing: playing)
    }

    enum SeekError: Error { case changed, unavailable }
    func seek(_ request: SongPosition) throws {
        guard let length = number("pDur", track), abs(length - request.duration) < 0.6,
            length > 0.5, request.seconds.isFinite, identity() == request.identity
        else {
            throw SeekError.changed
        }
        let target = min(max(0, request.seconds), length - 0.1)
        let event = Descriptor(
            eventClass: appleEventCode("core"), eventID: appleEventCode("setd"),
            targetDescriptor: Descriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        event.setParam(Self.property("pPos"), forKeyword: appleEventCode("----"))
        event.setParam(Descriptor(double: target), forKeyword: appleEventCode("data"))
        let answer = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 2)
        if let err = answer.paramDescriptor(forKeyword: appleEventCode("errn")), err.int32Value != 0 {
            throw SeekError.unavailable
        }
    }
}

// Refresh only while a Music panel is open. The display extrapolates between
// polls, so the animation clock never sends events to Music.
final class SongClock {
    private let worker = DispatchQueue(label: "local.orbit.position", qos: .userInitiated)
    private var generation = 0
    private var pid: pid_t?
    private var revision: String?
    private var playing: Bool?
    private var next: DispatchWorkItem?
    var update: ((SongPosition?) -> Void)?
    var problem: ((String) -> Void)?

    func follow(_ key: String?, playing: Bool? = nil) {
        let app = key == nil ? nil : MusicIdentity.current
        let id = app?.processIdentifier
        let changed = revision != key || pid != id
        guard changed || playing != self.playing else { return }
        self.playing = playing
        generation += 1
        next?.cancel()
        next = nil
        pid = id
        revision = key
        if changed { update?(nil) }
        if id != nil { schedule(after: 0.04) }
    }

    private func schedule(after delay: Double, retry: Bool = true) {
        guard let id = pid else { return }
        next?.cancel()
        let version = generation
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.generation == version else { return }
            self.worker.async { [weak self] in
                let value = MusicReader(pid: id).position()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == version else { return }
                    // A transient empty reply during a play/pause transition
                    // must not replace the time labels or cancel a drag.
                    if value == nil && retry {
                        self.schedule(after: 0.18, retry: false)
                    } else {
                        self.update?(value)
                        self.schedule(after: value == nil ? 3 : 1.25)
                    }
                }
            }
        }
        next = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    func commit(_ request: SongPosition) {
        guard let id = pid else { return }
        next?.cancel()
        generation += 1
        let version = generation
        update?(request)
        worker.async { [weak self] in
            var errorText: String?
            do { try MusicReader(pid: id).seek(request) } catch MusicReader.SeekError.changed {
                errorText = "Song changed"
            } catch { errorText = "Seeking unavailable" }
            let message = errorText
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == version else { return }
                if let message {
                    self.update?(nil)
                    self.problem?(message)
                }
                self.schedule(after: 0.20)
            }
        }
    }
}
