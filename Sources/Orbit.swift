import AppKit

/// Main-thread coordinator. System events update the model, desired chooses the visible face,
/// and refresh reconciles presentation, metering and the optional track clock.
final class Orbit: NSObject {
    let ui: Interface
    let panel: NotchPanel
    let surface: Surface
    let audio: AudioMonitor
    private let meter = MusicMeter()
    private let song = SongClock()
    private let monitoring: Bool
    var commitSeek: (SongPosition) -> Void = { _ in }
    var commitVolume: (CGFloat) -> Void = { _ in }
    private let displays = DisplayMonitor()
    private var desktop = DesktopArrival()
    private var arrival: DispatchWorkItem?
    private var lockCheck: Timer?
    private var lastOpening = -Double.infinity
    private let spaces = SpaceObserver()
    private(set) var fullScreen = false
    private let edge = EdgeHover()
    private var edgeInside: Bool {
        let n = ui.notch
        let cursor = pointerLocation()
        return abs(cursor.x - n.center) <= n.cutout * 0.5 + 9 && cursor.y >= n.top - n.depth - 4
            && cursor.y <= n.top
    }
    // The camera hover strip includes the topmost screen coordinate. CGRect
    // contains excludes maxY, which made a pointer at the top reopen the
    // player repeatedly after the auto-collapse timer decided it had left.
    private var pointerInsidePanel: Bool {
        let box = panel.frame
        let p = pointerLocation()
        return (box.minX...box.maxX).contains(p.x) && (box.minY...box.maxY).contains(p.y)
    }
    var screenEffect: ((DisplayCue) -> Bool)?
    var pointerLocation: () -> Point = { NSEvent.mouseLocation }
    private let power = PowerMonitor()
    private let magSafe = MagSafeMonitor()
    private var ports = ChargingPorts()
    let effects = ScreenOverlay()

    var chargingEffect: ((ChargingPort, Bool) -> TimeInterval?)?
    private var powerCard: DispatchWorkItem?

    private var pendingBattery = false
    private(set) var isOpen = false
    private var showingMenu = false
    private var pauseGrace: DispatchWorkItem?
    private let presentation: PanelPresentation
    var drawingFrames: Bool { presentation.drawingFrames }
    private var suppressHover = false
    private var closeAfter = Date.distantPast
    private var event: Flash?
    private var expiration: DispatchWorkItem?
    private var noticeEnd: DispatchWorkItem?
    private var hoverWork: DispatchWorkItem?
    private var pointer: Timer?

    private let accessories = Accessories()
    private let tasks = TaskSignals()
    private var previewJobs = [DispatchWorkItem]()
    private var previewing = false

    // MARK: - External activity
    func observeActivities() {
        observeDisplays()
        accessories.signal = { [weak self] name, icon, connected in
            guard let self, Option.bluetooth.enabled else { return }
            self.flash(.link(name, icon, connected), seconds: 2.9)
        }
        tasks.status = { [weak self] status in self?.taskChanged(status) }
        if Option.codex.enabled { tasks.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            if Option.bluetooth.enabled { self?.accessories.start() }
        }
    }

    func taskChanged(_ status: TaskSignals.Event) {
        guard Option.codex.enabled else { return }
        ui.coding = status == .working
        if status == .working {
            if !previewing, case .task = event {
                clearFlash()
                showPendingBattery()
            }
            if !isOpen && event == nil && desired != .coding {
                flash(.previewWork, seconds: 1.75)
            } else {
                refresh()
            }
        } else {
            flash(.task(status == .done), seconds: 2.55)
        }
    }

    // MARK: - Preview scheduling
    enum Demo: Equatable {
        case notch(Flash)
        case screen(DisplayCue)
    }
    static let scenes: [(String, Demo, Double)] =
        [
            ("Now Playing", .notch(.previewTrack), 3.3),
            ("Charger In", .notch(.previewPower(true)), 2.45),
            ("Charger Out", .notch(.previewPower(false)), 2.45),
            ("Bluetooth Connected", .notch(.link("AirPods Pro", "airpodspro", true)), 2.55),
            ("Bluetooth Disconnected", .notch(.link("AirPods Pro", "airpodspro", false)), 2.35),
            ("Codex Working", .notch(.previewWork), 2.7),
            ("Codex Done", .notch(.task(true)), 2.15),
            ("Battery Alert", .notch(.reserve(20)), 3.6),
            ("Audio Output", .notch(.output("Studio Display")), 2.4),
        ] + DisplayCue.allCases.map { ($0.title, Demo.screen($0), $0.duration + 0.42) }

