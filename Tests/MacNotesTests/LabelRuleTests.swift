import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Labels that a note gets by itself.
@MainActor
final class LabelRuleTests: ExtrasTestCase {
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
}
