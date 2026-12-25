import AppKit

enum Action: Hashable {
    case expand, fold, page, timerPage, audioPage, options, player, previous, play, next, volume, mute
    case duration, start, reset
    case file(URL)
    case forget(URL)
    case clear
    case energyPage, batteryToggle, visualizer, seek
}

struct Hit {
    var action: Action
    var rect: Box
    var help: String
}

enum Section { case timer, media, files, energy }

final class Interface {
    var notch: Notch
    var clock = FocusClock()
    var power = Battery()
    var audio = SoundLevel()
    var player: Player? {
        didSet {
            let changed =
                player?.id != oldValue?.id || (oldValue?.title != nil && player?.title != oldValue?.title)
                || (oldValue?.artist != nil && player?.artist != oldValue?.artist)
            let now = Date()
            if changed {
                clearHistory()
                timeline = nil
                pausedBands = nil
                heldAt = nil
                heldDuration = 0
            }
            if player?.playing != oldValue?.playing {
                if player?.playing == false {
                    heldAt = now
                    if !changed {
                        pausedBands = bands ?? pausedBands
                        history.suspend()
                    }
                } else if let heldAt {
                    heldDuration += max(0, now.timeIntervalSince(heldAt))
                    self.heldAt = nil
                }
                if var mark = timeline {
                    mark.seconds = mark.current(now)
                    mark.playing = player?.playing == true
                    mark.sampled = now
                    timeline = mark
                }
            }
            if player?.music != true { scopeMode = false }
            if player?.cover != nil && (oldValue?.title != player?.title || oldValue?.cover == nil) {
                sleeveChanged = Date()
            }
        }
    }
    private var heldAt: Date?
    private var heldDuration = 0.0
    private(set) var pausedBands: MusicBands?
    func rotation(_ now: Date) -> Double {
        (heldAt ?? now).timeIntervalSinceReferenceDate - heldDuration
    }
    private var sleeveChanged = Date.distantPast
    var activityStart = Date()
    private var heightNow: CGFloat = 0
    var coding = false
    var composited = false
    var bands: MusicBands?
    var awaitingLevels = false
    var scopeMode = false
    var history = LevelHistory()
    var frozen: LevelHistory?
    var timeline: SongPosition? {
        didSet {
            if timeline?.identity != oldValue?.identity { cancelSeek() }
        }
    }
    var destination: SongPosition?
    var plot = Box.zero
    var scopeStart = Date()
    var energyStart = Date()
    var canVisualize: Bool {
        player?.music == true && (bands != nil || pausedBands != nil || scopeMode) && !reducedMotion
            && Option.liveWaves.enabled
    }

    func seekPreview(_ point: Point, begin: Bool = false) {
        if begin {
            guard let timeline else { return }
            destination = timeline
            frozen = history
        }
        guard var value = destination, value.identity == timeline?.identity, plot.width > 1 else { return }
        value.seconds = value.at((point.x - plot.minX) / plot.width)
        value.playing = false
        destination = value
    }
    func releaseSeek(_ point: Point) -> SongPosition? {
        defer { cancelSeek() }
        guard abs(point.y - plot.midY) <= 74 else { return nil }
        seekPreview(point)
        guard var value = destination, value.identity == timeline?.identity else { return nil }
        value.playing = timeline?.playing == true
        value.sampled = Date()
        return value
    }
    func cancelSeek() {
        frozen = nil
        destination = nil
    }
    func clearHistory() {
        history = LevelHistory()
        cancelSeek()
    }
    var musicVisible: Bool { player?.playing == true && Option.audio.enabled }