    func playPreview(index: Int) {
        let all = Self.scenes
        guard !desktop.blocked else { return }
        let list: [(String, Demo, Double)]
        switch index {
        case -2:
            list = all.filter {
                if case .notch(.previewPower) = $0.1 { return true }
                return false
            }
        case -1: list = all
        default:
            guard all.indices.contains(index) else { return }
            list = [all[index]]
        }
        stopPreview()
        if case .reserve = event { pendingBattery = true }
        previewing = true
        if isOpen { fold(manual: true) }
        clearFlash()
        powerCard?.cancel()
        powerCard = nil
        refresh()
        var delay = 0.0
        for (_, sample, duration) in list {
            let job = DispatchWorkItem { [weak self] in
                guard let self, self.previewing else { return }
                switch sample {
                case .notch(.previewPower(let connected)):
                    self.presentPower(.init(port: self.ports.selected, connected: connected), preview: true)
                case .notch(let flash):
                    self.event = flash
                    self.ui.activityStart = Date()
                    self.refresh()
                case .screen(let cue):
                    self.event = nil
                    self.refresh()
                    self.playDisplay(cue)
                }
            }
            previewJobs.append(job)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
            delay += duration
        }
        let end = DispatchWorkItem { [weak self] in
            self?.stopPreview()
            self?.refresh()
            self?.showPendingBattery()
        }
        previewJobs.append(end)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: end)
    }

    private func stopPreview() {
        guard previewing else { return }
        previewing = false
        powerCard?.cancel()
        powerCard = nil
        effects.stop()
        for job in previewJobs { job.cancel() }
        previewJobs.removeAll()
        event = nil
    }

    // MARK: - Setup and teardown
    init(notch: Notch, monitor: Bool = true) {
        monitoring = monitor
        audio = AudioMonitor(monitor: monitor)
        ui = Interface(notch)
        ui.power = .read()
        _ = ui.batterySteps.sample(ui.power)
        if ui.power.present {
            ports.observe(
                plugged: ui.power.plugged,
                ports: monitor ? ChargingPorts.snapshot(expectAC: ui.power.plugged) : [:])
        }
        ui.audio = audio.level
        ui.player = audio.player
        ui.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let frame = notch.frame(for: Face.idle.size(notch))
        panel = NotchPanel(rect: frame)
        surface = Surface(ui, frame: Box(origin: .zero, size: frame.size))
        presentation = PanelPresentation(panel: panel, surface: surface)
        super.init()
        presentation.collapsed = { [weak self] in
            guard let self, !self.pointerInsidePanel else { return }
            self.suppressHover = false
        }
        surface.orbit = self
        if monitor {
            song.update = { [weak self] reading in
                self?.ui.timeline = reading
                self?.surface.needsDisplay = true
            }
            song.problem = { [weak self] text in self?.message(text) }
            commitSeek = { [weak self] target in self?.song.commit(target) }
            commitVolume = { [weak self] value in self?.audio.setVolume(value) }
        }
        panel.contentView = surface
        syncAppearance()
        if monitor {
            for name in [
                Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange,
            ] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(calendarChanged), name: name, object: nil)
            }
        }
        if monitor {
            power.changed = { [weak self] next in self?.batteryChanged(next) }
            magSafe.changed = { [weak self] in self?.batteryChanged(.read()) }
            syncMagSafe()
        }
        audio.volumeChanged = { [weak self] value in
            guard let self else { return }
            self.applyOutput(value)
        }
        audio.playerChanged = { [weak self] value in
            self?.applyPlayer(value)
        }
        surface.samplePlayback = { [weak meter] in meter?.displayFrame() }
        meter.changed = { [weak self] bands in self?.surface.showLevels(bands) }
        meter.sampled = { [weak self] bands, time in
            guard let self else { return }
            self.ui.history.push(bands, at: time)
            if self.ui.awaitingLevels {
                self.ui.awaitingLevels = false
                self.ui.bands = bands
                self.surface.syncOrnament()
                self.surface.needsDisplay = true
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            center.addObserver(self, selector: #selector(sleepMeter), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(wakeMeter), name: name, object: nil)
        }
        center.addObserver(
            self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(screenChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        if monitor {
            screenEffect = { [weak self] cue in
                guard let self else { return false }
                return self.effects.play(cue, notch: self.ui.notch)
            }
            effects.didFinish = { [weak self] in self?.scheduleArrival() }
            chargingEffect = { [weak self] port, connected in
                guard let self else { return nil }
                return self.effects.play(port, notch: self.ui.notch, connected: connected)
            }
            spaces.changed = { [weak self] flag in self?.setFullScreen(flag) }
            center.addObserver(
                self, selector: #selector(focusChanged), name: NSWorkspace.didActivateApplicationNotification,
                object: nil)
            checkSpace()
        }
        refresh(animated: false)
    }
    deinit {
        arrival?.cancel()
        lockCheck?.invalidate()
        edge.stop()
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        pointer?.invalidate()
    }
    func show(expanded: Bool = true) {
        if !monitoring { presentation.normalAlpha = panel.alphaValue }
        panel.reveal()
        if expanded && !fullScreen { expand(grace: 3) }
    }
    @objc private func sleepMeter() {
        desktop.sleep()
        audio.setBlocked(true)
        stopLockCheck()
        pauseDisplayFeedback()
        song.follow(nil)
        meter.follow(nil)
    }
    @objc private func wakeMeter() {
        desktop.wake()
        updateDay(LocalDay())
        if monitoring && (desktop.locked || Self.lockedSession == true) { leftDesktop() }
        audio.setBlocked(desktop.blocked)
        screenChanged()
        scheduleCloseCheck()
        showPendingBattery()
    }
    @objc private func spaceChanged() {
        // The cutout is part of the display, so a desktop swap doesn't require a
        // layout reset, an order-front operation or a fresh music subscription.
        panel.checkAttachment()
        checkSpace()
    }
    @objc private func screenChanged() {
        ui.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        syncDisplayMonitor()
        syncAppearance()
        guard let current = Notch.current else {
            effects.stop()
            meter.follow(nil)
            panel.orderOut(nil)
            return
        }
        if current != ui.notch || ui.reducedMotion { effects.stop() }
        ui.notch = current
        checkSpace()
        // A display reconfiguration must not replace a simulated player or
        // battery with the host's state in the offline desktop checks.
        if monitoring {
            batteryChanged(.read())
            audio.refreshPlaying()
        }
        refresh(animated: false)
        panel.reveal()
    }
    // MARK: - Power transitions and deferred alerts
    private func syncMagSafe() {
        let enabled =
            monitoring && !desktop.blocked && ui.power.present && ui.power.plugged && Option.charging.enabled
        magSafe.follow(enabled)
    }

    private func presentPower(_ change: ChargingPorts.Change, preview: Bool = false) {
        powerCard?.cancel()
        powerCard = nil
        if event?.powerDetails == true {
            clearFlash()
            refresh(animated: false)
        }
        let port = change.port
        let connected = change.connected
        let delay =
            desktop.blocked || ui.reducedMotion || port == .disabled ? nil : chargingEffect?(port, connected)
        let reveal: () -> Void = { [weak self] in
            guard let self else { return }
            self.powerCard = nil
            guard !self.desktop.blocked, self.previewing == preview else { return }
            if preview {
                self.event = .previewPower(connected)
                self.ui.activityStart = Date()
                self.refresh()
            } else if self.ui.power.plugged == (change.magSafeOnly || connected) && Option.charging.enabled {
                self.flash(change.magSafeOnly ? .magSafe(connected) : .power, seconds: 2.4)
            }
        }
        if let delay, delay > 0 {
            let card = DispatchWorkItem(block: reveal)
            powerCard = card
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: card)
        } else {
            reveal()
        }
    }

    private func cancelBatteryAlerts() {
        pendingBattery = false
        if case .reserve = event, !previewing {
            clearFlash()
            refresh()
        }
    }

    func batteryChanged(_ next: Battery, snapshot: ChargingPorts.Snapshot? = nil) {
        let before = ui.power
        ui.power = next
        syncMagSafe()
        if !next.present {
            powerCard?.cancel()
            powerCard = nil
            if !previewing && event?.powerDetails == true { clearFlash() }
            refresh()
            return
        }
        // Identical battery readings can hide a change at the MagSafe connector.
        let samplePorts = monitoring && (next.plugged || before.plugged || !before.present)
        let readings = snapshot ?? (samplePorts ? ChargingPorts.snapshot(expectAC: next.plugged) : [:])
        let change = ports.observe(plugged: next.plugged, ports: readings)
        guard before != next || change != nil else { return }
        let crossed = ui.batterySteps.sample(next)
        if next.plugged || next.charging || next.level > 40 || !Option.batterySteps.enabled {
            cancelBatteryAlerts()
        } else if crossed != nil {
            // A jump across another threshold supersedes the earlier card.
            if case .reserve = event, !previewing { clearFlash() }
            pendingBattery = true
        } else if case .reserve(let level) = event, !previewing, level != next.level {
            // Keep the original expiry for ordinary percentage changes.
            event = .reserve(next.level)
            refresh()
        }
        if Option.charging.enabled && !desktop.blocked {
            if let change {
                stopPreview()
                presentPower(change)
            } else if before.present && next.plugged && next.level == 100 && before.level != 100
                && powerCard == nil
            {
                flash(.power, seconds: 2.4)
            }
        }
        showPendingBattery()
        if !before.present { refresh() }
        surface.needsDisplay = true
    }
    private func showPendingBattery() {
        guard pendingBattery, !desktop.blocked, !isOpen, !showingMenu, !previewing,
            event == nil, powerCard == nil, ui.power.present, !ui.power.plugged
        else { return }
        pendingBattery = false
        guard Option.batterySteps.enabled && ui.power.level <= 40 else { return }
        flash(.reserve(ui.power.level), seconds: ui.power.level <= 20 ? 6 : 4.3)
    }

    // MARK: - Player and face selection
    @objc private func calendarChanged() {
        DispatchQueue.main.async { [weak self] in self?.updateDay(LocalDay()) }
    }

    func syncAppearance() {
        effects.landscape = ui.landscape
        if monitoring && !ui.reducedMotion && ui.landscape == .classic { Prism.warmUp() }
    }

    func updateDay(_ day: LocalDay) {
        guard ui.day != day else { return }
        ui.day = day
        syncAppearance()
        ui.sceneStart = Date()
        refresh()
    }

    func applyOutput(_ value: SoundLevel) {
        let old = ui.audio.device
        ui.audio = value
        if isOpen { surface.needsDisplay = true }
        guard !isOpen, Option.output.enabled, value.device != old,
            old != "Sound Output", value.device != "Sound Output",
            let label = DisplayText.clean(value.device)
        else { return }
        flash(.output(label), seconds: 2.4)
    }

    func applyPlayer(_ value: Player?) {
        let wasPlaying = ui.player?.music == true && ui.player?.playing == true
        if value?.music != true || value?.playing == true {
            pauseGrace?.cancel()
            pauseGrace = nil
        } else if wasPlaying && !isOpen && surface.face == .playing {
            // Keep the compact sleeve in place during a quick double toggle.
            let release = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pauseGrace = nil
                self.refresh()
            }
            pauseGrace = release
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.72, execute: release)
        }
        ui.player = value
        refresh()
    }

    private var desired: Face {
        if isOpen {
            if ui.page == .media && ui.scopeMode && ui.canVisualize { return .scope }
            if ui.page == .media && (ui.player?.cover != nil || ui.player?.music == true) { return .record }
            return .open
        }
        // Full-screen suppresses persistent content only. An alert borrows
        // the cutout until expiry, without opening the dashboard underneath.
        if let event, !desktop.blocked { return .flash(event) }
        if fullScreen { return .hidden }
        if (ui.musicVisible || (pauseGrace != nil && Option.audio.enabled)) && ui.player?.music == true {
            return .playing
        }
        if ui.musicVisible { return .playing }
        if ui.coding { return .coding }
        if !ui.shelf.urls.isEmpty { return .shelf }
        return Option.idle.enabled && ui.power.present ? .idle : .hidden
    }

    func refresh(animated: Bool = true) {
        let target = desired
        switch target {
        case .record, .scope: meter.setCadence(.expanded)
        case .playing: meter.setCadence(.compact)
        default: meter.setCadence(.hidden)
        }
        syncMeter()
        if monitoring {
            if !desktop.blocked && (target == .record || target == .scope), let p = ui.player, p.music {
                song.follow(
                    [p.title ?? "", p.artist ?? "", p.album ?? ""].joined(separator: "\u{1F}"), playing: p.playing)
            } else {
                song.follow(nil)
            }
        }
        presentation.show(target, animated: animated, fullScreen: fullScreen, blocked: desktop.blocked)
        power.setDetailsVisible(isOpen && ui.page == .energy && !desktop.blocked)
        scheduleArrival()
    }

    func syncMeter(force: Bool = false) {
        ui.awaitingLevels = false
        let canMeter =
            ui.player?.music == true && Option.audio.enabled && Option.liveWaves.enabled && !ui.reducedMotion
        if !canMeter {
            if ui.bands != nil || ui.scopeMode || ui.pausedBands != nil || ui.history.hasSignal {
                ui.clearHistory()
                ui.scopeMode = false
            }
            ui.bands = nil
            meter.follow(nil)
        } else if desktop.blocked {
            meter.follow(nil)
            ui.bands = nil
        } else if !ui.musicVisible {
            ui.bands = nil
            meter.pause()
        } else {
            meter.follow(audio.musicRoute, force: force)
            ui.bands = meter.bands
            if monitoring && !meter.hasReading {
                // Keep a real same-song snapshot through route churn. On a
                // cold start use a note until the first measurement arrives.
                if let last = ui.pausedBands, last != MusicBands() {
                    ui.bands = last
                } else {
                    ui.awaitingLevels = true
                }
            }
        }
    }

    // MARK: - Temporary notifications
    private func clearFlash() {
        expiration?.cancel()
        expiration = nil
        event = nil
    }

    func flash(_ value: Flash, seconds: Double) {
        if desktop.blocked || previewing { return }
        if case .reserve = event, !value.powerChange { return }
        if case .output = value, event?.powerDetails == true { return }
        if let current = event, current.tall && (value == .task(true) || value == .task(false)) { return }
        expiration?.cancel()
        ui.activityStart = Date()
        event = value
        refresh()
        let work = DispatchWorkItem { [weak self] in
            self?.event = nil
            self?.showPendingBattery()
            self?.refresh()
        }
        expiration = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    func message(_ text: String) {
        guard isOpen else {
            flash(.notice(text), seconds: 2.7)
            return
        }
        noticeEnd?.cancel()
        ui.pressed = nil
        ui.cancelSeek()
        ui.hovered = nil
        surface.toolTip = nil
        ui.banner = text
        surface.needsDisplay = true
        closeAfter = Date().addingTimeInterval(1.4)
        let work = DispatchWorkItem { [weak self] in
            self?.ui.banner = nil
            self?.surface.needsDisplay = true
        }
        noticeEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }
    // MARK: - Hover and collapse
    private var canHover: Bool {
        !desktop.blocked && !previewing && !showingMenu && !isOpen && !suppressHover
            && event?.powerDetails != true
    }

    func entered() {
        if fullScreen {
            // Events hitting a visible alert go to Orbit's own tracking area.
            edgePointerMoved()
            return
        }
        guard canHover, hoverWork == nil, Option.hover.enabled else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverWork = nil
            if self.canHover && Option.hover.enabled && self.pointerInsidePanel {
                self.expand(shelf: self.surface.face == .shelf)
            }
        }
        hoverWork = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: job)
    }
    func exited() {
        if edgeInside && pointerInsidePanel { return }
        hoverWork?.cancel()
        hoverWork = nil
        suppressHover = false
        if isOpen { scheduleCloseCheck() }
    }

    // Exit events set the close deadline directly. While open, a low frequency
    // check handles missed exits at the exact screen edge and during drags.
    // The interval is the existing grace period, never an animation clock.
    private func scheduleCloseCheck() {
        guard isOpen, !desktop.blocked else { return }
        let grace: TimeInterval = fullScreen ? 0.17 : 0.24
        let deadline = max(closeAfter, Date().addingTimeInterval(grace))
        if let pointer, pointer.isValid {
            pointer.fireDate = deadline
            return
        }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.pointer = nil
            guard self.isOpen, !self.desktop.blocked else { return }
            if self.pointerInsidePanel || self.showingMenu || self.ui.receiving || self.ui.pressed != nil
                || self.closeAfter > Date()
            {
                self.scheduleCloseCheck()
            } else {
                self.fold()
            }
        }
        timer.tolerance = 0.01
        pointer = timer
        RunLoop.main.add(timer, forMode: .default)
    }

    func expand(shelf: Bool = false, grace: Double = 0.33, page: Section? = nil) {
        stopPreview()
        hoverWork?.cancel()
        hoverWork = nil
        suppressHover = false
        ui.page = page ?? (shelf ? .files : ui.preferredPage)
        if ui.page == .today { ui.sceneStart = Date() }
        isOpen = true
        edge.stop()
        closeAfter = Date().addingTimeInterval(fullScreen ? 0.24 : grace)
        refresh()
        scheduleCloseCheck()
    }
    func fold(manual: Bool = false) {
        pointer?.invalidate()
        pointer = nil
        edge.stop()
        suppressHover = manual
        ui.page = ui.preferredPage
        ui.banner = nil
        isOpen = false
        armEdge()
        showPendingBattery()
        refresh()
    }
    private func switchPage(_ page: Section) {
        ui.page = page
        if page == .today { ui.sceneStart = Date() }
        if page == .energy { closeAfter = Date().addingTimeInterval(2) }
        ui.pressed = nil
        ui.cancelSeek()
        ui.hovered = nil
        surface.toolTip = nil
        ui.banner = nil
        refresh()
    }

    // MARK: - User actions
    func act(_ action: Action) {
        switch action {
        case .expand: expand(shelf: surface.face == .shelf, grace: 2)
        case .fold: fold(manual: true)
        case .page: switchPage(.files)
        case .todayPage: switchPage(.today)
        case .audioPage:
            if isOpen {
                switchPage(.media)
            } else {
                if case .output = event { clearFlash() }
                expand(grace: 2, page: .media)
            }
        case .energyPage:
            ui.energyStart = Date()
            if isOpen {
                switchPage(ui.page == .energy ? ui.preferredPage : .energy)
            } else {
                if event?.powerDetails == true {
                    clearFlash()
                }
                expand(grace: 1.5, page: .energy)
            }
        case .batteryToggle:
            togglePreference(.batterySteps)
        case .visualizer:
            guard ui.canVisualize else { return }
            ui.scopeStart = Date()
            ui.scopeMode = !isOpen || !ui.scopeMode
            if isOpen { switchPage(.media) } else { expand(grace: 1.5, page: .media) }
        case .seek: break
        case .options: options()
        case .appearance: appearanceMenu()
        case .mute: audio.toggleMute()
        case .volume: break
        case .clear:
            ui.shelf.clear()
            refresh()
        case .forget(let url):
            ui.shelf.forget(url)
            refresh()
        case .file(let url):
            if ui.shelf.urls.contains(url), FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                fold(manual: true)
            } else {
                message("File moved or unavailable")
            }
        case .player: openPlayer()
        case .next, .previous, .play:
            guard let player = ui.player else {
                openPlayer()
                return
            }
            let command: Transport = action == .play ? .toggle : (action == .next ? .next : .previous)
            command.perform(player) { [weak self] detail in
                if detail == "Media keys" { self?.mediaHelp() } else { self?.message(detail) }
            }
        }
    }
    private func openPlayer() {
        let id = ui.player?.id ?? MusicIdentity.identifier
        if let running = MusicIdentity.runningPlayer(id) {
            running.activate()
            fold(manual: true)
            return
        }
        // Only the built-in Music application may be started by Orbit. For other players,
        // a stale player selection cannot launch a newly registered handler for that bundle ID.
        guard id == MusicIdentity.identifier,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else {
            message("Open a media player first")
            return
        }
        // Validating a closed application can touch its resources on disk.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let trusted = MusicIdentity.verifiedApplication(at: url)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.desktop.blocked else { return }
                guard trusted else {
                    self.message("Music unavailable")
                    return
                }
                NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] app, _ in
                    self?.musicLaunchCompleted(app)
                }
            }
        }
        fold(manual: true)
    }

    // Launch Services can deliver its completion on a worker queue. Both the
    // trusted application cache and the panel must only be touched on main.
    func musicLaunchCompleted(_ app: NSRunningApplication?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.desktop.blocked, self.ui.player == nil else { return }
            guard let app, app == MusicIdentity.current else {
                self.message("Music unavailable")
                return
            }
            self.audio.musicOpened(app)
        }
    }
}

