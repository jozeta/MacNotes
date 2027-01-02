import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Locked and transparent notes, labels by themselves and offered alarms.
@MainActor
final class NoteExtrasTests: ExtrasTestCase {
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

    /// Each event of the user is a step of its own for undo.
    private func nextEvent() { RunLoop.main.run(until: Date() + 0.02) }

    func testOnlyTicksCanBeUndoneInALockedNote() throws {
        let note = try note("- [ ] a\n- [ ] b"), editor = try editor(note)
        editor.setSelectedRange(NSRange(location: 6, length: 1))
        editor.toggleBold(nil)
        nextEvent()
        note.toggleLock()
        nextEvent()
        editor.toggleCheckbox(at: 0)
        nextEvent()
        editor.toggleCheckbox(at: 12)
        nextEvent()
        let steps = ["- [ ] **a**\n- [ ] b", "- [x] **a**\n- [ ] b", "- [x] **a**\n- [x] b"]
        XCTAssertEqual(saved(note).text, steps[2])
        let undo = try XCTUnwrap(editor.undoManager)
        for _ in 0..<2 {
            for step in [1, 0] {
                undo.undo()
                nextEvent()
                XCTAssertEqual([editor.string, saved(note).text], [steps[step], steps[step]])
            }
            XCTAssertFalse(undo.canUndo, "what was written before the note was locked stays")
            for step in [1, 2] {
                undo.redo()
                nextEvent()
                XCTAssertEqual([editor.string, saved(note).text], [steps[step], steps[step]])
            }
            XCTAssertFalse(undo.canRedo)
        }
        XCTAssertFalse(editor.isEditable)
        // And together with what is written once the note is open again.
        note.toggleLock()
        editor.insertText("c", replacementRange: NSRange(location: editor.length, length: 0))
        nextEvent()
        undo.undo()
        nextEvent()
        XCTAssertEqual(editor.string, steps[2])
        undo.undo()
        XCTAssertEqual(editor.string, steps[1])
    }

    func testATickInALockedNoteIsUndoneWithTheLabelItGave() throws {
        preferences.setTrigger(.allTicked, of: "done")
        let note = try note("- [ ] a") { $0.isLocked = true }, editor = try editor(note)
        editor.toggleCheckbox(at: 0)
        XCTAssertEqual(saved(note).label, "done")
        nextEvent()
        editor.undoManager?.undo()
        XCTAssertEqual(saved(note).text, "- [ ] a")
        XCTAssertNil(saved(note).label)
        nextEvent()
        editor.undoManager?.redo()
        XCTAssertEqual(saved(note).text, "- [x] a")
        XCTAssertEqual(saved(note).label, "done")
    }