    var shelf = Shelf() {
        didSet { fileIcons = fileIcons.filter { shelf.urls.contains($0.key) } }
    }
    var page: Section = .timer
    var shelfOpen: Bool { page == .files }
    var preferredPage: Section {
        if player?.music == true && musicVisible { return .media }
        if clock.started { return .timer }
        if player?.music == true && pausedBands != nil && Option.audio.enabled { return .media }
        if player?.playing == true && Option.audio.enabled { return .media }
        return .timer
    }
    var receiving = false
    var banner: String?
    var hovered: Action?
    var pressed: Action?
    var reducedMotion = false
    private var fileIcons = [URL: NSImage]()
    private(set) var hits = [Hit]()
    private(set) var volumeRect = Box.zero

    init(_ notch: Notch) { self.notch = notch }
    func hit(_ point: Point) -> Action? { hits.last(where: { $0.rect.contains(point) })?.action }
    func fileIcon(_ url: URL) -> NSImage {
        if let found = fileIcons[url] { return found }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        fileIcons[url] = image
        return image
    }
    @discardableResult private func button(
        _ action: Action, _ rect: Box, _ help: String,
        _ background: Ink? = nil, radius: CGFloat? = nil
    ) -> Bool {
        hits.append(Hit(action: action, rect: rect, help: help))
        if let background { Paint.pill(rect, background, radius) }
        let active = hovered == action
        if active { Paint.pill(rect, .hover, radius) }
        if pressed == action { Paint.pill(rect, Ink(white: 0, alpha: 0.25), radius) }
        return active
    }

    // The path curves out onto the menu bar like the physical bezel. Its top edge is flush at y=0.
    // MARK: - Panel geometry and drawing
    static func path(_ frame: Box, expanded: CGFloat) -> NSBezierPath {
        let w = frame.width
        let h = frame.height
        let b: CGFloat = 8
        let r = min(11 + expanded * 14, h - 9)
        let p = NSBezierPath()
        p.move(to: .zero)
        p.curve(
            to: Point(x: b, y: b), controlPoint1: Point(x: b * 0.56, y: 0), controlPoint2: Point(x: b, y: b * 0.44)
        )
        p.line(to: Point(x: b, y: h - r))
        p.curve(
            to: Point(x: b + r, y: h), controlPoint1: Point(x: b, y: h - r * 0.38),
            controlPoint2: Point(x: b + r * 0.38, y: h))
        p.line(to: Point(x: w - b - r, y: h))
        p.curve(
            to: Point(x: w - b, y: h - r), controlPoint1: Point(x: w - b - r * 0.38, y: h),
            controlPoint2: Point(x: w - b, y: h - r * 0.38))
        p.line(to: Point(x: w - b, y: b))
        p.curve(
            to: Point(x: w, y: 0), controlPoint1: Point(x: w - b, y: b * 0.44),
            controlPoint2: Point(x: w - b * 0.56, y: 0))
        p.close()
        return p
    }
    // Ordinary draws can paint in one pass. A settled player can instead give the
    // layer-backed playback view just the moving elements from the same layout.
    typealias PlayerDrawing = (Interface, Date) -> Void
    private var separatePlayback = false
    private(set) var foregroundDrawings: [PlayerDrawing] = []
    private(set) var playerDrawings: [PlayerDrawing] = []

    // Fixed artwork and text that must sit above the spinning disc or its glow.
    private func foreground(_ now: Date, draw: @escaping PlayerDrawing) {
        if separatePlayback { foregroundDrawings.append(draw) } else { draw(self, now) }
    }

    private func playback(_ now: Date, draw: @escaping PlayerDrawing) {
        if separatePlayback { playerDrawings.append(draw) } else { draw(self, now) }
    }