// MARK: - Settings and menu lifecycle
extension Orbit {
    var bluetoothDenied: Bool { accessories.denied }
    var meterState: MusicMeter.State { meter.state }

    func popup(_ menu: NSMenu) {
        guard !showingMenu else { return }
        showingMenu = true
        edge.stop()
        hoverWork?.cancel()
        hoverWork = nil
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        showingMenu = false
        armEdge()
        scheduleArrival()
        showPendingBattery()
        ui.hovered = nil
        surface.needsDisplay = true
        closeAfter = Date().addingTimeInterval(0.45)
    }

    func togglePreference(_ pref: Option) {
        pref.enabled.toggle()
        switch pref {
        case .artwork, .audio: audio.syncArtwork(changed: true)
        case .charging:
            syncMagSafe()
            if pref.enabled && monitoring { ports.observe(plugged: ui.power.plugged) }
            if !pref.enabled {
                powerCard?.cancel()
                powerCard = nil
                if event?.powerChange == true { clearFlash() }
                showPendingBattery()
                if effects.cue == nil { effects.stop() }
            }
        case .lidMotion, .greetings:
            syncDisplayMonitor()
            if !pref.enabled { effects.stop() }
        case .batterySteps: if !pref.enabled { cancelBatteryAlerts() }
        case .output:
            if !pref.enabled, case .output = event { clearFlash() }
        case .bluetooth:
            if pref.enabled {
                accessories.start()
            } else {
                accessories.stop()
                if !previewing, case .link = event { clearFlash() }
            }
        case .codex:
            if pref.enabled {
                tasks.start()
            } else {
                tasks.stop()
                ui.coding = false
                if !previewing {
                    if case .task = event { clearFlash() }
                    if event == .previewWork { clearFlash() }
                }
            }
        default: break
        }
        showPendingBattery()
        refresh()
    }
}

