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
            $0.textChanged(from: "- [ ] a", labels: [done], defaults: NoteTraits(), now: fixture.now)
        }
        first.flush()
        XCTAssertEqual(try fixture.loadedStore().notes, first.notes)
        XCTAssertEqual(first.notes[0].label, "done")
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
