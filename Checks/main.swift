import AppKit

let app = NSApplication.shared
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func save(_ name: String, _ w: Int, _ h: Int, _ scale: Int = 2, drawing: () -> Void) {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    let cg = context.cgContext
    cg.translateBy(x: 0, y: CGFloat(h * scale))
    cg.scaleBy(x: CGFloat(scale), y: CGFloat(-scale))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    drawing()
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
}

if CommandLine.arguments.contains("--icon") {
    let folder = dir.appendingPathComponent("Orbit.iconset")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for w in [16, 32, 128, 256, 512] {
        for scale in 1...2 {
            let side = CGFloat(w)
            let file = "Orbit.iconset/icon_\(w)x\(w)" + (scale == 2 ? "@2x" : "")
            save(file, w, w, scale) {
                Paint.mark(Box(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.095, dy: side * 0.095))
            }
        }
    }
    exit(0)
}

SeasonChecks.run()
let now = Date(timeIntervalSinceReferenceDate: 825173.1)
let n = Notch(center: 756, top: 982, cutout: 185, depth: 32)
let ui = Interface(n)
ui.power = Battery(level: 100, plugged: true, charging: false, present: true)
ui.audio = SoundLevel(device: "MacBook Pro Speakers", value: 0.5625, muted: false, writable: true, canMute: true)
func render(_ name: String, _ face: Face, split: Bool) {
    let size = face.size(n)
    let w = 504
    let h = Int(size.height) + 20
    save(name, w, h) {
        Paint.gradient(
            Box(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)), [Ink(hex: 0x8992c4), Ink(hex: 0xbebada)], 26)
        let context = NSGraphicsContext.current!.cgContext
        context.translateBy(x: (CGFloat(w) - size.width) / 2, y: 0)
        ui.draw(in: Box(origin: .zero, size: size), face: face, now: now, separatePlayback: split)
        if split {
            precondition(!ui.playerDrawings.isEmpty)
            Paint.save {
                Interface.path(Box(origin: .zero, size: size), expanded: 1).addClip()
                for element in ui.playerDrawings { element(ui, now) }
                for element in ui.foregroundDrawings { element(ui, now) }
            }
        }
    }
}
func preview(_ name: String, _ face: Face) {
    render(name, face, split: false)
    if face == .record || face == .scope {
        let hits = ui.hits
        render(name + "-layered", face, split: true)
        let normal = try! Data(contentsOf: dir.appendingPathComponent(name + ".png"))
        let layered = try! Data(contentsOf: dir.appendingPathComponent(name + "-layered.png"))
        precondition(normal == layered, "Player drawing passes diverged")
        precondition(ui.hits.map(\.action) == hits.map(\.action) && ui.hits.map(\.rect) == hits.map(\.rect))
    }
}
let samples: [(Landscape, String)] = [
    (.spring, "2027-04-12"), (.summer, "2027-07-09"), (.autumn, "2027-10-05"), (.winter, "2026-12-29"),
    (.newYear, "2027-01-01"), (.valentine, "2027-02-14"), (.holi, "2027-03-22"), (.diwali, "2027-10-29"),
    (.halloween, "2027-10-31"), (.christmas, "2026-12-25"), (.classic, "2026-12-29"),
]
ui.appearance = Appearance()
for (scene, stamp) in samples {
    ui.day = SeasonChecks.date(stamp)
    ui.appearance.pinned = scene == .classic ? .classic : nil
    precondition(ui.landscape == scene)
    let name = "Scene-\(scene.rawValue)"
    ui.sceneStart = .distantPast
    preview(name, .open)
    precondition(ui.hits.filter { $0.action == .appearance }.count == 1)
    for hit in ui.hits { precondition(ui.hit(hit.rect.center) == hit.action) }
    ui.sceneStart = now
    ui.reducedMotion = true
    preview("Still", .open)
    let settled = try! Data(contentsOf: dir.appendingPathComponent(name + ".png"))
    let still = try! Data(contentsOf: dir.appendingPathComponent("Still.png"))
    precondition(settled == still, "Reduce Motion must show the settled scene")
    ui.reducedMotion = false
    if CommandLine.arguments.contains("--frames") && scene != .classic {
        for frame in 0..<38 {
            autoreleasepool {
                ui.sceneStart = now.addingTimeInterval(-Double(frame) * 0.05)
                preview(name + String(format: "-%02d", frame), .open)
            }
        }
    }
}
// A device or output change moves the seasonal artwork without moving its
// hit target. With Reduce Motion even an early redraw must match the last.
ui.appearance.pinned = .winter
for face: Face in [
    .flash(.output("Studio Display")), .flash(.files(2)), .flash(.task(true)),
    .flash(.reserve(20)), .flash(.link("Headphones", "headphones", true)),
] {
    func sample(_ t: Double) -> Data {
        ui.activityStart = now.addingTimeInterval(-t)
        preview("Activity", face)
        return try! Data(contentsOf: dir.appendingPathComponent("Activity.png"))
    }
    ui.reducedMotion = false
    let early = sample(0.21)
    let controls = ui.hits
    precondition(early != sample(1.9))
    precondition(ui.hits.map(\.rect) == controls.map(\.rect) && ui.hits.map(\.action) == controls.map(\.action))
    ui.reducedMotion = true
    precondition(sample(0.21) == sample(1.9))
}
ui.reducedMotion = false
print("Seasonal status cards, stable controls and Reduce Motion passed")
ui.appearance = Appearance()
ui.sceneStart = .distantPast
ui.activityStart = now
preview("Home", .open)
let picturePoint = ui.hits.first { $0.action == .appearance }!.rect.center
precondition(ui.hit(picturePoint) == .appearance)
ui.banner = "Check controls"
preview("Banner", .open)
precondition(ui.hit(picturePoint) == nil && !ui.hits.contains { $0.action == .appearance })
precondition(ui.hits.contains { $0.action == .audioPage })
ui.banner = nil
let builtIn = ui.audio
ui.pressed = .volume
ui.audio.value = 0.7
precondition(ui.pressed == .volume)
ui.audio.outputID = 4
precondition(ui.pressed == nil)
ui.pressed = .mute
ui.audio.canMute = false
precondition(ui.pressed == nil)
ui.audio = SoundLevel()
precondition(ui.audio.icon != "speaker.slash.fill")
ui.audio.muted = true
precondition(ui.audio.icon == "speaker.slash.fill")
ui.audio = builtIn
ui.player = Player(id: "player-one", name: "First", playing: true)
ui.pressed = .next
ui.player?.title = "First song"
precondition(ui.pressed == .next)
ui.player = Player(id: "player-two", name: "Second", playing: true)
precondition(ui.pressed == nil)
ui.player = nil
print("Banner hit testing, volume drag cancellation and external output icons passed")
ui.page = .media
preview("Audio", .open)
ui.page = .today
preview("Idle", .idle)
ui.activityStart = now.addingTimeInterval(-1.02)
preview("Power", .flash(.power))
preview("Plug", .flash(.previewPower(true)))
preview("Unplug", .flash(.previewPower(false)))
ui.power = Battery(level: 76, plugged: true, charging: true, present: true)
preview("MagSafeRemoved", .flash(.magSafe(false)))
preview("MagSafeConnected", .flash(.magSafe(true)))
ui.power = Battery(level: 100, plugged: true, present: true)
for mark in BatterySteps.marks { preview("Alert-\(mark)", .flash(.reserve(mark))) }
ui.page = .energy
ui.energyStart = now.addingTimeInterval(-2)
ui.power = Battery(level: 32, plugged: false, charging: false, present: true, minutesLeft: 109)
preview("Details", .open)
ui.power = Battery(level: 30, present: true, minutesLeft: 41)
preview("Battery30", .open)
ui.energyStart = now.addingTimeInterval(-60)
preview("SettledBattery", .open)
let settled = try! Data(contentsOf: dir.appendingPathComponent("SettledBattery.png"))
precondition(settled == (try! Data(contentsOf: dir.appendingPathComponent("Battery30.png"))))
print("A settled battery gauge does not jump on later repaints")
preview("AlertWithTime", .flash(.reserve(30)))
preview("UnplugWithTime", .flash(.power))
ui.power = Battery(level: 40, plugged: true, charging: true, present: true, minutesToFull: 78)
preview("TimeToFull", .open)
preview("PlugWithTime", .flash(.power))
ui.power = Battery(level: 100, plugged: true, present: true)
preview("Charged", .open)
ui.power = Battery(level: 80, plugged: true, present: true)
preview("ChargePaused", .open)
ui.power = Battery()
preview("NoBattery", .open)
ui.power = Battery(level: 100, plugged: true, charging: false, present: true)
ui.page = .today
preview("Connected", .flash(.link("AirPods Pro", "airpodspro", true)))
preview("Lost", .flash(.link("Wireless Headphones with a Long Name", "headphones", false)))
preview("Codex", .coding)
preview("TaskDone", .flash(.task(true)))
preview("DemoTrack", .flash(.previewTrack))
preview("Files", .flash(.files(2)))
preview("Output", .flash(.output("Studio Display")))
precondition(ui.hits.contains { $0.action == .audioPage })
ui.player = Player(
    id: "com.apple.Music", name: "Music", icon: nil, title: "A very long media title that should fit",
    artist: "Artist name", playing: true)
