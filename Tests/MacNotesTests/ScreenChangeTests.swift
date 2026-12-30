import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ScreenChangeTests: XCTestCase {
    private let builtIn = CGRect(x: 0, y: 0, width: 1400, height: 800), external = CGRect(x: 1400, y: 0, width: 1900, height: 1000)
    private let home = CGRect(x: 2000, y: 500, width: 260, height: 240)

    private var controller: AppController!

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-screens-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder)
        controller.places.settleTime = 0
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private func connect(_ displays: CGRect...) {
        controller.places.screens = { displays }
        controller.places.displays = { displays }
    }

    private func note(at frame: CGRect) -> String {
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: frame).id
        controller.changed()
        return id
    }

    private func stored(_ id: String) -> CGRect? { controller.store.notes.first { $0.id == id }?.frame }

    func testNotesReturnWhenTheirDisplayDoes() throws {
        connect(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        // macOS moves the window first, and tells about the display afterwards.
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        controller.screensChanged()
        controller.places.commitMoves()
        XCTAssertTrue(builtIn.contains(window.frame))
        XCTAssertEqual(stored(id), home)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testAMoveBeforeTheNewsOfADisplayIsForgotten() {
        connect(builtIn, external)
        let id = note(at: home)
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        connect(builtIn)
        controller.screensChanged()
        controller.places.commitMoves()
        XCTAssertEqual(stored(id), home)
    }

    func testAPlaceTheUserChoosesMeanwhileCounts() throws {
        connect(builtIn, external)
        let id = note(at: home), other = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        controller.screensChanged()
        let chosen = CGRect(x: 100, y: 100, width: 260, height: 240)
        controller.windowMoved(to: chosen, for: id, byUser: true)
        XCTAssertEqual(stored(id), chosen)
        // By keyboard, with a window manager or an accessibility tool.
        controller.windowMoved(to: chosen, for: other, byUser: false)
        controller.places.commitMoves()
        XCTAssertEqual(stored(other), chosen)
        window.setFrame(chosen, display: false)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
    }

    /// The coordinates start at the main display, so they all change when another one becomes the main one.
    func testNotesOnTheRemainingDisplayStayWhereMacOSPutsThem() throws {
        let left = CGRect(x: -1400, y: 0, width: 1400, height: 800), main = CGRect(x: 0, y: 0, width: 1900, height: 1000)
        connect(main, left)
        let id = note(at: CGRect(x: -1000, y: 500, width: 260, height: 240)), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        let moved = CGRect(x: 400, y: 500, width: 260, height: 240)
        window.setFrame(moved, display: false)
        controller.screensChanged()
        XCTAssertEqual(window.frame, moved)
        connect(main, left)
        controller.screensChanged()
        XCTAssertEqual(window.frame.minX, -1000)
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