// MARK: - Lid, wake and session state
extension Orbit {
    private func observeDisplays() {
        guard monitoring else { return }
        displays.opened = { [weak self] in self?.lidOpened() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(leftDesktop), name: NSWorkspace.sessionDidResignActiveNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(enteredDesktop), name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil)
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(
            self, selector: #selector(leftDesktop), name: .init("com.apple.screenIsLocked"), object: nil,
            suspensionBehavior: .deliverImmediately)
        distributed.addObserver(
            self, selector: #selector(enteredDesktop), name: .init("com.apple.screenIsUnlocked"), object: nil,
            suspensionBehavior: .deliverImmediately)
        // The login item can launch before the desktop is unlocked.
        desktop.launch()
        if Self.lockedSession == true {
            leftDesktop()
            return
        }
        syncDisplayMonitor()
        scheduleArrival(after: 0.72)
    }

    private func syncDisplayMonitor() {
        guard monitoring, !desktop.blocked, !ui.reducedMotion, let id = DisplayMonitor.builtIn else {
            displays.follow(nil)
            return
        }
        displays.follow(Option.lidMotion.enabled ? id : nil)
    }

    @discardableResult
    private func playDisplay(_ cue: DisplayCue) -> Bool {
        guard !desktop.blocked, !showingMenu, !ui.reducedMotion else { return false }
        return screenEffect?(cue) ?? false
    }
    func lidOpened() {
        let now = ProcessInfo.processInfo.systemUptime
        guard Option.lidMotion.enabled, !previewing, desktop.pending == nil, effects.panel == nil,
            now - lastOpening >= 2.3, playDisplay(.lidUp)
        else { return }
        lastOpening = now
    }

