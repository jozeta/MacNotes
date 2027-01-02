import XCTest

/// Only what install-app.sh does before it builds. It stops at an app that is not MacNotes, and nothing is installed.
final class InstallScriptTests: XCTestCase {
    func testAFolderIsMeantFromWhereTheScriptIsStarted() throws {
        let files = FileManager.default
        let here = files.temporaryDirectory.appending(path: "macnotes-install-\(UUID().uuidString)")
        defer { try? files.removeItem(at: here) }
        // A copy on its own, so that it has nothing to build.
        let script = here.appending(path: "repo/install-app.sh"), contents = here.appending(path: "My Apps/MacNotes.app/Contents")
        for folder in [script.deletingLastPathComponent(), contents] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let source = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../install-app.sh").standardizedFileURL
        try files.copyItem(at: source, to: script)
        try PropertyListEncoder().encode(["CFBundleIdentifier": "com.example"]).write(to: contents.appending(path: "Info.plist"))
        for folder in ["My Apps", here.appending(path: "My Apps").path] {
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/bin/bash")
            process.arguments = [script.path, folder]
            process.currentDirectoryURL = here
            process.standardError = output
            try process.run()
            process.waitUntilExit()
            let message = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            XCTAssertTrue(message.contains("My Apps/MacNotes.app is another app (com.example)"), message)
            XCTAssertEqual(process.terminationStatus, 1)
        }
    }
}
