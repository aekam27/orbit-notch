import AppKit

func four(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
typealias D = NSAppleEventDescriptor
class Receiver: NSObject {
    var bytes = Motion.sample.image.tiffRepresentation!
    var song = "ABC123"
    var duration = 214.0
    var position = 26.0
    var writes = 0
    @objc func setPosition(_ event: D, withReplyEvent reply: D) {
        let prop = event.paramDescriptor(forKeyword: four("----"))!
        precondition(prop.forKeyword(four("seld"))?.typeCodeValue == four("pPos"))
        position = event.paramDescriptor(forKeyword: four("data"))!.doubleValue
        writes += 1
    }
    @objc func get(_ event: D, withReplyEvent reply: D) {
        guard let target = event.paramDescriptor(forKeyword: four("----")) else { fatalError("no target") }
        precondition(target.descriptorType == four("obj "))
        let key = target.forKeyword(four("seld"))!.typeCodeValue
        let result: D
        if key == four("pPlS") {
            result = D(enumCode: four("kPSP"))
        } else if key == four("pPIS") {
            result = D(string: song)
        } else if key == four("pDur") {
            result = D(double: duration)
        } else if key == four("pPos") {
            result = D(double: position)
        } else if key == four("pRaw") {
            let art = target.forKeyword(four("from"))!
            precondition(art.forKeyword(four("seld"))!.int32Value == 1)
            precondition(art.forKeyword(four("want"))!.typeCodeValue == four("cArt"))
            let song = art.forKeyword(four("from"))!
            precondition(song.forKeyword(four("seld"))!.typeCodeValue == four("pTrk"))
            result = D(descriptorType: four("TIFF"), data: bytes)!
        } else {
            result = D(string: "Sample")
        }
        reply.setParam(result, forKeyword: four("----"))
    }
}
@main
enum ArtworkCheck {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let receiver = Receiver()
        NSAppleEventManager.shared().setEventHandler(
            receiver, andSelector: #selector(Receiver.setPosition(_:withReplyEvent:)), forEventClass: four("core"),
            andEventID: four("setd"))
        NSAppleEventManager.shared().setEventHandler(
            receiver, andSelector: #selector(Receiver.get(_:withReplyEvent:)), forEventClass: four("core"),
            andEventID: four("getd"))
        let reader = MusicReader(pid: getpid())
        var current = reader.position()!
        precondition(current.seconds == 26 && current.duration == 214 && receiver.writes == 0)
        precondition(SongPosition.label(current.duration - current.seconds) == "3:08")
        precondition(SongPosition.label(3724) == "1:02:04")
        current.seconds = current.at(0.75)
        try reader.seek(current)
        precondition(receiver.position == 160.5 && receiver.writes == 1)
        current.seconds = current.at(-1)
        try reader.seek(current)
        precondition(receiver.position == 0 && receiver.writes == 2)
        current.seconds = current.at(2)
        try reader.seek(current)
        precondition(receiver.position < 214 && receiver.position > 213 && receiver.writes == 3)
        receiver.song = "New track"
        do {
            try reader.seek(current)
            fatalError("Seek crossed a song change")
        } catch MusicReader.SeekError.changed {}
        precondition(receiver.writes == 3)
        receiver.duration = 0
        precondition(reader.position() == nil)
        print("Seek event, elapsed time, remaining time, bounds and song-change guard passed")
        let state = try reader.state()
        let info = reader.info()
        let cover = reader.artwork()
        print("self-contained offline Music test", state == true, info?.title == "Sample", cover != nil)
        exit(state == true && info?.title == "Sample" && cover != nil ? 0 : 1)

    }
}
