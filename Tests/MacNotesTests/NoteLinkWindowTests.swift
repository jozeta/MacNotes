import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Links, own groups and the Shortcuts app.
@MainActor
final class NoteLinkWindowTests: ExtrasTestCase {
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

    private func edit(_ note: NoteWindowController, _ text: String) {
        note.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        controller.setText(text, for: note.id)
        note.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    }

    func testATitleAboveALinkDoesNotRewriteTheLink() throws {
        let note = try note("[[Food]]"), other = try self.note("see [[Food]]")
        edit(note, "Week plan\n[[Food]]")
        XCTAssertEqual([saved(note).text, saved(other).text], ["Week plan\n[[Food]]", "see [[Food]]"])
    }

    func testLinksFollowAlsoWhenTheTitleWasEmptyForAWhile() throws {
        let shopping = try note("Shopping"), other = try note("see [[Shopping]]")
        edit(shopping, "")
        edit(shopping, "Food")
        XCTAssertEqual(saved(other).text, "see [[Food]]")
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
        editor.replaceTextFromDisk("- Food\nb")
        editor.setSelectedRange(NSRange(location: 0, length: 7))
        editor.makeNoteLink(nil)
        XCTAssertEqual(editor.string, "- [[Food]]\nb", "the whole line was selected")
        editor.replaceTextFromDisk("see [[Food]]")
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
