import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Folding, fitting, tidying up, and which notes are visible.
@MainActor
final class NoteFeaturesTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private var controller: AppController!
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-features-\(UUID().uuidString)")
        addTeardownBlock { [folder] in try? FileManager.default.removeItem(at: folder!) }
        controller = AppController(folder: folder)
        controller.alarmSound = nil
        controller.places.screens = { [screen] in [screen] }
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private nonisolated static let place = CGRect(x: 100, y: 300, width: 260, height: 240)

    private func note(_ text: String = "a", at frame: CGRect = place) throws -> NoteWindowController {
        let id = controller.store.create(text: text, color: .yellow, position: .desktop, frame: frame).id
        controller.changed()
        return try XCTUnwrap(controller.windows[id])
    }

    private func frame(_ note: NoteWindowController) -> CGRect { note.window?.frame ?? .zero }
    private func saved(_ note: NoteWindowController) -> Note { controller.store.notes.first { $0.id == note.id }! }
    private func isVisible(_ note: NoteWindowController) -> Bool { note.window?.isVisible == true }

    // MARK: Folding and size

    func testFoldingShowsOnlyTheTitleAndKeepsTheSize() throws {
        let note = try note("# Shopping\n- [x] milk\n- [ ] bread"), whole = frame(note)
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 512, width: 260, height: 28))
        XCTAssertEqual(note.content.strip.labelText, "Shopping (1/2)")
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, whole, "the whole note is what is saved")
        note.window?.setFrameOrigin(CGPoint(x: 300, y: 600))
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 300, y: 388, width: 260, height: 240))
        XCTAssertEqual(note.content.strip.labelText, "")
    }

    func testAFoldedNoteAtTheBottomUnfoldsOnScreen() throws {
        let note = try note()
        note.toggleFold()
        note.window?.setFrameOrigin(CGPoint(x: 100, y: 10))
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 0, width: 260, height: 240))
    }

    func testARingingNoteUnfoldsUntilItIsDismissed() throws {
        let note = try note()
        note.toggleFold()
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(frame(note).height, 240)
        note.dismissAlarm()
        XCTAssertEqual(frame(note).height, 28)
    }

    func testAFoldedNoteStaysFoldedAfterARestart() throws {
        let note = try note()
        note.toggleFold()
        controller.store.flush()
        let again = AppController(folder: folder)
        again.places.screens = { [screen] in [screen] }
        try again.store.load()
        again.changed()
        let copy = try XCTUnwrap(again.windows[note.id])
        XCTAssertEqual([copy.window?.frame.height, copy.wholeFrame.height], [28, 240])
        copy.window?.orderOut(nil)
    }

    func testFitToText() throws {
        let note = try note("one line")
        note.fitToText()
        XCTAssertEqual(frame(note).maxY, 540, "the top stays")
        XCTAssertEqual(frame(note).height, FramePlacement.minimumSize.height)
        let short = frame(note).height
        controller.setText((0..<12).map { "line \($0)" }.joined(separator: "\n"), for: note.id)
        controller.changed()
        note.fitToText()
        XCTAssertGreaterThan(frame(note).height, short + 100)
        XCTAssertEqual(frame(note).height, note.content.fittingHeight, accuracy: 1)
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, frame(note))
    }

    // MARK: Alarms

    func testSnoozeAndRepeat() throws {
        let note = try note(), item = NSMenuItem()
        controller.store.setAlarm(.now - 1, for: note.id)
        item.representedObject = AlarmRepeat.daily
        note.setRepeat(item)
        XCTAssertFalse(note.content.ringingBar.isHidden)
        note.snoozeAlarm()
        XCTAssertTrue(note.content.ringingBar.isHidden)
        XCTAssertEqual(try XCTUnwrap(saved(note).ringsAt).timeIntervalSinceNow, 600, accuracy: 5)
        XCTAssertEqual(saved(note).alarmRepeat, .daily)
    }

    // MARK: Which notes are visible

    func testANoteFollowsItsApp() throws {
        let note = try note(), other = try self.note(), item = NSMenuItem()
        item.representedObject = FollowedApp(bundleID: "com.apple.mail", name: "Mail")
        note.setApp(item)
        XCTAssertEqual(saved(note).position, .onTop, "the app would cover it")
        XCTAssertTrue(isVisible(note), "until another app comes to the front")
        controller.visibility.start { [weak controller] in controller?.updateWindows() }
        controller.visibility.cameToFront("com.apple.finder")
        XCTAssertEqual([isVisible(note), isVisible(other)], [false, true])
        controller.visibility.cameToFront("com.apple.mail")
        XCTAssertTrue(isVisible(note))
        controller.visibility.cameToFront("com.apple.finder")
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertTrue(isVisible(note), "an alarm must be seen")
    }

    func testGroups() throws {
        let work = try note(), plain = try note()
        controller.store.update(work.id) { $0.group = .work }
        controller.preferences.shownGroup = .home
        controller.visibility.group = .home
        controller.updateWindows()
        XCTAssertEqual([isVisible(work), isVisible(plain)], [false, true])
        controller.focusChanged(to: .work)
        XCTAssertTrue(isVisible(work), "a Focus is stronger")
        controller.focusChanged(to: nil)
        XCTAssertFalse(isVisible(work))
    }

    // MARK: Tidy up

    func testTidyUpAndUndo() throws {
        let notes = try (0..<4).map { try note("\($0)", at: CGRect(x: 100 + 10 * $0, y: 300 + 10 * $0, width: 260, height: 240)) }
        let before = notes.map(frame)
        controller.tidyNotes(nil)
        for (index, one) in notes.enumerated() {
            for other in notes[(index + 1)...] { XCTAssertFalse(frame(one).intersects(frame(other))) }
        }
        XCTAssertEqual(notes.map { saved($0).frame }, notes.map { Optional(frame($0)) })
        controller.tidyNotes(nil)
        XCTAssertEqual(notes.map(frame), before)
        XCTAssertTrue(controller.places.beforeTidy.isEmpty)
    }
}
