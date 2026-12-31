import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Locked and transparent notes, labels by themselves, offered alarms, links and own groups.
@MainActor
final class NoteExtrasTests: XCTestCase {
    private var controller: AppController!
    private var preferences: Preferences { controller.preferences }

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-extras-\(UUID().uuidString)")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: folder.lastPathComponent)
        }
        controller = AppController(folder: folder, defaults: defaults)
        controller.alarmSound = nil
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private func note(_ text: String, _ change: (inout Note) -> Void = { _ in }) throws -> NoteWindowController {
        let frame = CGRect(x: 100, y: 300, width: 260, height: 240)
        let id = controller.store.create(text: text, color: .yellow, position: .desktop, frame: frame).id
        controller.store.update(id, change)
        controller.changed()
        return try XCTUnwrap(controller.windows[id])
    }

    private func saved(_ note: NoteWindowController) -> Note { controller.store.notes.first { $0.id == note.id }! }
    private func editor(_ note: NoteWindowController) throws -> NoteTextView {
        try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
    }

    // MARK: Lock

    func testALockedNoteCanOnlyBeTicked() throws {
        let note = try note("- [ ] a") { $0.isLocked = true }, editor = try editor(note)
        editor.setSelectedRange(NSRange(location: 6, length: 1))
        editor.toggleBold(nil)
        editor.insertText("x", replacementRange: NSRange(location: 6, length: 1))
        editor.insertNewline(nil)
        editor.deleteBackward(nil)
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.setString("pasted", forType: .string)
        XCTAssertFalse(editor.insert(from: pasteboard))
        XCTAssertEqual(editor.string, "- [ ] a")
        editor.toggleCheckbox(at: 0)
        XCTAssertEqual(saved(note).text, "- [x] a")
        XCTAssertFalse(editor.isEditable)
        XCTAssertFalse(note.content.strip.lockButton.isHidden)
        note.toggleLock()
        XCTAssertTrue(editor.isEditable)
        XCTAssertTrue(note.content.strip.lockButton.isHidden)
        editor.toggleBold(nil)
        XCTAssertNotEqual(editor.string, "- [x] a")
    }

    func testLockingEndsWhatCouldBeUndone() throws {
        let note = try note("a"), editor = try editor(note)
        editor.toggleBold(nil)
        note.toggleLock()
        XCTAssertFalse(editor.undoManager?.canUndo ?? false)
    }

    // MARK: Transparent

    func testATransparentNoteIsSolidWhileItIsUsed() throws {
        let note = try note("a") { $0.isTransparent = true }, panel = note.panel
        preferences.transparency = .strong
        controller.changed()
        XCTAssertEqual([panel.alphaValue, panel.shadowPanel.alphaValue], [0.5, 0.5])
        note.content.isHovered = true
        XCTAssertEqual([panel.alphaValue, panel.shadowPanel.alphaValue], [1, 1])
        note.content.isHovered = false
        XCTAssertEqual(panel.alphaValue, 0.5)
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(panel.alphaValue, 1, "it rings")
        note.dismissAlarm()
        XCTAssertEqual(panel.alphaValue, 0.5)
        note.reducesTransparency = { true }
        controller.changed()
        XCTAssertEqual(panel.alphaValue, 1)
    }

    func testAllNotesCanBeTransparent() throws {
        let note = try note("a")
        XCTAssertEqual(note.panel.alphaValue, 1)
        preferences.allNotesAreTransparent = true
        controller.changed()
        XCTAssertEqual(note.panel.alphaValue, NoteTransparency.medium.opacity)
    }

    // MARK: Labels by themselves

    func testTickingTheLastBoxGivesTheChosenLabel() throws {
        preferences.setTrigger(.allTicked, of: "done")
        let note = try note("- [ ] a")
        controller.changed()
        try editor(note).toggleCheckbox(at: 0)
        XCTAssertEqual(saved(note).label, "done")
        XCTAssertEqual(note.note.label, "done", "the window shows it at once")
        try editor(note).toggleCheckbox(at: 0)
        XCTAssertNil(saved(note).label)
    }

    func testARingingNoteGetsTheChosenLabelOnce() throws {
        preferences.setTrigger(.alarmRings, of: "urgent")
        let note = try note("a") { $0.setAlarm(.now - 1) }
        XCTAssertEqual(saved(note).label, "urgent")
        controller.change(note.id) { $0.setLabel(nil, defaults: NoteTraits(), now: .now) }
        XCTAssertNil(saved(note).label, "taken away by hand while it rings")
        XCTAssertNotNil(saved(note).alarm)
    }

    func testOnlyOneLabelHasATrigger() {
        preferences.setTrigger(.allTicked, of: "done")
        preferences.setTrigger(.allTicked, of: "waiting")
        XCTAssertEqual(preferences.labels.filter { $0.trigger == .allTicked }.map(\.id), ["waiting"])
        preferences.restoreLabels()
        XCTAssertEqual(preferences.label("waiting")?.trigger, .allTicked, "what labels do is kept")
        preferences.setTrigger(nil, of: "waiting")
        XCTAssertTrue(preferences.labels.allSatisfy { $0.trigger == nil })
    }

    // MARK: Offered alarms

    func testTheLineBeingWrittenOffersItsDate() throws {
        let note = try note("Call Anna tomorrow 14:00\nb"), editor = try editor(note)
        note.updateOffer()
        XCTAssertTrue(note.content.offerButton.isHidden, "nobody is writing")
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        note.updateOffer()
        XCTAssertFalse(note.content.offerButton.isHidden)
        XCTAssertTrue(note.content.offerButton.title.hasSuffix("14:00"), note.content.offerButton.title)
        XCTAssertNil(saved(note).alarm, "only after a click")
        editor.setSelectedRange(NSRange(location: editor.length, length: 0))
        note.updateOffer()
        XCTAssertTrue(note.content.offerButton.isHidden)
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        note.updateOffer()
        note.acceptOffer()
        XCTAssertEqual(saved(note).alarm.map { Calendar.current.component(.hour, from: $0) }, 14)
        XCTAssertTrue(note.content.offerButton.isHidden)
    }

    func testTheTimeIsReadableOnANarrowNote() throws {
        let note = try note("a")
        note.offer = DateOffer.find(in: "tomorrow 14:00", now: .now)
        XCTAssertTrue(note.content.offerButton.title.hasPrefix("Set Alarm: "))
        note.panel.setContentSize(NSSize(width: 150, height: 120))
        note.content.layoutSubtreeIfNeeded()
        let button = note.content.offerButton
        XCTAssertLessThanOrEqual(button.fittingSize.width, 150 - 2 * ResizeHandle.size, button.title)
        XCTAssertTrue(button.title.hasSuffix("14:00"))
        XCTAssertTrue(button.accessibilityLabel()?.hasPrefix("Set Alarm: ") ?? false)
    }

    func testOffersCanBeTurnedOff() throws {
        preferences.offersAlarms = false
        let note = try note("Call Anna tomorrow 14:00")
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        note.updateOffer()
        XCTAssertTrue(note.content.offerButton.isHidden)
    }

    // MARK: Links

    func testALinkOpensItsNoteOrMakesIt() throws {
        let shopping = try note("Shopping"), other = try note("[[shopping]] [[Food]]")
        controller.hide(shopping.id)
        XCTAssertTrue(try editor(other).openLink(at: 3))
        XCTAssertNotNil(controller.windows[shopping.id], "a hidden note is shown")
        XCTAssertTrue(try editor(other).openLink(at: 16))
        XCTAssertEqual(controller.store.notes.map(\.text), ["Shopping", "[[shopping]] [[Food]]", "Food"])
        XCTAssertTrue(try editor(other).openLink(at: 16))
        XCTAssertEqual(controller.store.notes.count, 3)
    }

    func testLinksFollowTheTitleWhenTheNoteIsLeft() throws {
        let shopping = try note("Shopping"), other = try note("[[Shopping]]")
        shopping.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        controller.setText("Foo", for: shopping.id)
        XCTAssertEqual(saved(other).text, "[[Shopping]]", "not at every letter")
        controller.setText("Food", for: shopping.id)
        shopping.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertEqual(saved(other).text, "[[Food]]")
        XCTAssertEqual(try editor(other).string, "[[Food]]")
    }

    func testTheMenuListsTheNotesThatLinkHere() throws {
        let shopping = try note("Shopping"), other = try note("Week [[Shopping]]")
        let menu = shopping.makeMenu()
        let links = try XCTUnwrap(menu.item(withTitle: "Linked From")?.submenu)
        XCTAssertEqual(links.items.map(\.title), ["Week Shopping"])
        XCTAssertEqual(links.items[0].representedObject as? String, other.id)
        XCTAssertNil(other.makeMenu().item(withTitle: "Linked From"))
    }

    func testMakingALink() throws {
        let editor = try editor(note("see Food"))
        editor.setSelectedRange(NSRange(location: 4, length: 4))
        editor.makeNoteLink(nil)
        XCTAssertEqual(editor.string, "see [[Food]]")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.makeNoteLink(nil)
        XCTAssertEqual(editor.string, "[[]]see [[Food]]")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 2, length: 0))
    }

    // MARK: Groups

    func testOwnGroups() throws {
        preferences.addGroup()
        let group = try XCTUnwrap(preferences.groups.last)
        XCTAssertEqual(preferences.groups.map(\.title), ["Work", "Home", "New Group"])
        preferences.shownGroup = group.id
        controller.visibility.group = preferences.shownGroup
        controller.visibility.groups = preferences.groups.map(\.id)
        let work = try note("a") { $0.group = "work" }, own = try note("b") { $0.group = group.id }
        XCTAssertEqual([work, own].map { $0.window?.isVisible }, [false, true])
        let menu = own.makeMenu().item(withTitle: "Group: New Group")?.submenu
        XCTAssertEqual(menu?.items.map(\.title), ["None", "Work", "Home", "New Group", "", "Edit Groups…"])
        preferences.groups.removeLast()
        XCTAssertNil(preferences.shownGroup, "a deleted group cannot be the one that is shown")
        XCTAssertNotNil(own.makeMenu().item(withTitle: "Group"))
    }

    func testAnEarlierChoiceOfGroupIsKept() throws {
        let name = "macnotes-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("\"home\"".utf8), forKey: "shownGroup")
        XCTAssertEqual(Preferences(defaults: defaults).shownGroup, "home")
        defaults.set(Data("\"gone\"".utf8), forKey: "shownGroup")
        XCTAssertNil(Preferences(defaults: defaults).shownGroup)
    }

    // MARK: Shortcuts app

    func testActionsForTheShortcutsApp() async throws {
        let id = try await NoteActions.newNote("Shopping", in: controller)
        XCTAssertEqual(controller.store.notes.map(\.text), ["Shopping"])
        try await NoteActions.add("milk", to: id, in: controller)
        XCTAssertEqual(controller.store.notes[0].text, "Shopping\nmilk")
        XCTAssertEqual(try NoteActions.find([id], in: controller).map(\.title), ["Shopping"])
        XCTAssertEqual(try NoteActions.find(matching: "SHOP", in: controller).map(\.id), [id])
        controller.hide(id)
        try await NoteActions.show(id, in: controller)
        XCTAssertNotNil(controller.windows[id])
        controller.change(id) { $0.isLocked = true }
        do {
            try await NoteActions.add("x", to: id, in: controller)
            XCTFail("it is locked")
        } catch { XCTAssertEqual(error as? NoteActions.Problem, .locked) }
        controller.trash(id)
        XCTAssertEqual(try NoteActions.find([id], in: controller).count, 0)
        do {
            try await NoteActions.show(id, in: controller)
            XCTFail("it is in the trash")
        } catch { XCTAssertEqual(error as? NoteActions.Problem, .notFound) }
    }
}
