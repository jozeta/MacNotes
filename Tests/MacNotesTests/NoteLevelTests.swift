import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Which notes come in front of the windows of other apps, and when.
@MainActor
final class NoteLevelTests: XCTestCase {
    private let desktop = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    private var controller: AppController!

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-level-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder)
        controller.alarmSound = nil
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private func note(_ position: PositionMode) throws -> (id: String, window: NoteWindowController) {
        let frame = CGRect(x: 50, y: 50, width: 160, height: 120)
        let id = controller.store.create(text: "a", color: .yellow, position: position, frame: frame).id
        controller.changed()
        return (id, try XCTUnwrap(controller.windows[id]))
    }

    /// What macOS tells the note when it is clicked. The test never takes the keyboard from the user.
    private func click(_ note: NoteWindowController) { note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification)) }
    private func leave(_ note: NoteWindowController) { note.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification)) }

    func testAClickLeavesADesktopNoteBelowAllAppWindows() throws {
        let (id, note) = try note(.desktop)
        click(note)
        XCTAssertEqual(note.window?.level, desktop)
        XCTAssertEqual((note.window as? NotePanel)?.shadowPanel.level, desktop)
        controller.setText("typed", for: id)
        controller.change(id) { $0.color = RGB(hex: 0x336699) }
        XCTAssertEqual(note.window?.level, desktop, "a change must not raise it either")
    }

    func testAClickRaisesANormalNote() throws {
        let note = try note(.normal).window
        click(note)
        XCTAssertEqual(note.window?.level, .floating)
        leave(note)
        XCTAssertEqual(note.window?.level, .normal)
    }

    func testADesktopNoteOpenedFromElsewhereIsInFrontUntilItIsLeft() throws {
        let note = try note(.desktop).window
        note.focus()
        click(note)
        XCTAssertEqual(note.window?.level, .floating)
        leave(note)
        XCTAssertEqual(note.window?.level, desktop)
        click(note)
        XCTAssertEqual(note.window?.level, desktop, "opening it once must not count for later clicks")
    }

    func testAnOpenedNoteGoesDownAsSoonAsItIsStuckToTheDesktop() throws {
        let note = try note(.onTop).window
        note.focus()
        click(note)
        let item = NSMenuItem()
        item.representedObject = PositionMode.desktop
        note.setPosition(item)
        XCTAssertEqual(note.window?.level, desktop)
    }

    func testARingingDesktopNoteIsInFront() throws {
        let (id, note) = try note(.desktop)
        controller.change(id) { $0.alarm = .now - 1 }
        XCTAssertEqual(note.window?.level, .floating)
        note.removeAlarm()
        XCTAssertEqual(note.window?.level, desktop)
    }
}
