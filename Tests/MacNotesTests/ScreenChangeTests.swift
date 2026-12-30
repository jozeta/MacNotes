import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ScreenChangeTests: XCTestCase {
    private let builtIn = CGRect(x: 0, y: 0, width: 1400, height: 800), external = CGRect(x: 1400, y: 0, width: 1900, height: 1000)
    private let home = CGRect(x: 2000, y: 500, width: 260, height: 240)

    private var controller: AppController!
    private var folder: URL!
    /// What the app wants to do when the displays have settled.
    private var waiting: [() -> Void] = []

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-screens-\(UUID().uuidString)")
        self.folder = folder
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder)
        waiting = []
        controller.places.later = { [unowned self] in waiting.append($0) }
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

    /// The displays when the app starts.
    private func start(_ displays: CGRect...) {
        controller.places.screens = { displays }
        controller.places.displays = { displays }
        controller.places.start()
    }

    private func settle() {
        let steps = waiting
        waiting = []
        steps.forEach { $0() }
    }

    private func note(at frame: CGRect) -> String {
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: frame).id
        controller.store.update(id) { $0.displays = controller.places.current }
        controller.changed()
        return id
    }

    private func stored(_ id: String) -> CGRect? { controller.store.notes.first { $0.id == id }?.frame }

    func testNotesReturnWhenTheirDisplayDoes() throws {
        start(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        // macOS moves the window first, and tells about the display afterwards.
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        controller.screensChanged()
        settle()
        XCTAssertTrue(builtIn.contains(window.frame))
        XCTAssertEqual(stored(id), home)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testAMoveBeforeTheNewsOfADisplayIsForgotten() {
        start(builtIn, external)
        let id = note(at: home)
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        connect(builtIn)
        controller.screensChanged()
        settle()
        XCTAssertEqual(stored(id), home)
    }

    func testAPlaceTheUserChoosesMeanwhileCounts() throws {
        start(builtIn, external)
        let id = note(at: home), other = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        controller.screensChanged()
        controller.windowMoved(to: chosen, for: id, byUser: true)
        XCTAssertEqual(stored(id), chosen)
        settle()
        // By keyboard, with a window manager or an accessibility tool.
        controller.windowMoved(to: chosen, for: other, byUser: false)
        settle()
        XCTAssertEqual(stored(other), chosen)
        window.setFrame(chosen, display: false)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
    }

    /// The coordinates start at the main display, so they all change when another one becomes the main one.
    func testNotesOnTheRemainingDisplayStayWhereMacOSPutsThem() throws {
        let left = CGRect(x: -1400, y: 0, width: 1400, height: 800), main = CGRect(x: 0, y: 0, width: 1900, height: 1000)
        start(main, left)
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

    private let chosen = CGRect(x: 100, y: 100, width: 260, height: 240)

    func testAChangeOfTheDockDoesNotUndoAMove() throws {
        start(builtIn)
        let id = note(at: CGRect(x: 500, y: 300, width: 260, height: 240)), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.places.screens = { [CGRect(x: 0, y: 60, width: 1400, height: 740)] }
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
        settle()
        XCTAssertEqual(stored(id), chosen)
        // Nor does it make the app ignore the next one.
        controller.places.screens = { [CGRect(x: 0, y: 90, width: 1400, height: 710)] }
        controller.screensChanged()
        let next = chosen.offsetBy(dx: 50, dy: 50)
        controller.windowMoved(to: next, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), next)
    }

    func testNotesReturnAlsoAfterARestartWithoutTheirDisplay() throws {
        let main = CGRect(x: 0, y: 0, width: 1900, height: 1000), side = CGRect(x: -1400, y: 0, width: 1400, height: 800)
        start(main, side)
        // This place can be reached on the built-in display too.
        let id = note(at: chosen)
        controller.saveNow()
        let restarted = AppController(folder: folder)
        restarted.places.screens = { [self.builtIn] }
        restarted.places.displays = { [self.builtIn] }
        restarted.places.start()
        try restarted.store.load()
        restarted.changed()
        let window = try XCTUnwrap(restarted.windows[id]?.window)
        window.setFrame(CGRect(x: -900, y: 100, width: 260, height: 240), display: false)
        restarted.places.screens = { [main, side] }
        restarted.places.displays = { [main, side] }
        restarted.screensChanged()
        XCTAssertEqual(window.frame, chosen)
        restarted.windows.values.forEach { $0.close() }
    }

    func testEachMoveWaitsForItself() {
        start(builtIn, external)
        let one = note(at: home), other = note(at: home)
        controller.windowMoved(to: chosen, for: one, byUser: false)
        let first = waiting
        controller.windowMoved(to: chosen, for: other, byUser: false)
        first.forEach { $0() }
        XCTAssertEqual(stored(one), chosen)
        XCTAssertEqual(stored(other), home)
    }

    func testQuittingJustAfterADisplayIsGoneKeepsThePlace() {
        start(builtIn, external)
        let id = note(at: home), other = note(at: home)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.places.commitMoves()
        XCTAssertEqual(stored(id), chosen, "quitting does not wait")
        controller.windowMoved(to: chosen, for: other, byUser: false)
        connect(builtIn)
        controller.places.commitMoves()
        XCTAssertEqual(stored(other), home)
    }

    func testTheOrderOfDisplaysDoesNotMatter() throws {
        let third = CGRect(x: -1000, y: 0, width: 1000, height: 800)
        start(builtIn, external, third)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        controller.screensChanged()
        XCTAssertNotEqual(window.frame, home)
        connect(builtIn, third, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testANoteShownAgainAtOnceKeepsItsNewPlace() throws {
        start(builtIn)
        let id = note(at: CGRect(x: 500, y: 300, width: 260, height: 240))
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.store.hide(id)
        controller.changed()
        controller.store.show(id)
        controller.changed()
        XCTAssertEqual(try XCTUnwrap(controller.windows[id]?.window).frame, chosen)
    }

    /// Notes were left with other displays, or by a version that did not save which.
    func testNotesReturnToADisplayTheyWereOpenedOn() throws {
        for displays in [[CGRect(x: 0, y: 0, width: 1000, height: 700)], nil] {
            start(builtIn, external)
            let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: home).id
            controller.store.update(id) { $0.displays = displays }
            controller.changed()
            let window = try XCTUnwrap(controller.windows[id]?.window)
            connect(builtIn)
            controller.screensChanged()
            XCTAssertNotEqual(window.frame, home)
            connect(builtIn, external)
            controller.screensChanged()
            XCTAssertEqual(window.frame, home)
        }
    }

    func testAnOlderNoteStaysWhereMacOSPutsItWhenTheMainDisplayChanges() throws {
        start(CGRect(x: 0, y: 0, width: 1900, height: 1000), CGRect(x: -1400, y: 0, width: 1400, height: 800))
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: chosen).id
        controller.changed()
        let window = try XCTUnwrap(controller.windows[id]?.window), moved = CGRect(x: 700, y: 400, width: 260, height: 240)
        connect(builtIn)
        window.setFrame(moved, display: false)
        controller.screensChanged()
        XCTAssertEqual(window.frame, moved)
    }

    func testADisplayThatIsGoneForAMomentDoesNotMoveNotes() throws {
        start(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.screensChanged()
        settle()
        XCTAssertEqual(window.frame, home)
        XCTAssertEqual(stored(id), home)
    }

    func testTheWaitStartsAgainWithEveryNewsOfAChange() {
        start(builtIn)
        let id = note(at: chosen)
        connect(builtIn, external)
        controller.screensChanged()
        let first = waiting
        waiting = []
        // The same displays, but the usable areas are still changing.
        controller.places.screens = { [CGRect(x: 0, y: 60, width: 1400, height: 740)] }
        controller.screensChanged()
        first.forEach { $0() }
        controller.windowMoved(to: home, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), chosen)
        controller.windowMoved(to: home, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), home)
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
