import XCTest
@testable import MacNotesCore

/// Lock, transparency and own groups.
@MainActor
final class NewPropertiesTests: XCTestCase {
    func testTheyAreSaved() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let id = first.create(text: "- [x] a", color: .yellow, position: .desktop).id
        var done = NoteLabel(id: "done", name: "Done", color: .yellow)
        done.trigger = .allTicked
        first.update(id) {
            $0.isLocked = true
            $0.isTransparent = true
            $0.group = "my group"
            $0.desktop = "A-B"
            $0.textChanged(from: "- [ ] a", labels: [done], defaults: NoteTraits(), now: fixture.now)
        }
        first.flush()
        XCTAssertEqual(try fixture.loadedStore().notes, first.notes)
        XCTAssertEqual(first.notes[0].label, "done")
    }

    func testACopyDoesNotGetTheAlarmOfTheOriginal() throws {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow), done = NoteLabel(id: "done", name: "Done", color: .yellow)
        waiting.alarm = .in15Minutes
        done.trigger = .allTicked
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        store.labelRules = { ([waiting, done], NoteTraits()) }
        let id = store.create(text: "- [ ] a", color: .yellow, position: .desktop).id
        store.update(id) { $0.setLabel(waiting, defaults: NoteTraits(), now: fixture.now) }
        let early = try XCTUnwrap(store.duplicate(id))
        for text in ["- [x] a", "- [ ] a"] { store.setText(text, for: early.id) }
        XCTAssertNil(store.notes.first { $0.id == early.id }?.alarm)
        store.trash(early.id)
        store.setText("- [x] a", for: id)
        let copy = try XCTUnwrap(store.duplicate(id))
        store.setText("- [ ] a", for: copy.id)
        store.setText("- [ ] a", for: id)
        let original = store.notes.first { $0.id == id }, second = store.notes.first { $0.id == copy.id }
        XCTAssertEqual([original?.label, second?.label], ["waiting", "waiting"])
        XCTAssertNotNil(original?.alarm)
        XCTAssertNil(second?.alarm)
    }

    func testANoteOfADeletedGroupIsAlwaysShown() {
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        note.group = "home"
        XCTAssertFalse(note.isShown(in: "work", of: ["work", "home"]))
        XCTAssertTrue(note.isShown(in: "home", of: ["work", "home"]))
        XCTAssertTrue(note.isShown(in: "work", of: ["work"]))
        XCTAssertTrue(note.isShown(in: "gone", of: ["home"]), "a group that is gone hides nothing")
        XCTAssertTrue(note.isShown(in: nil, of: ["home"]))
    }

    func testGroupsOfOlderVersionsKeepTheirIds() throws {
        XCTAssertEqual(NoteGroup.standard.map(\.id), ["work", "home"])
        let traits = try JSONDecoder().decode(NoteTraits.self, from: Data("{\"group\":\"work\"}".utf8))
        XCTAssertEqual(traits.group, "work")
    }
}
