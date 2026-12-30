import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ScreenChangeTests: XCTestCase {
    private let builtIn = CGRect(x: 0, y: 0, width: 1400, height: 800), external = CGRect(x: 1400, y: 0, width: 1900, height: 1000)
    private let home = CGRect(x: 2000, y: 500, width: 260, height: 240)

    func testNotesReturnWhenTheirDisplayDoes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-screens-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let controller = AppController(folder: folder)
        try controller.store.load()
        controller.screens = { [builtIn, external] in [builtIn, external] }
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: home).id
        controller.changed()
        controller.screensChanged()
        let window = try XCTUnwrap(controller.windows[id]?.window)
        func stored() -> CGRect? { controller.store.notes.first { $0.id == id }?.frame }

        controller.screens = { [builtIn] in [builtIn] }
        // macOS moves the window first, and tells about the display afterwards.
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        XCTAssertEqual(stored(), home)
        controller.screensChanged()
        XCTAssertTrue(builtIn.contains(window.frame))
        XCTAssertEqual(stored(), home)
        controller.screens = { [builtIn, external] in [builtIn, external] }
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)

        controller.screens = { [builtIn] in [builtIn] }
        controller.screensChanged()
        let chosen = CGRect(x: 100, y: 100, width: 260, height: 240)
        controller.windowMoved(to: chosen, for: id, byUser: true)
        XCTAssertEqual(stored(), chosen, "a place the user chooses counts")
        controller.store.trash(id)
        controller.changed()
    }

    func testTheFolderToShowInFinder() throws {
        let data = FileManager.default.temporaryDirectory.appending(path: "macnotes-folder-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: data) }
        let notes = data.appending(path: "Notes")
        XCTAssertEqual(DataFolder.toShow(notes: notes).path, data.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.path), "an empty folder would look like deleted notes")
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        XCTAssertEqual(DataFolder.toShow(notes: notes).path, notes.path)
    }
}