    func draw(in box: Box, face: Face, opacity: CGFloat = 1, now: Date = Date(), separatePlayback: Bool = false) {
        self.separatePlayback = separatePlayback
        playerDrawings.removeAll(keepingCapacity: true)
        foregroundDrawings.removeAll(keepingCapacity: true)
        hits.removeAll(keepingCapacity: true)
        let openness = max(0, min(1, (box.height - notch.depth - 2) / (notch.tall - notch.depth - 2)))
        let shape = Self.path(box, expanded: openness)
        if face == .hidden && box.width <= notch.cutout + 6 {
            // Nearly transparent so the top edge remains a reliable hover target.
            Ink(white: 0, alpha: 0.012).setFill()
            box.fill()
        } else {
            Ink.black.setFill()
            shape.fill()
        }
        if !face.expanded {
            if case .flash(let event) = face, event.powerDetails {
                hits.append(Hit(action: .energyPage, rect: box, help: "Show battery details"))
            } else {
                hits.append(Hit(action: .expand, rect: box, help: "Open Orbit"))
                if face == .playing && canVisualize {
                    let edge = (box.width - notch.cutout) / 2
                    hits.append(
                        Hit(
                            action: .visualizer,
                            rect: Box(x: box.width - edge, y: 0, width: edge, height: box.height),
                            help: "Open live visualizer"))
                }
            }
        }
        let target = face.size(notch)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Paint.save {
            shape.addClip()
            context.translateBy(x: (box.width - target.width) / 2, y: 0)
            context.setAlpha(opacity)
            if face.expanded {
                heightNow = box.height
                context.translateBy(x: 0, y: -6 * (1 - openness))
                dashboard(target, face: face, now: now)
            } else {
                folded(face, size: target, now: now)
            }
        }
    }
    func elapsed(_ now: Date) -> Double {
        reducedMotion ? 1.85 : max(0, now.timeIntervalSince(activityStart))
    }
    // MARK: - Compact content
    private func folded(_ face: Face, size: CGSize, now: Date) {
        let edge = (size.width - notch.cutout) / 2
        let l = (edge + 8) / 2
        let r = size.width - l
        let y = size.height / 2
        let time = reducedMotion ? 0.44 : now.timeIntervalSinceReferenceDate
        switch face {
        case .hidden, .open, .record, .scope: break
        case .idle:
            Paint.label("\(power.level)%", l - 24, y, 48, 12, .medium, .white, .center, digits: true)
            if power.present { Paint.battery(r, y, power) } else { Paint.symbol("bolt.fill", r, y, 12, .white) }
        case .playing:
            let paused = player?.playing == false && player?.music == true
            Motion.record(
                player?.cover, icon: player?.icon, l, r, y, time,
                growth: composited || reducedMotion ? 1 : now.timeIntervalSince(sleeveChanged) / 0.24,
                drawBars: !composited && !paused && !awaitingLevels, bands: bands)
            if paused || awaitingLevels {
                Paint.symbol(paused ? "pause.fill" : "music.note", r, y, 12, player?.cover?.accent ?? .white)
            }
        case .flash(.previewTrack):
            Motion.record(Motion.sample, icon: nil, l, r, y, time, growth: 1)
        case .coding, .flash(.previewWork):
            Motion.code(l, r, y, time, drawDots: !composited)
        case .flash(.task(let finished)):
            Motion.code(l, r, y, elapsed(now), finished: finished)
        case .flash(.link(let label, let glyph, let connected)):
            Motion.connection(label, glyph, connected, size, elapsed(now))
        case .flash(.previewPower(let on)):
            Motion.power(Battery(level: 76, plugged: on, charging: on, present: true), size, elapsed(now))
        case .timer:
            Paint.ring(Point(x: l, y: y), 9.25, clock.remaining(now) / clock.total, .timerHand, width: 2.25)
            if !clock.running { Paint.symbol("pause.fill", l, y, 7, .timerHand) }
            Paint.label(clock.label(now), r - 30, y, 60, 13, .semibold, .timerHand, .center, digits: true)
        case .shelf:
            Paint.symbol("tray.full.fill", l, y, 14, .white)
            Paint.pill(.at(r, y, 18, 18), .white)
            Paint.label(String(shelf.urls.count), r - 9, y, 18, 11, .bold, .black, .center)
        case .flash(.power):
            Motion.power(power, size, elapsed(now))
        case .flash(.reserve(let level)):
            let value = Battery(
                level: level, plugged: false, charging: false, present: true,
                minutesLeft: power.level == level ? power.minutesLeft : nil)
            Motion.reserve(value, size, elapsed(now), reducedMotion)
        case .flash(.complete):
            Paint.label("Timer ended", l - 44, y, 88, 12, .medium, .timerHand, .center)
            Paint.pill(.at(r - 31, y, 16, 16), .timerHand)
            Motion.drawCheck(.init(x: r - 31, y: y), .black, Motion.smooth(elapsed(now) / 0.4))
            Paint.label("\(clock.minutes) min", r - 17, y, 60, 13, .semibold, .white)
        case .flash(.files(let n)):
            Paint.symbol("tray.and.arrow.down.fill", l, y, 15, .white)
            Paint.label("\(n) added", r - 36, y, 72, 13, .semibold, .white, .center)
        case .flash(.notice(let s)):
            Paint.label(s, l - 67, y, 134, 12, .semibold, .white, .center)
            Paint.symbol("info.circle", r, y, 14, .secondaryText)
        }
    }
    // MARK: - Expanded controls
    private func dashboard(_ size: CGSize, face: Face, now: Date) {
        let w = size.width
        let top = max(32, notch.depth)
        let y = top / 2 + 2
        let center = size.width / 2
        // All navigation stays in the two unobscured menu bar areas.
        hits.append(Hit(action: .fold, rect: .at(center, top / 2, notch.cutout, top), help: "Collapse"))
        let pages: [(Section, Action, String, String)] = [
            (.timer, .timerPage, "timer", "Timer"),
            (.media, .audioPage, "waveform", "Sound and playback"),
            (.files, .page, shelf.urls.isEmpty ? "tray" : "tray.full.fill", "File shelf"),
        ]
        for (index, info) in pages.enumerated() {
            let x = CGFloat(34 + index * 30)
            let active = page == info.0
            let hot = button(info.1, .at(x, y, 27, 25), info.3, active ? .panel : nil, radius: 8)
            let color: Ink =
                info.0 == .timer && clock.started ? .timerHand : (active || hot ? .white : .secondaryText)
            Paint.symbol(info.2, x, y, 13, color, .medium)
        }
        if coding {
            Paint.pill(.at(w - 21, y - 7, 4.5, 4.5), Motion.ice)
        }
        if power.present {
            let hot = button(
                .energyPage, .at(w - 77, y, 68, 25), "Battery details", page == .energy ? .panel : nil, radius: 8)
            Paint.label(
                "\(power.level)%", w - 113, y, 38, 11.5, .medium,
                hot || page == .energy ? Motion.energyTint(power) : .secondaryText, .right, digits: true)
            Paint.battery(w - 58, y, power)
        }
        button(.options, .at(w - 29, y, 27, 25), "Options", radius: 8)
        Paint.symbol("ellipsis", w - 29, y, 13, .secondaryText, .semibold)
        switch page {
        case .timer: timerBody(top + 35, w, now)
        case .energy: energyBody(top, w, now)
        case .media:
            if let player, face == .scope {
                scopeBody(player, top, w, now)
            } else if let player, face == .record {
                albumBody(player, player.cover, top, w, now)
            } else {
                playerBody(top + 35, w)
            }
        case .files: trayBody(top, w)
        }
        if page != .files && page != .energy && size.height <= notch.tall { sound(top + 79, w, now) }
        if let banner {
            let bar = Box.at(center, top + 49, w - 46, 75)
            Paint.pill(bar, .panel, 15)
            Paint.label(banner, bar.minX + 6, bar.midY, bar.width - 12, 13, .medium, .white, .center)
        }
    }

