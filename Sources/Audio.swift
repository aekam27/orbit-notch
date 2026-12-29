import AppKit
import AudioToolbox
import CoreAudio

// Output and player discovery. MusicTap handles the separate opt-out Music meter.
private let systemAudio = AudioObjectID(kAudioObjectSystemObject)
private let globalScope = kAudioObjectPropertyScopeGlobal
private let outputScope = kAudioObjectPropertyScopeOutput
private let volumeProperty = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

private func address(_ selector: UInt32, _ scope: UInt32 = globalScope) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

private func number(_ object: AudioObjectID, _ selector: UInt32, _ scope: UInt32 = globalScope) -> UInt32? {
    var key = address(selector, scope)
    var result: UInt32 = 0
    var size: UInt32 = 4
    return AudioObjectGetPropertyData(object, &key, 0, nil, &size, &result) == noErr ? result : nil
}

private func string(_ object: AudioObjectID, _ selector: UInt32) -> String? {
    var key = address(selector)
    var result: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: result))
    guard AudioObjectGetPropertyData(object, &key, 0, nil, &size, &result) == noErr else { return nil }
    return result?.takeRetainedValue() as String?
}

private func canSet(_ object: AudioObjectID, _ selector: UInt32) -> Bool {
    var key = address(selector, outputScope)
    var settable: DarwinBoolean = false
    return AudioObjectIsPropertySettable(object, &key, &settable) == noErr && settable.boolValue
}

private func set(_ object: AudioObjectID, _ selector: UInt32, _ value: UInt32) {
    var key = address(selector, outputScope)
    var bits = value
    _ = AudioObjectSetPropertyData(object, &key, 0, nil, 4, &bits)
}

private final class AudioSubscription {
    private let object: AudioObjectID
    private var key: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock
    init(_ object: AudioObjectID, _ key: AudioObjectPropertyAddress, _ callback: @escaping () -> Void) {
        self.object = object
        self.key = key
        self.block = { _, _ in callback() }
        AudioObjectAddPropertyListenerBlock(object, &self.key, .main, block)
    }
    deinit { AudioObjectRemovePropertyListenerBlock(object, &key, .main, block) }
}

struct SoundLevel: Equatable {
    var device: String = "Sound Output"
    var value: CGFloat = 0
    var muted = false
    var writable = false
    var canMute = false
    var outputID: AudioObjectID = 0
    var visible: CGFloat { muted ? 0 : value }
    var percent: Int { Int((visible * 100).rounded()) }
    var icon: String {
        if !writable && !muted { return "speaker.wave.2.fill" }
        if percent == 0 { return "speaker.slash.fill" }
        if percent < 34 { return "speaker.wave.1.fill" }
        if percent < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

struct Player {
    var id: String
    var name: String
    var icon: NSImage?
    var title: String?
    var artist: String?
    var playing: Bool
    var album: String?
    var cover: Cover?
    var displayTitle: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? name }
    var displayArtist: String? { artist.flatMap { $0.isEmpty ? nil : $0 } }
    var music: Bool { id == MusicIdentity.identifier }
    var canScript: Bool { ["com.apple.Music", "com.spotify.client", "org.videolan.vlc"].contains(id) }
}

final class AudioMonitor: NSObject {
    var volumeChanged: ((SoundLevel) -> Void)?
    var playerChanged: ((Player?) -> Void)?
    private(set) var level = SoundLevel()
    private(set) var player: Player?
    let artwork = MusicArtwork()
    private var output: AudioObjectID = 0
    private var outputRevision = 0
    private var cachedRoute: MusicRoute?
    private var lastSampleRate: Double?