    private func pauseDisplayFeedback() {
        power.setDetailsVisible(false)
        magSafe.follow(false)
        ports.forgetContact()
        // A mouse-up or drag-exit can be lost while the screen is asleep.
        ui.pressed = nil
        ui.receiving = false
        ui.hovered = nil
        ui.cancelSeek()
        surface.toolTip = nil
        hoverWork?.cancel()
        hoverWork = nil
        arrival?.cancel()
        arrival = nil
        displays.follow(nil)
        pointer?.invalidate()
        pointer = nil
        powerCard?.cancel()
        powerCard = nil
        stopPreview()
        if case .reserve = event { pendingBattery = true }
        if event?.powerDetails == true { clearFlash() }
        effects.stop()
        spaces.stop()
        edge.stop()
        presentation.pause()
    }
    // A launch can happen after the lock notification. A lock check runs only
    // while the display is awake and the desktop is behind the lock screen.
    private static var lockedSession: Bool? {
        guard let current = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return current["CGSSessionScreenIsLocked"] as? Bool == true
            || current["kCGSessionOnConsoleKey"] as? Bool == false
    }
    private func stopLockCheck() {
        lockCheck?.invalidate()
        lockCheck = nil
    }
    @objc private func leftDesktop() {
        desktop.lock()
        audio.setBlocked(true)
        song.follow(nil)
        meter.follow(nil)
        pauseDisplayFeedback()
        guard lockCheck == nil, !desktop.asleep else { return }
        let timer = Timer(timeInterval: 1.25, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if Self.lockedSession == false { self.enteredDesktop() }
        }
        timer.tolerance = 0.25
        lockCheck = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    @objc private func enteredDesktop() {
        guard desktop.locked, Self.lockedSession != true else { return }
        stopLockCheck()
        desktop.unlock()
        audio.setBlocked(desktop.blocked)
        checkSpace()
        syncDisplayMonitor()
        if !desktop.blocked {
            updateDay(LocalDay())
            if monitoring { ports.observe(plugged: ui.power.plugged) }
            syncMagSafe()
            refresh(animated: false)
        }
        scheduleCloseCheck()
        showPendingBattery()
    }

    private var canShowArrival: Bool {
        !isOpen && !previewing && !showingMenu && event?.powerDetails != true && effects.panel == nil
    }

    // Retry from refresh(), menu dismissal or overlay completion. There is no
    // polling loop while the user is interacting with the notch.
    private func scheduleArrival(after delay: TimeInterval = 0.37) {
        guard desktop.pending != nil, monitoring, !desktop.blocked, arrival == nil, canShowArrival else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.arrival = nil
            if Self.lockedSession == true {
                self.leftDesktop()
                return
            }
            let available = self.canShowArrival
            guard
                let cue = self.desktop.next(
                    lid: Option.lidMotion.enabled, greet: Option.greetings.enabled,
                    reducedMotion: self.ui.reducedMotion, available: available)
            else { return }

            let now = ProcessInfo.processInfo.systemUptime
            // A hinge event can precede the corresponding wake notification.
            let alreadyShown = cue == .lidUp && now - self.lastOpening < 2.3
            guard alreadyShown || self.playDisplay(cue) else { return }
            self.desktop.didPresent(cue)
            if cue == .lidUp && !alreadyShown { self.lastOpening = now }
        }
        arrival = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }
}

