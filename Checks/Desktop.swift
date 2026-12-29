import AppKit

// Smoke test for a real NSPanel. This only routes mouse events into Orbit's own window.
// It never changes the system volume, posts keystrokes or sends player commands.
@main
struct Desktop {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        if FileDrop.sendIfRequested() { return }
        guard let screen = Notch.current else { fatalError("No attached screen") }
        let orbit = Orbit(notch: screen, monitor: false)
        let panel = orbit.panel
        let view = orbit.surface
        // A locked Mac can validate its own panel, but the lock screen covers it.
        let covered = CommandLine.arguments.contains("--allow-occlusion")
        if covered { panel.alphaValue = 0 }
        let away = NSPoint(x: screen.center, y: screen.top - 300)
        let over = NSPoint(x: screen.center, y: screen.top - 12)
        // Simulate the same pointer changes sent by the system movement monitor.
        var location = away {
            didSet { orbit.edgePointerMoved() }
        }
        orbit.pointerLocation = { location }
        func wait(_ seconds: Double) {
            let until = Date().addingTimeInterval(seconds)
            repeat {
                if let next = app.nextEvent(
                    matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true)
                {
                    app.sendEvent(next)
                }
                app.updateWindows()
            } while Date() < until
            view.displayIfNeeded()
        }
        func click(_ action: Action) {
            guard let box = orbit.ui.hits.first(where: { $0.action == action })?.rect else {
                fatalError("No control for \(action)")
            }
            let cursor = view.convert(box.center, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(
                    with: type, location: cursor, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                panel.sendEvent(event)
            }
            wait(0.09)
        }
        func check(_ expected: Face) {
            let frame = screen.frame(for: expected.size(screen))
            print(
                expected, "expected", frame, "actual", panel.frame, "visible", panel.isVisible,
                "key", panel.isKeyWindow, "unoccluded", panel.occlusionState.contains(.visible), "level",
                panel.level.rawValue, "hits", orbit.ui.hits.count)
            fflush(stdout)
            precondition(view.face == expected && panel.frame.equalTo(frame) && view.bounds.size == frame.size)
            precondition(panel.isVisible && !panel.isKeyWindow)
            if !covered { precondition(panel.occlusionState.contains(.visible)) }
        }
        orbit.show()
        wait(0.48)
        print("Physical display anchor", panel.displayPinned)
        #if ORBIT_PUBLIC_WINDOWS
            precondition(!panel.displayPinned)
            precondition(panel.collectionBehavior.contains([.canJoinAllSpaces, .canJoinAllApplications]))
        #endif
        check(.open)
        click(.todayPage)
        precondition(orbit.ui.hits.contains { $0.action == .appearance })
        let local = orbit.ui.day
        let change = ISO8601DateFormatter().date(from: "2026-12-31T19:00:00Z")!
        orbit.updateDay(LocalDay(change, zone: TimeZone(identifier: "Europe/London")!))
        orbit.updateDay(LocalDay(change, zone: TimeZone(identifier: "Asia/Kolkata")!))
        precondition(orbit.ui.day.heading == "Fri, Jan 1")
        let marker = orbit.ui.sceneStart
        orbit.updateDay(orbit.ui.day)
        precondition(marker == orbit.ui.sceneStart)
        orbit.updateDay(local)
        orbit.expand(grace: 2, page: .today)
        let pinned = orbit.ui.appearance
        orbit.ui.appearance.pinned = .winter
        orbit.expand(grace: 4, page: .today)
        if !orbit.ui.reducedMotion { precondition(orbit.drawingFrames) }
        wait(Landscape.duration + 0.15)
        precondition(!orbit.drawingFrames)
        orbit.ui.appearance.pinned = .classic
        orbit.expand(grace: 2, page: .today)
        precondition(!orbit.drawingFrames)
        orbit.ui.appearance = pinned
        click(.audioPage)
        func slider(_ label: String) -> NSAccessibilityElement {
            let controls = view.accessibilityChildren() as? [NSAccessibilityElement]
            return controls!.first { $0.accessibilityLabel() == label && $0.accessibilityRole() == .slider }!
        }
        let originalAudio = orbit.ui.audio
        var volumes = [CGFloat]()
        orbit.commitVolume = { volumes.append($0) }
        orbit.ui.audio = SoundLevel(value: 0.5, writable: true, outputID: 12)
        orbit.refresh()
        wait(0.08)
        let volume = slider("Volume")
        precondition(volume.accessibilityValueDescription() == "50%")
        precondition(volume.accessibilityPerformIncrement() && volumes.last == 0.55)
        volume.setAccessibilityValue(125)
        volume.setAccessibilityValue(Double.nan)
        precondition(volumes == [0.55, 1])
        orbit.ui.audio.outputID = 23
        precondition(!volume.accessibilityPerformDecrement() && volumes.count == 2)
        orbit.ui.audio = originalAudio
        orbit.refresh()
        wait(0.08)
        click(.todayPage)
        let oldPicture = (view.accessibilityChildren() as? [NSAccessibilityElement])?.first {
            $0.accessibilityLabel()?.contains("Choose appearance") == true
        }
        precondition(oldPicture != nil)
        orbit.message("Check controls")
        wait(0.09)
        precondition(!oldPicture!.accessibilityPerformPress())
        orbit.act(.todayPage)
        wait(0.08)
        print("Today animation settled, Classic stayed still and covered controls refused stale actions")
        click(.page)
        precondition(orbit.ui.shelfOpen)
        let sample = try! FileDrop.deliver(to: view)
        defer { try? FileManager.default.removeItem(at: sample) }
        wait(0.06)
        click(.forget(sample))
        precondition(orbit.ui.shelf.urls.isEmpty)
        let invalid = NSPasteboard.withUniqueName()
        invalid.setString("https://example.invalid/file", forType: .fileURL)
        precondition(!view.receiveFiles(invalid))
        invalid.releaseGlobally()
        precondition(orbit.ui.banner == Shelf.Drop.invalid.rawValue && orbit.ui.shelf.urls.isEmpty)
        wait(0.08)
        click(.audioPage)
        precondition(!orbit.ui.shelfOpen && orbit.ui.page == .media)
        click(.todayPage)
        precondition(orbit.ui.page == .today)
        orbit.fold(manual: true)
        let original = orbit.ui.audio
        let speakers = SoundLevel(device: "Speakers", value: 0.42, muted: false, writable: true, canMute: true)
        let studio = SoundLevel(device: "Studio", value: 0.42, muted: false, writable: true, canMute: true)
        orbit.ui.audio = speakers
        orbit.applyOutput(speakers)
        if Option.output.enabled {
            orbit.applyOutput(studio)
            wait(0.35)
            check(.flash(.output("Studio")))
            click(.audioPage)
            wait(0.35)
            check(.open)
            precondition(orbit.ui.page == .media)
            orbit.applyOutput(speakers)
            orbit.fold(manual: true)
        }
        orbit.flash(.power, seconds: 1)
        orbit.applyOutput(studio)
        orbit.ui.audio = original
        wait(0.36)
        check(.flash(.power))
        wait(1.0)
        if orbit.ui.player?.playing != true { check(Option.idle.enabled ? .idle : .hidden) }
        if Option.codex.enabled {
            orbit.taskChanged(.working)
            orbit.taskChanged(.done)
            wait(0.29)
            check(.flash(.task(true)))
            wait(0.33)
            precondition(!orbit.drawingFrames && view.face == .flash(.task(true)))
            orbit.taskChanged(.working)
            wait(0.29)
            check(.coding)
            orbit.taskChanged(.stopped)
            wait(0.29)
            check(.flash(.task(false)))
            wait(2.62)
        }
        if Option.hover.enabled {
            location = over
            let entry = ProcessInfo.processInfo.systemUptime
            orbit.entered()
            while !view.face.expanded && ProcessInfo.processInfo.systemUptime - entry < 0.5 { wait(0.006) }
            let open = ProcessInfo.processInfo.systemUptime
            while view.transitioning && ProcessInfo.processInfo.systemUptime - entry < 0.75 {
                precondition(
                    abs(panel.frame.midX - screen.center) <= 0.5 && abs(panel.frame.maxY - screen.top) <= 0.5)
                wait(0.006)
            }
            print(
                "Hover to open", Int((open - entry) * 1000), "ms, fully settled",
                Int((ProcessInfo.processInfo.systemUptime - entry) * 1000), "ms")
            check(.open)
            location = away
            click(.fold)
            wait(0.3)
            location = over
            orbit.entered()
            wait(0.6)
            check(.open)
            location = away
            orbit.exited()
            wait(0.85)
            precondition(!view.face.expanded)
        }
        let previousPlayer = orbit.ui.player
        let activity = Player(
            id: "com.apple.Music", name: "Music", icon: nil, title: "Test track", artist: "Test artist",
            playing: true, album: "Test album", cover: Motion.sample)
        orbit.ui.player = activity
        orbit.refresh()
        wait(0.32)
        check(.playing)
        if !orbit.ui.reducedMotion {
            precondition(orbit.ui.composited && view.layer?.sublayers?.last?.sublayers?.count == 6)
        }
        if !orbit.ui.reducedMotion && Option.liveWaves.enabled && Option.audio.enabled {
            let bars = view.layer!.sublayers!.last!.sublayers!
            precondition(orbit.ui.bands != nil && bars.allSatisfy { $0.animation(forKey: "meter") == nil })
            let levels = MusicBands(values: .init(0.17, 0.52, 1, 0.73, 0.38, 0.1, 0, 0))
            view.showLevels(levels)
            wait(0.075)
            for (i, bar) in bars.enumerated() {
                precondition(abs(bar.bounds.height - levels.height(i)) < 0.01 && bar.position.y == 12)
                let visible = bar.presentation()?.bounds.height ?? bar.bounds.height
                precondition(abs(visible - levels.height(i)) < 0.1)
            }
            view.showLevels(.init())
            wait(0.06)
            precondition(bars.allSatisfy { $0.bounds.height == 2.8 })
            print("All six live layers react to measured heights and settle without a loop.")
            location = over
            for i in 0..<LevelHistory.count {
                orbit.ui.history.push(levels, at: Double(i) / LevelHistory.rate)
            }
            orbit.ui.timeline = SongPosition(
                identity: "sample", duration: 200, seconds: 31, sampled: Date(), playing: true)
            var seeks = [Double]()
            orbit.commitSeek = { seeks.append($0.seconds) }
            click(.visualizer)
            wait(0.35)
            check(.scope)
            let priorFrame = panel.frame
            precondition(orbit.drawingFrames)
            for _ in 0..<3 {
                var paused = activity
                paused.playing = false
                orbit.applyPlayer(paused)
                let phase = orbit.ui.rotation(Date())
                wait(0.06)
                precondition(view.face == .scope && panel.frame == priorFrame && !view.transitioning)
                precondition(!orbit.drawingFrames)
                precondition(
                    orbit.ui.history.hasSignal && orbit.ui.timeline?.playing == false && orbit.ui.scopeMode
                        && orbit.ui.rotation(Date()) == phase)
                orbit.applyPlayer(activity)
                wait(0.06)
                precondition(orbit.drawingFrames)
                precondition(view.face == .scope && panel.frame == priorFrame && !view.transitioning)
                precondition(
                    orbit.ui.history.hasSignal && orbit.ui.timeline?.playing == true
                        && orbit.ui.rotation(Date()) > phase)
            }
            print("Three visualizer pause/resume cycles held position, timeline, rotation and wave history")
            let box = orbit.ui.plot
            precondition(box.width > 0)
            func interact(_ type: NSEvent.EventType, _ u: CGFloat) {
                let p = view.convert(Point(x: box.minX + box.width * u, y: box.midY), to: nil)
                let event = NSEvent.mouseEvent(
                    with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                panel.sendEvent(event)
                wait(0.05)
            }
            interact(.leftMouseDown, 0.18)
            precondition(abs(orbit.ui.destination!.seconds - 36) < 1 && seeks.isEmpty)
            orbit.ui.history.push(.init(), at: 12)
            interact(.leftMouseDragged, 0.79)
            precondition(
                abs(orbit.ui.destination!.seconds - 158) < 1 && orbit.ui.frozen?[62] == levels && seeks.isEmpty)
            interact(.leftMouseUp, 0.8)
            precondition(
                orbit.ui.destination == nil && orbit.ui.frozen == nil && orbit.ui.player?.playing == true
                    && seeks.count == 1 && abs(seeks[0] - 160) < 1)
            click(.visualizer)
            wait(0.35)
            NotificationCenter.default.post(
                name: NSApplication.didChangeScreenParametersNotification, object: app)
            wait(0.08)
            precondition(orbit.ui.player?.title == activity.title)
            check(.record)
            let layers = view.subviews.filter { !$0.isHidden }
            precondition(
                layers.count == 2 && !orbit.ui.playerDrawings.isEmpty && !orbit.ui.foregroundDrawings.isEmpty)
            for layer in layers {
                precondition(layer.frame == view.bounds && layer.hitTest(view.bounds.center) == nil)
                precondition(layer.layer?.contents != nil)
            }
            print("Player layers drew at the panel size and passed pointer events to the controls")
            click(.seek)
            precondition(seeks.count == 2 && abs(seeks[1] - 100) < 1)
            let position = slider("Playback position")
            position.setAccessibilityValue(75)
            precondition(seeks.count == 3 && seeks.last == 75)
            orbit.ui.timeline = SongPosition(
                identity: "changed", duration: 180, seconds: 0, sampled: Date(), playing: true)
            precondition(!position.accessibilityPerformIncrement() && seeks.count == 3)
            print("Accessible sliders accepted valid changes and rejected stale devices and tracks")
            let waveButton = Point(x: view.bounds.width - 42, y: max(32, screen.depth) + 25)
            precondition(orbit.ui.hit(waveButton) == .visualizer)
            click(.visualizer)
            wait(0.35)
            check(.scope)
            click(.visualizer)
            wait(0.35)
            check(.record)
            location = away
            orbit.fold(manual: true)
            wait(0.35)
            print("Visualizer, record return, full-duration drag and single release seek passed")
        }
        location = over
        orbit.expand(grace: 1.6)
        wait(0.38)
        check(.record)
        var emitted = [DisplayCue]()
        orbit.screenEffect = {
            emitted.append($0)
            return true
        }
        var flights = [Bool]()
        orbit.chargingEffect = { _, connected in
            flights.append(connected)
            return nil
        }
        let animating = !orbit.ui.reducedMotion && ChargingPort.preference != .disabled
        precondition(!orbit.ui.composited)
        if !orbit.ui.reducedMotion && Option.liveWaves.enabled && Option.audio.enabled {
            let levels = MusicBands(values: .init(0.4, 0.3, 0.8, 0.62, 0.8, 0.2, 0, 0))
            view.showLevels(levels)
            wait(0.06)
            precondition(orbit.ui.bands == levels)
        }
        precondition(orbit.ui.hits.contains { $0.action == .play })
        location = away
        orbit.fold(manual: true)
        wait(0.3)
        check(.playing)
        orbit.flash(.link("Sample headphones", "headphones", true), seconds: 0.55)
        wait(0.32)
        check(.flash(.link("Sample headphones", "headphones", true)))
        wait(0.55)
        check(.playing)
        if !orbit.ui.reducedMotion && Option.liveWaves.enabled && Option.audio.enabled {
            precondition(
                orbit.ui.bands != nil
                    && view.layer?.sublayers?.last?.sublayers?.first?.animation(forKey: "meter") == nil)
        }
        emitted.removeAll()
        precondition(DisplayCue.allCases == [.lidUp, .login])
        check(.playing)
        for cue in DisplayCue.allCases {
            let id = Orbit.scenes.firstIndex { $0.1 == .screen(cue) }!
            orbit.playPreview(index: id)
            wait(0.05)
            if !orbit.ui.reducedMotion { precondition(emitted.last == cue) }
            check(.playing)
        }
        flights.removeAll()
        orbit.playPreview(index: -2)
        wait(0.29)
        check(.flash(.previewPower(true)))
        wait(2.46)
        check(.flash(.previewPower(false)))
        if animating { precondition(flights == [true, false]) }
        print("Both charger previews ran in order")
        orbit.expand(grace: 1)
        orbit.fold(manual: true)
        wait(0.25)
        check(.playing)
        var paused = activity
        paused.playing = false
        orbit.applyPlayer(paused)
        wait(0.1)
        check(.playing)
        orbit.applyPlayer(activity)
        wait(0.16)
        check(.playing)
        print("Quick pause held compact geometry. Screen animation routing passed.")
        let sampleFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        precondition(FullScreen.covers(sampleFrame, sampleFrame))
        precondition(!FullScreen.covers(sampleFrame.insetBy(dx: 0, dy: 32), sampleFrame))
        let spaces: [[String: Any]] = [
            ["Display Identifier": "A", "Current Space": ["type": 0]],
            ["Display Identifier": "B", "Current Space": ["type": 4]],
        ]
        precondition(
            WindowCompatibility.activeKind(spaces, uuid: "b", main: false) == 4
                && WindowCompatibility.activeKind(spaces, uuid: "A", main: true) == 0)
        location = away
        orbit.setFullScreen(true)
        wait(0.04)
        check(.hidden)
        precondition(panel.alphaValue == 0 && panel.ignoresMouseEvents)
        emitted.removeAll()
        orbit.lidOpened()
        wait(0.10)
        check(.hidden)
        if !orbit.ui.reducedMotion && Option.lidMotion.enabled { precondition(emitted == [.lidUp]) }
        orbit.ui.coding = true
        for sample in [Flash.power, .link("Test headphones", "headphones", true), .task(true), .reserve(30)] {
            orbit.flash(sample, seconds: 0.46)
            wait(0.23)
            check(.flash(sample))
            if !covered { precondition(panel.alphaValue > 0.99) }
            if sample == .power {
                orbit.setFullScreen(false)
                orbit.setFullScreen(true)
                check(.flash(sample))
            }
            wait(0.51)
            check(.hidden)
            precondition(panel.ignoresMouseEvents && panel.alphaValue == 0)
        }
        orbit.ui.coding = false
        if animating && Option.charging.enabled {
            orbit.batteryChanged(Battery(level: 68, present: true))
            if view.face == .flash(.power) { wait(2.8) }
            flights.removeAll()
            orbit.chargingEffect = { _, incoming in
                flights.append(incoming)
                return incoming ? 0.84 : 0.29
            }
            orbit.batteryChanged(Battery(level: 68, plugged: true, charging: true, present: true))
            wait(0.12)
            check(.hidden)
            orbit.batteryChanged(Battery(level: 68, plugged: true, charging: false, present: true))
            orbit.batteryChanged(Battery(level: 68, present: true))
            wait(0.12)
            check(.hidden)
            wait(0.53)
            check(.flash(.power))
            precondition(!orbit.ui.power.plugged && flights == [true, false])
            wait(2.45)
            check(.hidden)
            let steady = Battery(level: 68, plugged: true, charging: true, present: true)
            let both: ChargingPorts.Snapshot = [
                .magSafe: .init(connected: true, plugs: 5, supplying: true),
                .right: .init(connected: true, plugs: 3),
            ]
            let usb: ChargingPorts.Snapshot = [
                .magSafe: .init(connected: false, plugs: 6),
                .right: .init(connected: true, plugs: 3, supplying: true),
            ]
            var paths = [ChargingPort]()
            flights.removeAll()
            orbit.chargingEffect = { port, incoming in
                paths.append(port)
                flights.append(incoming)
                return incoming ? 0.84 : 0.29
            }
            orbit.batteryChanged(steady, snapshot: both)
            let accessory: ChargingPorts.Snapshot = [
                .magSafe: .init(connected: false, plugs: 6),
                .right: .init(connected: true, plugs: 3),
            ]
            orbit.batteryChanged(steady, snapshot: accessory)
            precondition(flights == [true])
            orbit.batteryChanged(Battery(level: 68, present: true), snapshot: accessory)
            orbit.batteryChanged(Battery(level: 68, present: true), snapshot: accessory)
            wait(0.58)
            check(.flash(.power))
            precondition(orbit.ui.power.caption == "On battery" && flights == [true, false])
            if ChargingPort.preference == .automatic { precondition(paths == [.magSafe, .magSafe]) }
            print("MagSafe unplug to battery with a USB-C accessory still present passed")
            paths.removeAll()
            flights.removeAll()
            orbit.batteryChanged(steady, snapshot: both)
            orbit.batteryChanged(Battery(), snapshot: [:])
            orbit.batteryChanged(steady, snapshot: usb)
            orbit.batteryChanged(steady, snapshot: usb)
            wait(0.57)
            check(.flash(.magSafe(false)))
            precondition(orbit.ui.power == steady && flights == [true, false])
            if ChargingPort.preference == .automatic { precondition(paths == [.magSafe, .magSafe]) }
            wait(0.4)
            check(.flash(.magSafe(false)))
            orbit.batteryChanged(steady, snapshot: both)
            wait(1.08)
            check(.flash(.magSafe(true)))
            orbit.batteryChanged(steady, snapshot: usb)
            orbit.batteryChanged(Battery(level: 68, present: true), snapshot: [:])
            wait(0.57)
            check(.flash(.power))
            precondition(!orbit.ui.power.plugged && flights == [true, false, true, false, false])
            if ChargingPort.preference == .automatic { precondition(paths.suffix(2) == [.magSafe, .right]) }
            wait(2.45)
            check(.hidden)
            print("MagSafe unplug/replug on steady USB-C power and final USB-C disconnect passed")
            orbit.chargingEffect = nil
            print("Full-screen connect, fast unplug, duplicate filtering, delayed card and hide passed")
        }
        location = over
        wait(0.012)
        location = away
        wait(0.08)
        precondition(!view.face.expanded && panel.ignoresMouseEvents)
        location = over
        let t0 = ProcessInfo.processInfo.systemUptime
        while !view.face.expanded && ProcessInfo.processInfo.systemUptime - t0 < 0.45 { wait(0.005) }
        let ms = Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)
        wait(0.23)
        check(.record)
        precondition(!panel.ignoresMouseEvents)
        // Stay exactly against the display edge for several close intervals.
        location = NSPoint(x: screen.center, y: screen.top)
        let end = ProcessInfo.processInfo.systemUptime + 1.10
        while ProcessInfo.processInfo.systemUptime < end {
            wait(0.01)
            precondition(
                !view.transitioning && view.face == .record
                    && panel.frame == screen.frame(for: Face.record.size(screen)))
        }
        print("No collapse or resize with the pointer held against the top edge")
        location = away
        wait(0.60)
        check(.hidden)
        precondition(panel.alphaValue == 0 && panel.ignoresMouseEvents)
        orbit.setFullScreen(false)
        wait(0.06)
        check(.playing)
        print("Full-screen hover reveal in", ms, "ms, leave and restore passed")
        orbit.ui.player?.playing = false
        orbit.refresh()
        wait(0.31)
        precondition(view.face != .playing && orbit.ui.bands == nil)
        orbit.playPreview(index: 1)
        wait(0.31)
        check(.flash(.previewPower(true)))
        orbit.playPreview(index: 2)
        wait(0.31)
        check(.flash(.previewPower(false)))
        orbit.expand()
        orbit.ui.player = previousPlayer
        orbit.fold(manual: true)
        wait(0.35)
        print("Playback, Bluetooth and power presentation checks passed.")
        if Option.batterySteps.enabled {
            orbit.batteryChanged(Battery(level: 55, present: true))
            if view.face == .flash(.power) { wait(2.8) }
            orbit.batteryChanged(Battery(level: 50, present: true))
            wait(0.1)
            precondition(view.face != .flash(.reserve(50)))
            location = over
            orbit.entered()
            orbit.batteryChanged(Battery(level: 40, present: true, minutesLeft: 64))
            wait(0.4)
            check(.flash(.reserve(40)))
            orbit.flash(.task(true), seconds: 0.35)
            check(.flash(.reserve(40)))
            orbit.batteryChanged(Battery(level: 39, present: true, minutesLeft: 61))
            wait(0.09)
            check(.flash(.reserve(39)))
            click(.energyPage)
            wait(0.37)
            check(.open)
            precondition(orbit.ui.page == .energy && orbit.ui.hits.contains { $0.action == .batteryToggle })
            precondition(orbit.ui.power.detail == "About 1 hr 1 min left")
            precondition(orbit.drawingFrames == !orbit.ui.reducedMotion)
            wait(Motion.reservoirDuration)
            precondition(!orbit.drawingFrames && orbit.ui.page == .energy)
            orbit.batteryChanged(Battery(level: 39, present: true, minutesLeft: 58))
            orbit.refresh()
            precondition(orbit.ui.power.detail == "About 58 min left" && !orbit.drawingFrames)
            print("Battery gauge settled and a new estimate arrived without restarting animation")
            orbit.batteryChanged(Battery(level: 29, present: true, minutesLeft: 39))
            precondition(view.face == .open)
            location = away
            orbit.fold(manual: true)
            wait(0.38)
            check(.flash(.reserve(29)))
            orbit.batteryChanged(Battery(level: 19, present: true, minutesLeft: 25))
            wait(0.09)
            check(.flash(.reserve(19)))
            orbit.batteryChanged(
                Battery(level: 19, plugged: true, charging: true, present: true, minutesToFull: 82))
            wait(0.35)
            if Option.charging.enabled { check(.flash(.power)) }
            precondition(orbit.ui.power.detail == "About 1 hr 22 min to full")
            print("Battery alert priority, details, deferral, skipped level and plug-in cancellation passed")
        }

        let root = TemporaryDirectory.unique()
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let stream = TaskSignals(root: root)
        var observed = [TaskSignals.Event]()
        stream.status = { observed.append($0) }
        stream.start()
        let source = root.appendingPathComponent("rollout-test.jsonl")
        func emit(_ value: String, to source: URL = source) {
            let line =
                "{\"timestamp\":\"2026-01-01T12:00:00Z\",\"ordinal\":15,\"type\":\"event_msg\",\"payload\":{\"type\":\"\(value)\"}}\n"
            if !FileManager.default.fileExists(atPath: source.path) {
                FileManager.default.createFile(atPath: source.path, contents: nil)
            }
            let file = try! FileHandle(forWritingTo: source)
            try! file.seekToEnd()
            try! file.write(contentsOf: Data(line.utf8))
            try! file.close()
            wait(0.7)
        }
        emit("task_started")
        emit("token_count")
        emit("task_complete")
        emit("task_started")
        emit("turn_aborted")
        let second = root.appendingPathComponent("rollout-another.jsonl")
        emit("task_started")
        emit("task_started", to: second)
        try! FileManager.default.removeItem(at: source)
        wait(0.7)
        precondition(observed == [.working, .done, .working, .stopped, .working])
        try! FileManager.default.removeItem(at: second)
        wait(0.7)
        stream.stop()
        print("Observed test events", observed)
        fflush(stdout)
        precondition(observed == [.working, .done, .working, .stopped, .working, .stopped])
        precondition(Accessories.glyph("AirPods Pro", 0) == "airpodspro")
        precondition(Accessories.glyph("Keyboard", 0) == "keyboard")
        precondition(Accessories.glyph("Accessory", 0x0540) == "keyboard")
        precondition(Accessories.glyph("Accessory", 0x0580) == "computermouse")
        precondition(Accessories.glyph("Accessory", 0x0740) != "keyboard")
        print("Local Codex activity and accessory checks passed.")

        if CommandLine.arguments.contains("--lightning"), !orbit.ui.reducedMotion {
            let effect = orbit.effects
            effect.landscape = .classic
            let chosen = CommandLine.arguments.contains("--right") ? ChargingPort.right : .magSafe
            effect.play(chosen, notch: screen)
            guard let transient = effect.panel, let stage = transient.contentView, let layer = stage.layer else {
                fatalError("A built-in screen is required for this test")
            }
            precondition(transient.ignoresMouseEvents && !transient.canBecomeKey && !transient.isKeyWindow)
            precondition(transient.level.rawValue < panel.level.rawValue)
            precondition(stage.isFlipped && stage.hitTest(.zero) == nil)
            let shape = (layer.sublayers!.compactMap { $0 as? CAShapeLayer }).last!
            let tip = shape.convert(shape.path!.currentPoint, to: layer)
            let end = transient.convertPoint(toScreen: stage.convert(tip, to: nil))
            print(
                "Bolt tip", end, "notch", screen.center, screen.top - screen.depth + 2, "panel", transient.frame,
                "anchor", transient.displayPinned)
            fflush(stdout)
            precondition(abs(end.x - screen.center) < 1 && abs(end.y - (screen.top - screen.depth + 2)) < 1)
            wait(0.20)
            let fraction = shape.presentation()!.strokeEnd
            precondition(fraction > 0 && fraction < 1)
            wait(0.29)
            precondition(shape.presentation()!.strokeEnd > 0.96 && shape.presentation()!.opacity > 0.5)
            wait(0.69)
            precondition(effect.panel == nil && !transient.isVisible)
            print("Charging animation, click-through, attachment, motion and teardown passed")
        }
        // These notifications are local to this test process. The real screen stays awake.
        let workspace = NSWorkspace.shared.notificationCenter
        orbit.ui.pressed = .seek
        orbit.ui.receiving = true
        orbit.ui.destination = SongPosition(
            identity: "old", duration: 90, seconds: 30, sampled: Date(), playing: false)
        workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        precondition(orbit.ui.pressed == nil && !orbit.ui.receiving && orbit.ui.destination == nil)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: app)
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        wait(0.28)
        precondition(orbit.ui.day == LocalDay())
        print("Sleep cancels drags and wake restores the current day")

        // Reproduce Launch Services delivering an open result off main. Never
        // launch an app or send a command to a real player during these checks.
        orbit.ui.player = nil
        orbit.expand(grace: 2)
        let other = NSRunningApplication.current
        DispatchQueue.global().async { orbit.musicLaunchCompleted(other) }
        wait(0.24)
        precondition(orbit.ui.player == nil && orbit.ui.banner == "Music unavailable")
        if let music = MusicIdentity.current {
            DispatchQueue.global().async { orbit.musicLaunchCompleted(music) }
            wait(0.24)
            precondition(orbit.ui.player?.music == true && orbit.ui.player?.playing == false)
            orbit.audio.refreshPlaying()
            precondition(orbit.ui.player?.music == true)
        }
        print("Background Music launch completion and player identity checks passed")
        panel.shutDown()
        print("Desktop checks passed.")
    }
}