preview("Live", .open)
ui.page = .media
ui.player?.cover = Motion.sample
ui.player?.title = "Out of the Blue"
ui.player?.artist = "Orbit • Artwork preview"
ui.bands = MusicBands(values: .init(0.86, 0.50, 0.92, 0.72, 0.38, 0.56, 0, 0))
ui.timeline = SongPosition(identity: "test", duration: 234, seconds: 88, sampled: now, playing: true)
preview("Playing", .record)
precondition(!ui.needsReadout(at: now.addingTimeInterval(0.8)))
precondition(ui.needsReadout(at: now.addingTimeInterval(1)))
print("Player text refreshes only when a displayed second changes")
precondition(ui.hit(Point(x: Face.record.size(n).width - 42, y: max(32, n.depth) + 25)) == .visualizer)
var trace = LevelHistory()
let initial = MusicBands(values: .init(repeating: 0.4))
let resumed = MusicBands(values: .init(repeating: 0.8))
trace.push(initial, at: 1)
precondition((0..<LevelHistory.count).allSatisfy { trace.plotted($0) == initial })
trace.suspend()
trace.push(resumed, at: 22)
precondition((0..<LevelHistory.count).allSatisfy { trace.plotted($0).values.min() > 0 })
precondition(trace[LevelHistory.count - 2] == initial && trace[LevelHistory.count - 1] == resumed)
trace.push(.init(), at: 22 + 1 / LevelHistory.rate)
precondition(trace.plotted(LevelHistory.count - 1) == MusicBands())
print("First reading, pause continuity and genuine silence passed")
ui.scopeStart = now.addingTimeInterval(-2)
for i in 0..<LevelHistory.count {
    var frame = MusicBands()
    for j in 0..<6 {
        let t = Double(i) * 0.33 + Double(j) * 0.82
        let a = 0.55 + 0.25 * cos(Double(i) * 0.57)
        frame.values[j] = Float(max(0, min(1, a + 0.2 * sin(t) + 0.2 * sin(5 * t))))
    }
    ui.history.push(frame, at: Double(i) / LevelHistory.rate)
}
precondition(ui.history.hasSignal && ui.history[0] != ui.history[79])
preview("Sleeve", .record)
precondition(ui.hit(ui.plot.center) == .seek)
preview("Visualizer", .scope)
ui.seekPreview(ui.plot.center, begin: true)
precondition(ui.frozen != nil && ui.destination?.seconds == 117)
let edge = Point(x: ui.plot.maxX + 32, y: ui.plot.midY)
ui.seekPreview(edge)
precondition(ui.destination!.seconds > 233.5 && ui.destination!.seconds < 234)
ui.seekPreview(Point(x: ui.plot.minX + ui.plot.width * 0.72, y: ui.plot.midY))
preview("Trace", .scope)
precondition(!ui.needsReadout(at: now.addingTimeInterval(4)))
let cancel = ui.releaseSeek(Point(x: ui.plot.midX, y: ui.plot.midY + 100))
precondition(cancel == nil && ui.destination == nil)
ui.seekPreview(ui.plot.center, begin: true)
ui.timeline = SongPosition(identity: "another", duration: 191, seconds: 0, sampled: now, playing: true)
precondition(ui.releaseSeek(ui.plot.center) == nil)
precondition(!ui.history.hasSignal)
ui.player?.album = "Album one"
ui.history.push(initial, at: 1)
ui.seekPreview(ui.plot.center, begin: true)
precondition(ui.destination != nil && ui.history.hasSignal)
ui.player?.album = "Album two"
precondition(ui.timeline == nil && ui.destination == nil && !ui.history.hasSignal)
print("Track ID and album changes clear the previous song time, drag and waveform")
ui.history.push(MusicBands(), at: 10.0)
precondition(!ui.history.hasSignal && ui.history[2] == MusicBands())
ui.page = .today
preview("Music", .playing)
ui.coding = true
preview("MusicAndCode", .playing)
ui.coding = false
ui.page = .files
preview("Empty", .open)
let files = ["Brief.pdf", "Photos.zip", "Notes.txt", "Picture.png", "Slides.pptx", "Extra.docx"].map {
    dir.appendingPathComponent($0)
}
precondition(ui.shelf.add(files) == 5)
precondition(ui.shelf.add(files) == 0)
precondition(ui.shelf.insert(files.last) == .full)
preview("Shelf", .open)
ui.shelf.forget(files[1])
precondition(ui.shelf.urls.count == 4)
ui.shelf.clear()
precondition(ui.shelf.insert(URL(string: "file:///tmp/A%20B")) == nil)
precondition(ui.shelf.insert(URL(string: "file://localhost/tmp/./A%20B/")) == .duplicate)
precondition(ui.shelf.insert(URL(string: "https://example.invalid/file")) == .invalid)
precondition(ui.shelf.urls.count == 1)
ui.shelf.clear()
precondition(ui.shelf.urls.isEmpty)
for face in [Face.idle, .open, .playing, .hidden] {
    let frame = n.frame(for: face.size(n))
    precondition(frame.midX == n.center && frame.maxY == n.top)
}
print("Today, shelf and geometry checks passed.")