    func testHalfComposedCharactersAreKeptWhenTheNoteIsLocked() throws {
        let note = try note("a"), editor = try editor(note)
        editor.setMarkedText("é", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 1, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        note.toggleLock()
        XCTAssertEqual([editor.string, saved(note).text], ["aé", "aé"])
    }

    func testHalfComposedCharactersAreStyledWhenTheNoteIsLocked() throws {
        let note = try note("**a"), editor = try editor(note)
        editor.setMarkedText("é**", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: 3, length: 0))
        note.toggleLock()
        let font = try XCTUnwrap(editor.textStorage?.attribute(.font, at: 3, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
        XCTAssertEqual(saved(note).text, "**aé**")
    }

    func testHalfComposedCharactersAreKeptWhenTextIsAdded() async throws {
        let note = try note("a"), editor = try editor(note)
        editor.setMarkedText("é", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 1, length: 0))
        try await NoteActions.add("b", to: note.id, in: controller)
        XCTAssertEqual([editor.string, saved(note).text], ["aé\nb", "aé\nb"])
    }

    func testHalfComposedCharactersAreKeptWhenTheAppQuits() throws {
        let note = try note("a")
        compose("é", in: try editor(note))
        controller.saveBeforeQuitting()
        XCTAssertEqual(saved(note).text, "aé")
        XCTAssertFalse(controller.store.hasUnsavedChanges)
    }

    func testHalfComposedCharactersAreKeptWhenTheNoteIsHiddenOrTrashed() throws {
        let new = try note(""), old = try note("a"), trashed = try note("")
        for note in [new, old, trashed] { compose("é", in: try editor(note)) }
        controller.hide(new.id)
        controller.hide(old.id)
        controller.trash(trashed.id)
        let texts = [new, old, trashed].map { note in controller.store.notes.first { $0.id == note.id }?.text }
        XCTAssertEqual(texts, ["é", "aé", "é"], "a new note is not empty")
    }

    func testSavingDoesNotInterruptHalfComposedCharacters() throws {
        let note = try note("a"), editor = try editor(note)
        compose("é", in: editor)
        controller.saveNow()
        XCTAssertTrue(editor.hasMarkedText())
    }

    private func compose(_ text: String, in editor: NoteTextView) {
        editor.setMarkedText(
            text, selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: editor.length, length: 0))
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

    func testEachTransparencyLetsMoreThrough() {
        let opacities = NoteTransparency.allCases.map(\.opacity)
        XCTAssertEqual(opacities, opacities.sorted(by: >))
        XCTAssertEqual(NoteTransparency.extraStrong.opacity, 0.35)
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

    func testANoteStaysInFrontWhileItIsUsedWhenItsLabelPutsItOnTheDesktop() async throws {
        preferences.labels[4].traits = NoteTraits(position: .desktop)
        preferences.setTrigger(.allTicked, of: "done")
        let note = try note("- [ ] a") { $0.position = .onTop }
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        var leftTheScreen = false
        let observation = note.panel.observe(\.isVisible, options: .new) { _, change in
            if change.newValue == false { leftTheScreen = true }
        }
        try editor(note).toggleCheckbox(at: 0)
        XCTAssertEqual(saved(note).position, .desktop)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(note.panel.level, .floating, "typing must not go on out of sight")
        XCTAssertFalse(leftTheScreen, "nor go to another app")
        observation.invalidate()
        note.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertLessThan(note.panel.level.rawValue, NSWindow.Level.normal.rawValue)
    }

    func testADesktopNoteStaysBelowOtherAppsWhenItsLabelChanges() async throws {
        preferences.setTrigger(.allTicked, of: "done")
        let note = try note("- [ ] a")
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        try editor(note).toggleCheckbox(at: 0)
        XCTAssertEqual(saved(note).label, "done")
        XCTAssertLessThan(note.panel.level.rawValue, NSWindow.Level.normal.rawValue)
    }

    func testALabelWithADeletedGroupLeavesTheGroupAlone() throws {
        preferences.labels[3].traits = NoteTraits(group: "home")
        preferences.labels[3].trigger = .alarmRings
        preferences.groups.removeAll { $0.id == "home" }
        let note = try note("a") { $0.group = "work" }
        let item = note.makeMenu().item(withTitle: "Label")?.submenu?.item(withTitle: "Waiting")
        note.setLabel(try XCTUnwrap(item))
        XCTAssertEqual(saved(note).label, "waiting")
        XCTAssertEqual(saved(note).group, "work")
        note.setLabel(NSMenuItem())
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(saved(note).label, "waiting")
        XCTAssertEqual(saved(note).group, "work")
        preferences.restoreGroups()
        note.setLabel(NSMenuItem())
        note.setLabel(try XCTUnwrap(note.makeMenu().item(withTitle: "Label")?.submenu?.item(withTitle: "Waiting")))
        XCTAssertEqual(saved(note).group, "home", "it works again")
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

    func testAFoldedNoteShowsNoOffer() throws {
        let note = try note("Call Anna tomorrow 14:00")
        note.offer = DateOffer.find(in: "tomorrow 14:00", now: .now)
        note.toggleFold()
        XCTAssertTrue(note.content.offerButton.isHidden)
        XCTAssertEqual(note.panel.frame.height, 28)
        note.toggleFold()
        XCTAssertFalse(note.content.offerButton.isHidden)
    }

    func testOffersCanBeTurnedOff() throws {
        preferences.offersAlarms = false
        let note = try note("Call Anna tomorrow 14:00")
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        note.updateOffer()
        XCTAssertTrue(note.content.offerButton.isHidden)
    }
}
