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
        controller = AppController(folder: folder, defaults: ownDefaults())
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

    /// The note goes down a moment after it is left, when it is clear where the keyboard went.
    private func settle() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    func testADesktopNoteOpenedFromElsewhereIsInFrontUntilItIsLeft() async throws {
        let note = try note(.desktop).window
        note.focus()
        click(note)
        XCTAssertEqual(note.window?.level, .floating)
        leave(note)
        await settle()
        XCTAssertEqual(note.window?.level, desktop)
        click(note)
        XCTAssertEqual(note.window?.level, desktop, "opening it once must not count for later clicks")
    }

    func testANoteOpenedWhileAnotherHasTheKeyboardIsInFront() async throws {
        let old = try note(.desktop).window, new = try note(.desktop).window
        click(old)
        new.focus()
        leave(old) // saves, which updates every note
        click(new)
        await settle()
        XCTAssertEqual(new.window?.level, .floating)
        XCTAssertEqual(old.window?.level, desktop)
    }

    func testAnOpenedNoteStaysInFrontWhenTheKeyboardReturnsFromItsAlarmWindow() async throws {
        let note = try note(.desktop).window
        note.focus()
        click(note)
        leave(note)
        note.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
        click(note)
        await settle()
        XCTAssertEqual(note.window?.level, .floating)
    }

    func testAnOpenedNoteGoesDownAsSoonAsItIsStuckToTheDesktop() throws {
        let note = try note(.onTop).window
        note.focus()
        click(note)
        let item = NSMenuItem()
        item.representedObject = PositionMode.desktop
        note.setPosition(item)
        XCTAssertEqual(note.window?.level, desktop)
        XCTAssertEqual(note.window?.isVisible, true)
    }

    func testARingingDesktopNoteIsInFront() async throws {
        let (id, note) = try note(.desktop)
        controller.change(id) { $0.alarm = .now - 1 }
        XCTAssertEqual(note.window?.level, .floating)
        note.removeAlarm()
        await settle()
        XCTAssertEqual(note.window?.level, desktop)
    }

    func testANoteIsNotHiddenWhileItHasTheKeyboardAfterDismiss() async throws {
        let (id, note) = try note(.desktop)
        controller.change(id) { $0.alarm = .now - 1 }
        click(note)
        note.removeAlarm()
        await settle()
        XCTAssertEqual(note.window?.level, .floating)
        leave(note)
        await settle()
        XCTAssertEqual(note.window?.level, desktop)
    }

    /// macOS gives the keyboard to any window that takes it when another one closes, also to a note behind other apps.
    func testADesktopNoteTakesTheKeyboardOnlyWhenItIsClickedOrOpened() throws {
        let stuck = try note(.desktop).window, normal = try note(.normal).window
        let panel = try XCTUnwrap(stuck.window as? NotePanel)
        let before = NotePanel.mayTakeFocus
        defer { NotePanel.mayTakeFocus = before }
        func takesKeyboard(_ window: NSWindow?) -> Bool {
            NotePanel.mayTakeFocus = true
            defer { NotePanel.mayTakeFocus = false }
            return window?.canBecomeKey == true
        }
        XCTAssertFalse(takesKeyboard(panel))
        XCTAssertTrue(takesKeyboard(normal.window))
        stuck.focus()
        XCTAssertTrue(takesKeyboard(panel))

        func event(_ type: NSEvent.EventType, in window: NSWindow?) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        XCTAssertTrue(panel.isClick(event(.leftMouseDown, in: panel)))
        XCTAssertTrue(panel.isClick(event(.rightMouseDown, in: panel)))
        XCTAssertFalse(panel.isClick(event(.leftMouseUp, in: normal.window)))
        XCTAssertFalse(panel.isClick(event(.leftMouseDown, in: normal.window)))
        XCTAssertFalse(panel.isClick(nil))
    }

    // MARK: The app's own windows

    private func window(_ isVisible: Bool = true) -> NSWindow {
        final class Fake: NSWindow {
            var shows = true
            override var isVisible: Bool { shows }
        }
        let window = Fake(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.shows = isVisible
        return window
    }

    func testNotesStepBackOnlyWhileAnotherWindowOfTheAppIsUsed() throws {
        let note = try note(.onTop).window, settings = window()
        func stepBack(_ isActive: Bool, _ key: NSWindow?, _ windows: [NSWindow], colorsNote: Bool = false) -> Bool {
            AppController.notesStepBack(isActive: isActive, key: key, windows: windows, colorsNote: colorsNote)
        }
        let panel = try XCTUnwrap(note.window as? NotePanel)
        let colors = NSColorPanel.shared
        XCTAssertTrue(stepBack(true, colors, [panel, settings]), "for the colour of a label")
        XCTAssertFalse(stepBack(true, colors, [panel, settings], colorsNote: true), "the library behind other apps is not used")
        XCTAssertTrue(stepBack(true, settings, [panel, settings], colorsNote: true))
        let popover = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        popover.isReleasedWhenClosed = false
        panel.addChildWindow(popover, ordered: .above)
        XCTAssertFalse(stepBack(true, popover, [panel, settings]), "the alarm of a note is chosen")
        panel.removeChildWindow(popover)
        XCTAssertTrue(stepBack(true, settings, [panel, panel.shadowPanel, settings]))
        XCTAssertFalse(stepBack(true, panel, [panel, settings]), "the note is used")
        XCTAssertFalse(stepBack(false, nil, [panel, settings]), "another app is used")
        XCTAssertFalse(stepBack(true, nil, [panel, panel.shadowPanel, window(false)]), "there is no such window")
    }

    func testANoteOnTopIsBehindTheSettingsWhileTheyAreUsed() throws {
        let (id, note) = try note(.onTop)
        XCTAssertEqual(note.window?.level, .floating)
        controller.setNotesStepBack(true)
        XCTAssertEqual(note.window?.level, .normal)
        XCTAssertEqual((note.window as? NotePanel)?.shadowPanel.level, .normal)
        controller.store.setAlarm(.now - 1, for: id)
        controller.changed()
        XCTAssertEqual(note.window?.level, .floating, "it rings")
        controller.store.dismissAlarm(id)
        controller.changed()
        XCTAssertEqual(note.window?.level, .normal)
        controller.setNotesStepBack(false)
        XCTAssertEqual(note.window?.level, .floating)
    }

    func testTheSettingsStayInFrontOfNotesThatStepBack() throws {
        let (id, note) = try note(.onTop), panel = try XCTUnwrap(note.window)
        let settings = NSWindow(
            contentRect: CGRect(x: 60, y: 60, width: 120, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        settings.isReleasedWhenClosed = false
        settings.orderFrontRegardless()
        defer { settings.close() }
        func isInFront() throws -> Bool {
            // Not NSApp.orderedWindows, which leaves out panels.
            let windows = try XCTUnwrap(NSWindow.windowNumbers(options: [])).map(\.intValue)
            return try XCTUnwrap(windows.firstIndex(of: settings.windowNumber)) < XCTUnwrap(windows.firstIndex(of: panel.windowNumber))
        }
        XCTAssertFalse(try isInFront())
        controller.setNotesStepBack(true)
        XCTAssertTrue(try isInFront(), "also when the settings do not have the keyboard")
        controller.store.setAlarm(.now - 1, for: id)
        controller.changed()
        XCTAssertFalse(try isInFront(), "it rings")
        controller.store.dismissAlarm(id)
        controller.changed()
        XCTAssertTrue(try isInFront(), "a note that is no longer raised must not land in front")
        controller.setNotesStepBack(false)
        XCTAssertFalse(try isInFront())
    }

    func testANoteGoesBackToTheDesktopWhenItNoLongerFollowsAnApp() throws {
        let (id, note) = try note(.desktop)
        func position() -> PositionMode? { controller.store.notes.first { $0.id == id }?.position }
        func choose(_ app: FollowedApp?) {
            let item = NSMenuItem()
            item.representedObject = app
            note.setApp(item)
        }
        let mail = FollowedApp(bundleID: "com.apple.mail", name: "Mail"), notes = FollowedApp(bundleID: "com.apple.Notes", name: "Notes")
        choose(mail)
        XCTAssertEqual(position(), .onTop)
        choose(notes)
        choose(nil)
        XCTAssertEqual(position(), .desktop)

        choose(mail)
        let item = NSMenuItem()
        item.representedObject = PositionMode.onTop
        note.setPosition(item)
        choose(nil)
        XCTAssertEqual(position(), .onTop, "the user chose it")
    }
}