for address in [
    "https://example.invalid/a", "file://remote.invalid/a", "file:///tmp/b%00d", "file:///tmp/a?query",
    "file:////server/foo", "file:relative",
] {
    guard let url = URL(string: address) else { fatalError("Invalid fixture") }
    precondition(!Shelf.accepts(url))
}
precondition(Shelf.accepts(URL(fileURLWithPath: "/Volumes/Local Disk/music.m4a")))
precondition(DisplayText.clean("A\u{202e}B\nC") == "ABC")
precondition(DisplayText.clean(String(repeating: "a", count: 2000))?.count == 512)
precondition(DisplayText.clean("音楽 🎧") == "音楽 🎧")
precondition(!Cover.accepts(width: Int.max, height: Int.max))
precondition(!Cover.accepts(width: 9000, height: 9000))
precondition(Cover(data: Data(repeating: 0, count: 1024)) == nil)
precondition(SongPosition.label(.infinity) == "0:00" && SongPosition.label(.nan) == "0:00")
print("Local file URLs, display strings, artwork limits and nonfinite time checks passed")

// Both trails should follow the perimeter, including on a scaled desktop.
for size in [
    CGSize(width: 1280, height: 832), CGSize(width: 1512, height: 982), CGSize(width: 1728, height: 1117),
] {
    let tip = Point(x: size.width / 2, y: 31)
    let art = DisplayMotion(.login, size, tip)
    for inset in [5.0, 10.0, 25.64] {
        let left = art.edgePath(side: -1, inset: inset)
        let right = art.edgePath(side: 1, inset: inset)
        precondition(left.count == right.count && left.first == Point(x: tip.x, y: size.height - inset))
        precondition(left.last == tip && right.last == tip)
        precondition(left.contains { abs($0.x - inset) < 0.01 })
        for (a, b) in zip(left, right) {
            precondition(abs(a.x + b.x - size.width) < 0.01 && abs(a.y - b.y) < 0.01)
            precondition(a.x >= 0 && a.y >= 0 && a.x <= tip.x && a.y <= size.height)
            precondition(a.x < 70 || a.y < 70 || a.y > size.height - 70)
        }
    }
}
print("Mirrored login paths from the bottom edge to the notch passed at three sizes")