    private func timerBody(_ y: CGFloat, _ w: CGFloat, _ now: Date) {
        let hot = button(.duration, .at(109, y, 173, 51), "Choose timer duration", radius: 12)
        Paint.dial(Point(x: 50, y: y), clock, now)
        Paint.label(clock.label(now), 85, y, 85, 29, .regular, .white, .left, digits: true)
        Paint.symbol("chevron.down", 178, y + 1, 10, hot ? .white : .secondaryText, .semibold)

        let right = w - 48
        if clock.started {
            button(.reset, .at(right - 49, y, 39, 39), "Reset", .panel)
            Paint.symbol("arrow.counterclockwise", right - 49, y, 16, .white, .medium)
        }
        let running = clock.running
        let tint: Ink = clock.started ? .timerHand : .white
        let background = clock.started ? tint.withAlphaComponent(0.20) : Ink.panel
        let title = running ? "Pause timer" : (clock.started ? "Resume timer" : "Start timer")
        button(.start, .at(right, y, 41, 41), title, background)
        Paint.symbol(running ? "pause.fill" : "play.fill", right + (running ? 0 : 1), y, 16, tint, .medium)
    }

    private func energyBody(_ top: CGFloat, _ w: CGFloat, _ now: Date) {
        let age = max(0, now.timeIntervalSince(energyStart))
        let tint = Motion.energyTint(power)
        Motion.reservoir(power, Point(x: 67, y: top + 47), 39, age, still: reducedMotion)
        let left: CGFloat = 128
        Paint.label(power.caption, left, top + 22, w - left - 34, 17, .semibold)
        let next = BatterySteps.marks.first { $0 < power.level }
        let info = power.estimate ?? (power.plugged ? "Connected to power" : "Battery level \(power.level)%")
        Paint.label(info, left, top + 43, w - left - 34, 13, .regular, tint)
        let enabled = Option.batterySteps.enabled
        let text = enabled ? (next.map { "Next alert at \($0)%" } ?? "Battery alerts on") : "Battery alerts off"
        let hot = button(
            .batteryToggle, Box(x: left - 7, y: top + 59, width: w - left - 19, height: 28),
            enabled ? "Turn battery alerts off" : "Turn battery alerts on", radius: 8)
        Paint.label(text, left, top + 73, w - left - 91, 12.5, .medium, hot ? .white : .secondaryText)
        let x = w - 48
        let y = top + 73
        Paint.pill(.at(x, y, 33, 19), enabled ? tint : .line)
        Paint.pill(.at(x + (enabled ? 7 : -7), y, 15, 15), enabled ? .black : .white)
    }

