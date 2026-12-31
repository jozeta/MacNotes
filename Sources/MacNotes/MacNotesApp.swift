import AppKit

@main
enum MacNotesApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let controller = AppController(folder: DataFolder.current)
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        app.mainMenu = MainMenu.make()
        withExtendedLifetime(controller) { app.run() }
    }
}

enum DataFolder {
    static var isInstalledApp: Bool { Bundle.main.bundleIdentifier == "local.macnotes" }

    /// Only the installed app uses the real notes. Anything started from source gets a folder of its own.
    static var current: URL {
        if isInstalledApp {
            return URL.applicationSupportDirectory.appending(path: "MacNotes", directoryHint: .isDirectory)
        }
        if let path = ProcessInfo.processInfo.environment["MACNOTES_DATA_DIR"], !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return FileManager.default.temporaryDirectory.appending(path: "MacNotes-dev", directoryHint: .isDirectory)
    }

    /// Selected in Finder and never opened: another app could have put a program in its place.
    static func show(notes: URL, _ select: ([URL]) -> Void = NSWorkspace.shared.activateFileViewerSelecting) {
        select([toShow(notes: notes)])
    }

    /// The notes folder, or the one around it as long as there are no notes. It is not created here: if the notes are on
    /// a disk that is not connected, an empty folder would look as if they had been deleted.
    static func toShow(notes: URL) -> URL {
        if FileManager.default.fileExists(atPath: notes.path) { return notes }
        let data = notes.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        return data
    }
}
