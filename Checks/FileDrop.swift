import AppKit

/// Model a drop from another application. A private named pasteboard keeps the
/// user's clipboard intact. Only the desktop test binary has this sender mode.
enum FileDrop {
    static func sendIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.count == 4, arguments[1] == "--send-test-drop" else { return false }
        let board = NSPasteboard(name: .init(arguments[2]))
        precondition(board.name != NSPasteboard.Name.general)
        let file = URL(fileURLWithPath: arguments[3])
        board.clearContents()
        precondition(board.writeObjects([file as NSURL]))
        return true
    }

    static func deliver(to view: Surface) throws -> URL {
        let file = TemporaryDirectory.unique().appendingPathExtension("txt")
        try Data("Orbit shelf fixture".utf8).write(to: file, options: .withoutOverwriting)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let sender = Process()
        sender.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        sender.arguments = ["--send-test-drop", board.name.rawValue, file.path]
        try sender.run()
        sender.waitUntilExit()
        precondition(sender.terminationStatus == 0)
        precondition(board.availableType(from: [.fileURL]) == .fileURL)
        precondition(view.receiveFiles(board))
        precondition(view.ui.shelf.urls == [file])
        print("Cross-process file URL delivery and exact shelf selection passed")
        return file
    }
}