    // The bars are recent live energy. The illuminated fraction and playhead
    // always span the entire track, including sections not played yet.
    // MARK: - Media controls
    /// Only the playhead and measured heights move between clock ticks. Keep
    /// the two text labels in the fixed layer until a displayed second changes.
    private struct Readout: Equatable {
        let elapsed: TimeInterval
        let remaining: TimeInterval
    }
    private var lastReadout: Readout?
    private func readout(at now: Date) -> Readout? {
        guard let value = destination ?? timeline, value.duration.isFinite, value.duration > 0 else { return nil }
        let time = value.current(now)
        return Readout(elapsed: floor(time), remaining: ceil(max(0, value.duration - time)))
    }
    func needsReadout(at now: Date) -> Bool { readout(at: now) != lastReadout }

    private func seekBar(_ rect: Box, _ tint: Ink, _ now: Date, stacked: Bool) {
        let value = destination ?? timeline
        let long = (value?.duration ?? 0) >= 3600
        let sides: CGFloat = stacked ? 0 : (long ? 67 : 50)
        plot = rect.insetBy(dx: sides, dy: 0)
        if value != nil {
            hits.append(
                Hit(action: .seek, rect: plot.insetBy(dx: -4, dy: -4), help: "Drag to jump within the song"))
        }
        let active = hovered == .seek || destination != nil
        lastReadout = readout(at: now)
        let y = stacked ? plot.maxY + 11 : plot.midY
        foreground(now) { [lastReadout] _, _ in
            if let lastReadout {
                let elapsed = SongPosition.label(lastReadout.elapsed)
                let left = "−" + SongPosition.label(lastReadout.remaining)
                let width: CGFloat = stacked ? 77 : sides - 6
                Paint.label(
                    elapsed, rect.minX, y, width, 11.5, .medium, active ? tint : .white, .left, digits: true)
                Paint.label(
                    left, rect.maxX - width, y, width, 11.5, .medium, active ? tint : .secondaryText, .right,
                    digits: true)
            } else {
                Paint.label("–:––", rect.minX, y, 40, 11, .medium, .secondaryText, .left, digits: true)
                Paint.label("–:––", rect.maxX - 40, y, 40, 11, .medium, .secondaryText, .right, digits: true)
            }
        }
        playback(now) { ui, time in
            let position = ui.destination ?? ui.timeline
            let ratio = position.map { CGFloat($0.current(time) / $0.duration) }
            Motion.timeline(ui.plot, ui.frozen ?? ui.history, tint, ratio, active, ui.destination != nil)
        }
    }