    private func checkRate() {
        var key = address(kAudioDevicePropertyNominalSampleRate)
        var size = UInt32(MemoryLayout<Double>.size)
        var rate = 0.0
        guard output != 0, AudioObjectGetPropertyData(output, &key, 0, nil, &size, &rate) == noErr,
            rate.isFinite, rate > 0, rate != lastSampleRate
        else { return }
        if lastSampleRate != nil { outputRevision += 1 }
        lastSampleRate = rate
        cachedRoute = nil
    }
    private var blocked = false
    private var musicPauseUntil: TimeInterval = 0
    private var core = [AudioSubscription]()
    private var device = [AudioSubscription]()
    private var processes = [AudioObjectID: AudioSubscription]()
    private var live = [String]()
    private var metadata = [String: Player]()
    private var selection: DispatchWorkItem?

    init(monitor: Bool = true) {
        super.init()
        guard monitor else { return }
        artwork.update = { [weak self] info, image, playing in
            guard let self, var p = self.player, p.music else { return }
            p.playing = playing
            if !playing {
                self.musicPauseUntil = ProcessInfo.processInfo.systemUptime + 1.4
            }
            if let info {
                let different = p.title != info.title || p.artist != info.artist || p.album != info.album
                if different { p.cover = nil }
                p.title = info.title
                p.artist = info.artist
                p.album = info.album
            }
            if let image { p.cover = image }
            self.metadata[p.id] = p
            self.player = p
            self.playerChanged?(p)
        }
        core = [
            AudioSubscription(systemAudio, address(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in
                self?.bindOutput()
            },
            AudioSubscription(systemAudio, address(kAudioHardwarePropertyProcessObjectList)) { [weak self] in
                self?.bindProcesses()
            },
        ]
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(musicUpdate(_:)),
                name: Notification.Name(name), object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(terminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        bindOutput()
        bindProcesses()
        selection?.cancel()
        refreshPlaying()
    }
    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func bindOutput() {
        device.removeAll()
        let current = number(systemAudio, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        if current != output {
            output = current
            cachedRoute = nil
            lastSampleRate = nil
            outputRevision += 1
        }
        checkRate()
        if output != 0 {
            device.append(
                AudioSubscription(output, address(kAudioDevicePropertyNominalSampleRate)) { [weak self] in
                    self?.checkRate()
                    self?.schedulePlaying()
                })
            for prop in [volumeProperty, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
                var key = address(prop, outputScope)
                guard AudioObjectHasProperty(output, &key) else { continue }
                device.append(AudioSubscription(output, key) { [weak self] in self?.readLevel() })
            }
        }
        readLevel()
        schedulePlaying()
    }

    // Build an allowlist of Music's own Core Audio process objects. An absent
    // process or a paused player must never turn into a global mix.
    var musicRoute: MusicRoute? {
        guard !blocked, player?.music == true, player?.playing == true else { return nil }
        guard let pid = MusicIdentity.current?.processIdentifier else { return nil }
        if let cachedRoute, cachedRoute.pid == pid { return cachedRoute }
        let ids = processes.keys.filter {
            number($0, kAudioProcessPropertyPID) == UInt32(bitPattern: pid)
        }.sorted()
        guard ids.contains(where: { number($0, kAudioProcessPropertyIsRunningOutput) == 1 }) else { return nil }
        cachedRoute = MusicRoute(pid: pid, processes: ids, output: output, revision: outputRevision)
        return cachedRoute
    }

    private func readLevel() {
        var updated = SoundLevel(outputID: output)
        if output != 0 {
            updated.device = DisplayText.clean(string(output, kAudioObjectPropertyName)) ?? "Sound Output"
            // Some external outputs expose mute but no software volume scalar.
            if let mute = number(output, kAudioDevicePropertyMute, outputScope) {
                updated.muted = mute == 1
                updated.canMute = canSet(output, kAudioDevicePropertyMute)
            }
        }
        if output != 0, let bits = number(output, volumeProperty, outputScope) {
            let volume = Float(bitPattern: bits)
            if volume.isFinite {
                updated.value = max(0, min(1, CGFloat(volume)))
                updated.writable = canSet(output, volumeProperty)
            }
        }
        guard level != updated else { return }
        level = updated
        volumeChanged?(level)
    }
    func setVolume(_ value: CGFloat) {
        guard level.writable, value.isFinite else { return }
        set(output, volumeProperty, Float(max(0, min(1, value))).bitPattern)
        if level.canMute && level.muted && value > 0 { set(output, kAudioDevicePropertyMute, 0) }
        readLevel()
    }
    func toggleMute() {
        guard level.canMute else { return }
        set(output, kAudioDevicePropertyMute, level.muted ? 0 : 1)
        readLevel()
    }

    private func bindProcesses() {
        var key = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemAudio, &key, 0, nil, &size) == noErr else { return }
        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard size.isMultiple(of: stride), size / stride <= 65536 else { return }
        let capacity = size
        var objects = [AudioObjectID](repeating: 0, count: Int(size / stride))
        if size != 0 {
            guard AudioObjectGetPropertyData(systemAudio, &key, 0, nil, &size, &objects) == noErr else { return }
        }
        guard size <= capacity, size.isMultiple(of: stride) else { return }
        let ids = Set(objects.prefix(Int(size / stride))).subtracting([0])
        cachedRoute = nil
        processes = processes.filter { ids.contains($0.key) }
        for id in ids where processes[id] == nil {
            processes[id] = AudioSubscription(id, address(kAudioProcessPropertyIsRunningOutput)) { [weak self] in
                self?.schedulePlaying()
            }
        }
        schedulePlaying()
    }

    private func schedulePlaying(after delay: Double = 0.15) {
        // Ignore very short UI sounds, and allow helpers to settle on a device change.
        selection?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.refreshPlaying() }
        selection = task
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }

    private func identify(_ object: AudioObjectID) -> NSRunningApplication? {
        guard let pid = number(object, kAudioProcessPropertyPID), pid > 0,
            pid != UInt32(bitPattern: getpid())
        else { return nil }
        let owner = NSRunningApplication(processIdentifier: pid_t(bitPattern: pid))
        if let owner, owner.activationPolicy == .regular { return owner }
        // Chromium and WebKit usually play audio from a helper, not their main process.
        let bundle = string(object, kAudioProcessPropertyBundleID) ?? owner?.bundleIdentifier ?? ""
        let safari = bundle.hasPrefix("com.apple.WebKit.") || bundle.hasPrefix("com.apple.Safari.")
        let matches = NSWorkspace.shared.runningApplications.filter {
            guard $0.activationPolicy == .regular, let bid = $0.bundleIdentifier else { return false }
            return bundle == bid || bundle.hasPrefix(bid + ".") || (safari && bid == "com.apple.Safari")
        }
        return matches.max(by: { ($0.bundleIdentifier?.count ?? 0) < ($1.bundleIdentifier?.count ?? 0) })
    }

    // Keep a newly opened, paused player in the monitor so the next output
    // refresh does not immediately clear the player shown in the notch.
    func musicOpened(_ app: NSRunningApplication) {
        guard player == nil else { return }
        player = Player(
            id: MusicIdentity.identifier, name: app.localizedName ?? "Music", icon: app.icon,
            playing: false)
        playerChanged?(player)
    }

    func refreshPlaying() {
        cachedRoute = nil
        var active = [String: NSRunningApplication]()
        for id in processes.keys.sorted() where number(id, kAudioProcessPropertyIsRunningOutput) == 1 {
            guard let app = identify(id), let bid = app.bundleIdentifier else { continue }
            if bid == MusicIdentity.identifier, app != MusicIdentity.current { continue }
            active[bid] = app
        }
        live.removeAll { active[$0] == nil }
        live.append(contentsOf: active.keys.sorted().filter { !live.contains($0) })
        let music = MusicIdentity.identifier
        // A "Playing" notification can outlive the audio stream. Only a live
        // output can win selection. Ignore the short tail after a pause.
        let remaining = musicPauseUntil - ProcessInfo.processInfo.systemUptime
        if active[music] == nil {
            musicPauseUntil = 0
        } else if remaining > 0 {
            active[music] = nil
            // A quick resume may be the final output event we receive.
            schedulePlaying(after: remaining + 0.02)
        }
        let chosen = active[music] != nil ? music : live.last(where: { active[$0] != nil })
        if let id = chosen, let app = active[id] {
            var item =
                metadata[id] ?? Player(id: id, name: app.localizedName ?? "Audio", icon: app.icon, playing: true)
            item.playing = true
            player = item
        } else if var last = player {
            if MusicIdentity.runningPlayer(last.id) == nil {
                player = nil
            } else {
                last.playing = false
                player = last
            }
        }
        syncArtwork()
        playerChanged?(player)
    }

    func setBlocked(_ value: Bool) {
        guard value != blocked else { return }
        blocked = value
        syncArtwork()
    }

    func syncArtwork(changed: Bool = false) {
        if !blocked, let p = player, p.music, p.playing, Option.artwork.enabled, Option.audio.enabled {
            artwork.follow(changed: changed)
        } else {
            artwork.stop()
            if !Option.artwork.enabled {
                player?.cover = nil
                metadata[MusicIdentity.identifier]?.cover = nil
                playerChanged?(player)
            }
        }
    }

    @objc private func terminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let id = app.bundleIdentifier
        else { return }
        metadata[id] = nil
        if id == MusicIdentity.identifier {
            cachedRoute = nil
            musicPauseUntil = 0
            artwork.stop()
        }
        if player?.id == id {
            player = nil
            playerChanged?(nil)
            schedulePlaying()
        }
    }
    @objc private func musicUpdate(_ note: Notification) {
        // Distributed notifications are untrusted hints. They never provide a PID, a command,
        // a file, or image data. The tap independently verifies its target on the setup queue.
        guard let values = note.userInfo, let status = values["Player State"] as? String,
            ["Playing", "Paused", "Stopped"].contains(status)
        else { return }
        let id: String
        switch note.name.rawValue {
        case "com.spotify.client.PlaybackStateChanged": id = "com.spotify.client"
        case "com.apple.Music.playerInfo": id = MusicIdentity.identifier
        default: return
        }
        guard let app = MusicIdentity.runningPlayer(id) else { return }
        var item = Player(
            id: id, name: app.localizedName ?? "Music", icon: app.icon,
            title: DisplayText.clean(values["Name"] as? String),
            artist: DisplayText.clean(values["Artist"] as? String), playing: status == "Playing")
        item.album = DisplayText.clean(values["Album"] as? String)
        let previous = metadata[id]
        // Some pause/resume notifications contain only the playback state.
        if item.music, let previous, item.title == nil || item.title == previous.title {
            item.title = item.title ?? previous.title
            item.artist = item.artist ?? previous.artist
            item.album = item.album ?? previous.album
        }
        let same =
            previous?.title == item.title && previous?.artist == item.artist && previous?.album == item.album
        if same, previous?.playing == item.playing, player?.id == id, player?.playing == item.playing { return }
        if item.music {
            cachedRoute = nil
            if same { item.cover = previous?.cover }
            // Music can announce playback before Core Audio starts. Preserve the metadata
            // until the output listener fires, without letting a notification start capture.
            if item.playing
                && !processes.keys.contains(where: {
                    number($0, kAudioProcessPropertyPID) == UInt32(bitPattern: app.processIdentifier)
                        && number($0, kAudioProcessPropertyIsRunningOutput) == 1
                })
            {
                musicPauseUntil = 0
                metadata[id] = item
                schedulePlaying()
                return
            }
            musicPauseUntil = item.playing ? 0 : ProcessInfo.processInfo.systemUptime + 1.4
        }
        metadata[id] = item
        if !item.music && player?.music == true && player?.playing == true {
            schedulePlaying()
            return
        }
        if item.playing || player?.id == id || player == nil {
            player = item
            syncArtwork(changed: !same || previous?.playing != item.playing)
            playerChanged?(player)
            if !item.playing { schedulePlaying() }
        }
    }
}
