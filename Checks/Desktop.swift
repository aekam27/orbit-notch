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
        click(.page)
        precondition(orbit.ui.shelfOpen)
        let sample = try! FileDrop.deliver(to: view)
        defer { try? FileManager.default.removeItem(at: sample) }
        wait(0.06)
        click(.forget(sample))
        precondition(orbit.ui.shelf.urls.isEmpty)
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
            for _ in 0..<3 {
                var paused = activity
                paused.playing = false
                orbit.applyPlayer(paused)
                let phase = orbit.ui.rotation(Date())
                wait(0.06)
                precondition(view.face == .scope && panel.frame == priorFrame && !view.transitioning)
                precondition(
                    orbit.ui.history.hasSignal && orbit.ui.timeline?.playing == false && orbit.ui.scopeMode
                        && orbit.ui.rotation(Date()) == phase)
                orbit.applyPlayer(activity)
                wait(0.06)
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
        orbit.lightningEffect = { _, connected in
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
            orbit.lightningEffect = { _, incoming in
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
            orbit.lightningEffect = nil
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
            orbit.batteryChanged(Battery(level: 40, present: true))
            wait(0.4)
            check(.flash(.reserve(40)))
            orbit.flash(.task(true), seconds: 0.35)
            check(.flash(.reserve(40)))
            location = over
            click(.energyPage)
            wait(0.37)
            check(.open)
            precondition(orbit.ui.page == .energy && orbit.ui.hits.contains { $0.action == .batteryToggle })
            orbit.batteryChanged(Battery(level: 40, present: true))
            orbit.batteryChanged(Battery(level: 29, present: true))
            precondition(view.face == .open)
            location = away
            orbit.fold(manual: true)
            wait(0.38)
            check(.flash(.reserve(29)))
            orbit.batteryChanged(Battery(level: 29, plugged: true, charging: true, present: true))
            wait(0.35)
            if Option.charging.enabled { check(.flash(.power)) }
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
        func emit(_ value: String) {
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
        stream.stop()
        print("Observed test events", observed)
        fflush(stdout)
        precondition(observed == [.working, .done, .working, .stopped])
        precondition(Accessories.glyph("AirPods Pro", 0) == "airpodspro")
        precondition(Accessories.glyph("Keyboard", 0) == "keyboard")
        print("Local Codex activity and accessory checks passed.")

        if CommandLine.arguments.contains("--lightning"), !orbit.ui.reducedMotion {
            let effect = orbit.effects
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
        panel.shutDown()
        print("Desktop checks passed.")
    }
}