    private func scopeBody(_ media: Player, _ top: CGFloat, _ w: CGFloat, _ now: Date) {
        let tint = media.cover?.accent ?? Motion.ice
        let disc = Point(x: 94, y: top + 81)
        hits.append(
            Hit(action: .visualizer, rect: .at(disc.x, disc.y, 144, 145), help: "Back to the record sleeve"))
        playback(now) { ui, time in
            let frame = ui.bands ?? ui.pausedBands ?? MusicBands()
            let progress = ui.reducedMotion ? 1 : Motion.smooth(time.timeIntervalSince(ui.scopeStart) / 0.37)
            let phase = ui.destination.map { $0.seconds * 0.52 } ?? ui.rotation(time)
            Motion.turntable(
                disc, media.cover, frame, ui.reducedMotion ? 0 : phase, progress, ui.hovered == .visualizer)
        }
        let x: CGFloat = 179
        let width = w - x - 29
        hits.append(
            Hit(action: .player, rect: Box(x: x, y: top + 7, width: width - 33, height: 50), help: "Open Music"))
        foreground(now) { _, _ in
            Paint.label(media.title ?? media.name, x, top + 22, width - 33, 16, .semibold)
            Paint.label(media.artist ?? "Apple Music", x, top + 44, width, 13, .regular, tint)
        }
        button(.visualizer, .at(w - 42, top + 23, 30, 30), "Back to the record sleeve", .panel)
        Paint.symbol("arrow.down.right.and.arrow.up.left", w - 42, top + 23, 11, .secondaryText, .medium)
        seekBar(Box(x: x, y: top + 60, width: width, height: 31), tint, now, stacked: true)
        let items: [(Action, String, String)] = [
            (.previous, "backward.fill", "Previous"),
            (.play, media.playing ? "pause.fill" : "play.fill", media.playing ? "Pause" : "Play"),
            (.next, "forward.fill", "Next"),
        ]
        for (i, item) in items.enumerated() {
            let cx = x + width * (0.14 + CGFloat(i) * 0.36)
            let y = top + 136
            button(item.0, .at(cx, y, 41, 40), item.2, i == 1 ? tint : nil)
            Paint.symbol(item.1, cx, y, i == 1 ? 19 : 17, i == 1 ? .black : .white, .medium)
        }
        sound(top + 177, w, now)
    }