// MARK: - Full-screen and edge hover
extension Orbit {
    @objc private func focusChanged() { checkSpace() }

    private func checkSpace() {
        guard monitoring, !desktop.blocked else { return }
        spaces.update(notch: ui.notch, immediate: true)
        armEdge()
    }

    func setFullScreen(_ on: Bool) {
        guard on != fullScreen else { return }
        if on { presentation.normalAlpha = panel.alphaValue }
        fullScreen = on
        hoverWork?.cancel()
        hoverWork = nil
        edge.stop()
        suppressHover = false
        if on {
            pauseGrace?.cancel()
            pauseGrace = nil
            pointer?.invalidate()
            pointer = nil
            isOpen = false
            ui.pressed = nil
            ui.cancelSeek()
            ui.page = ui.preferredPage
            ui.banner = nil
        }
        syncDisplayMonitor()
        refresh(animated: false)
        armEdge()
        showPendingBattery()
    }

    private func armEdge() {
        guard fullScreen, !desktop.blocked, !isOpen, !showingMenu else {
            edge.stop()
            return
        }
        edge.start { [weak self] in self?.edgePointerMoved() }
        // The pointer can already be inside when switching Spaces.
        edgePointerMoved()
    }

    func edgePointerMoved() {
        guard fullScreen, !isOpen, !showingMenu, !desktop.blocked else { return }
        guard edgeInside else {
            edge.cancelDwell()
            suppressHover = false
            return
        }
        guard canHover else {
            edge.cancelDwell()
            return
        }
        edge.waitForDwell { [weak self] in
            guard let self, self.fullScreen, self.canHover, self.edgeInside else { return }
            self.expand(grace: 0.24)
        }
    }
}
