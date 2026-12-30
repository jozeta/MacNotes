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
    /// Only the installed app uses the real notes. Anything started from source gets a folder of its own.
    static var current: URL {
        if Bundle.main.bundleIdentifier == "local.macnotes" {
            return URL.applicationSupportDirectory.appending(path: "MacNotes", directoryHint: .isDirectory)
        }
        if let path = ProcessInfo.processInfo.environment["MACNOTES_DATA_DIR"], !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return FileManager.default.temporaryDirectory.appending(path: "MacNotes-dev", directoryHint: .isDirectory)
    }
}