    private func albumBody(_ media: Player, _ art: Cover?, _ top: CGFloat, _ w: CGFloat, _ now: Date) {
        let y = top + 57
        let tint = art?.accent ?? Motion.ice
        let opening = reducedMotion ? 1 : min(1, max(0, (heightNow - notch.tall + 28) / 69))
        hits.append(
            Hit(
                action: canVisualize ? .visualizer : .player,
                rect: Box(x: 23, y: top + 7, width: 137, height: 101),
                help: canVisualize ? "Open live visualizer" : "Open Music"))
        if let art {
            let center = Point(x: 74, y: y)
            Motion.glow(center, 122, art.accent, 0.29)
            let disc = Point(x: center.x + 37 * Motion.smooth(opening), y: center.y)
            Motion.platter(disc)
            playback(now) { ui, time in
                let phase = ui.reducedMotion ? 0.48 : ui.rotation(time)
                Motion.reflections(disc, phase: ui.destination.map { $0.seconds * 0.22 } ?? phase)
            }
            foreground(now) { _, _ in Motion.sleeve(center, disc: disc, cover: art) }
        } else {
            Motion.glow(Point(x: 90, y: y), 76, tint, 0.17)
            if let icon = media.icon {
                icon.draw(
                    in: .at(90, y, 83, 83), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                    hints: nil)
            } else {
                Paint.symbol("music.note", 90, y, 42, .secondaryText)
            }
        }
        let left: CGFloat = 172
        let title = media.displayTitle
        let artist = media.displayArtist ?? (media.album ?? media.name)
        if canVisualize {
            button(
                .visualizer, .at(w - 42, y - 32, 38, 32), "Open live visualizer", tint.withAlphaComponent(0.095),
                radius: 11)
        }
        hits.append(
            Hit(
                action: .player, rect: Box(x: left, y: y - 48, width: w - left - 66, height: 52),
                help: title + " · " + artist))
        Paint.label(title, left, y - 32, w - left - 64, 16, .semibold)
        Paint.label(artist, left, y - 10, w - left - 31, 13, .regular, tint)
        if awaitingLevels {
            Paint.symbol("music.note", w - 42, y - 32, 12, tint)
        } else if media.playing || pausedBands != nil {
            playback(now) { ui, time in
                let phase = ui.reducedMotion ? 0.48 : ui.rotation(time)
                Paint.wave(w - 42, y - 32, phase, tint, bands: ui.bands ?? ui.pausedBands)
            }
        }
        let items: [(Action, String, String)] = [
            (.previous, "backward.fill", "Previous"),
            (.play, media.playing ? "pause.fill" : "play.fill", media.playing ? "Pause" : "Play"),
            (.next, "forward.fill", "Next"),
        ]
        for (i, item) in items.enumerated() {
            let x = left + 30 + 70 * CGFloat(i)
            button(item.0, .at(x, y + 26, 44, 38), item.2)
            Paint.symbol(item.1, x, y + 26, i == 1 ? 22 : 17, .white, .medium)
        }
        seekBar(Box(x: 28, y: top + 114, width: w - 56, height: 28), tint, now, stacked: false)
        sound(top + 162, w, now)
    }

    private func playerBody(_ y: CGFloat, _ w: CGFloat) {
        guard let media = player else {
            // An idle output still has useful information. Omit inactive skip and playback controls.
            let device = audio.device
            let headphones = device.lowercased().contains("airpods") || device.lowercased().contains("headphone")
            let symbol =
                headphones ? "headphones" : (device.contains("MacBook") ? "laptopcomputer" : "hifispeaker.2")
            Paint.symbol(symbol, 49, y, 24, .white, .regular)
            Paint.label(device, 80, y - 8, w - 214, 14, .medium)
            Paint.label("Sound Output", 80, y + 11, w - 214, 12, .regular, .secondaryText)
            button(.player, .at(w - 76, y, 97, 29), "Open Music", .panel)
            Paint.label("Music", w - 107, y, 51, 12.5, .medium, .white, .center)
            Paint.symbol("arrow.up.right", w - 50, y, 10, .secondaryText, .medium)
            return
        }
        button(.player, Box(x: 24, y: y - 25, width: w - 193, height: 50), "Open " + media.name, radius: 10)
        if let cover = media.cover {
            Motion.glow(Point(x: 49, y: y), 77, cover.accent, 0.25)
            Motion.cover(cover, .at(50, y, 44, 44))
        } else if let icon = media.icon {
            icon.draw(
                in: .at(49, y, 47, 47), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                hints: nil)
        } else {
            Paint.symbol("music.note", 49, y, 20, .white, .regular)
        }
        let title = media.displayTitle
        let sub = media.displayArtist ?? (media.playing ? audio.device : "Paused")
        Paint.label(title, 80, y - 9, w - 245, 14.5, .semibold)
        Paint.label(sub, 80, y + 10, w - 245, 12.5, .regular, media.cover?.accent ?? .secondaryText)
        let commands: [(Action, String, String)] = [
            (.previous, "backward.fill", "Previous"),
            (.play, media.playing ? "pause.fill" : "play.fill", media.playing ? "Pause" : "Play"),
            (.next, "forward.fill", "Next"),
        ]
        for (i, command) in commands.enumerated() {
            let x = w - 135 + CGFloat(i * 45)
            button(command.0, .at(x, y, 40, 38), command.2)
            Paint.symbol(command.1, x, y, i == 1 ? 21 : 16, .white, .regular)
        }
    }

    private func sound(_ y: CGFloat, _ w: CGFloat, _ now: Date) {
        if audio.canMute {
            button(.mute, .at(38, y, 28, 25), audio.muted ? "Unmute" : "Mute")
        }
        if audio.writable {
            volumeRect = Box(x: 60, y: y - 11, width: w - 136, height: 22)
            hits.append(Hit(action: .volume, rect: volumeRect, help: "Volume · \(audio.percent)%"))
        }
        foreground(now) { ui, _ in ui.drawSound(y, w) }
    }

    private func drawSound(_ y: CGFloat, _ w: CGFloat) {
        Paint.symbol(audio.icon, 38, y, 12, .secondaryText, .medium)
        guard audio.writable else {
            Paint.label("Adjust volume on your device", 60, y, w - 90, 12, .regular, .secondaryText)
            return
        }
        let active = hovered == .volume || pressed == .volume
        let h: CGFloat = active ? 6 : 4.5
        let bar = Box.at(volumeRect.midX, y, volumeRect.width, h)
        Paint.pill(bar, .line)
        let value = bar.width * audio.visible
        if value > 0 {
            let tint: Ink = page == .media ? player?.cover?.accent ?? .white : .white
            Paint.pill(Box(x: bar.minX, y: bar.minY, width: value, height: h), tint)
        }
        if active { Paint.pill(.at(bar.minX + value, y, 11, 11), .white) }
        Paint.label(
            "\(audio.percent)%", w - 65, y, 36, 11.5, .medium, active ? .white : .secondaryText, .right,
            digits: true)
    }

    // MARK: - File shelf
    private func trayBody(_ top: CGFloat, _ w: CGFloat) {
        let y = top + 48
        if receiving || shelf.urls.isEmpty {
            if receiving { Paint.pill(.at(w / 2, y, w - 48, 80), .panel, 16) }
            Paint.symbol(
                receiving ? "tray.and.arrow.down.fill" : "tray.and.arrow.down", w / 2, y - 13, 22, .secondaryText,
                .regular)
            Paint.label(
                receiving ? "Release to add" : "Drop files here", 0, y + 17, w, 13, .medium, .white, .center)
            return
        }
        let cellWidth = (w - 45) / 5
        for (index, url) in shelf.urls.enumerated() {
            let x = 22.5 + cellWidth * (CGFloat(index) + 0.5)
            let active = button(
                .file(url), .at(x, y, cellWidth - 2, 76), "Show \(url.lastPathComponent) in Finder", radius: 10)
            let icon = fileIcon(url)
            icon.draw(
                in: .at(x, y - 9, 39, 39), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                hints: nil)
            Paint.label(
                url.lastPathComponent, x - cellWidth / 2 + 4, y + 21, cellWidth - 8, 10.5, .regular, .white,
                .center, middle: true)
            let remove = button(.forget(url), .at(x + 23, y - 27, 20, 20), "Remove from shelf")
            if remove || active {
                Paint.pill(.at(x + 23, y - 27, 15, 15), remove ? .quiet : .line)
                Paint.symbol("xmark", x + 23, y - 27, 7, .white, .bold)
            }
        }
    }
}
