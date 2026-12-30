import XCTest
@testable import MacNotesCore

@MainActor
final class NoteStoreStateTests: XCTestCase {
    private func add(_ text: String, to store: NoteStore) -> String {
        store.create(text: text, style: .standard, position: .onTop).id
    }

    func testHidingKeepsANoteAndShowBringsItBack() throws {
        let store = try StoreFixture(self).loadedStore(), id = add("a", to: store)
        store.hide(id)
        XCTAssertEqual(store.notes[0].state, .hidden)
        store.show(id)
        XCTAssertEqual(store.notes[0].state, .onScreen)
    }

    func testHidingAnEmptyNoteDiscardsItAndItsFile() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), id = add(" \n", to: store)
        store.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.file(id).path))
        store.hide(id)
        XCTAssertEqual(store.notes, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.file(id).path))
        store.flush()
        XCTAssertEqual(try fixture.loadedStore().notes, [])
    }

    func testTrashAndRestore() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), id = add("a", to: store)
        store.trash(id)
        XCTAssertEqual(store.notes[0].state, .trashed(fixture.now))
        store.show(id)
        store.hide(id)
        XCTAssertEqual(store.notes[0].state, .trashed(fixture.now), "only restore takes a note out of the trash")
        store.flush()
        XCTAssertEqual(try fixture.loadedStore().notes[0].state, .trashed(fixture.now))
        store.restore(id)
        XCTAssertEqual(store.notes[0].state, .hidden)
    }

    func testOnlyTrashedNotesCanBeDeleted() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), id = add("a", to: store)
        store.flush()
        store.deletePermanently(id)
        XCTAssertEqual(store.notes.count, 1)
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertEqual(store.notes, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.file(id).path))
        store.flush()
        XCTAssertEqual(try fixture.loadedStore().notes, [])
    }

    func testANoteThatCannotBeDeletedStaysInTheTrash() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), id = add("a", to: store)
        store.flush()
        store.trash(id)
        try fixture.setPermissions(0o500, fixture.files)
        store.deletePermanently(id)
        XCTAssertEqual(store.notes.map(\.id), [id])
        XCTAssertEqual(store.notices.count, 1)
    }

    func testPurgeRemovesOnlyOldTrash() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), today = fixture.now
        let old = add("old", to: store), recent = add("recent", to: store), kept = add("kept", to: store)
        fixture.now = today - 31 * 86400
        store.trash(old)
        fixture.now = today - 29 * 86400
        store.trash(recent)
        fixture.now = today
        store.purgeTrash(olderThanDays: nil)
        XCTAssertEqual(store.notes.count, 3)
        store.purgeTrash(olderThanDays: 30)
        XCTAssertEqual(store.notes.map(\.id), [recent, kept])
    }

    func testDuplicate() throws {
        let store = try StoreFixture(self).loadedStore()
        let note = store.create(text: "a", style: NoteStyle(theme: .cartoon), position: .desktop)
        store.hide(note.id)
        let copy = try XCTUnwrap(store.duplicate(note.id))
        XCTAssertNotEqual(copy.id, note.id)
        XCTAssertEqual(copy.text, "a")
        XCTAssertEqual(copy.style, note.style)
        XCTAssertEqual(copy.position, .desktop)
        XCTAssertEqual(copy.state, .onScreen)
        XCTAssertNil(store.duplicate("missing"))
    }

    func testFiltersAndOrder() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        var ids: [String] = []
        for text in ["shown", "hidden", "trashed"] {
            fixture.now += 1
            ids.append(add(text, to: store))
        }
        store.hide(ids[1])
        store.trash(ids[2])
        XCTAssertEqual(store.notes(in: .all).map(\.text), ["hidden", "shown"])
        XCTAssertEqual(store.notes(in: .onScreen).map(\.text), ["shown"])
        XCTAssertEqual(store.notes(in: .hidden).map(\.text), ["hidden"])
        XCTAssertEqual(store.notes(in: .trash).map(\.text), ["trashed"])
        fixture.now += 1
        store.setText("shown again", for: ids[0])
        XCTAssertEqual(store.notes(in: .all).map(\.text), ["shown again", "hidden"])
    }

    func testSearchIgnoresCaseAndAccents() throws {
        let store = try StoreFixture(self).loadedStore()
        _ = add("# Lista\nRäpa vägen", to: store)
        for query in ["rapa", "RÄPA", " vagen ", ""] { XCTAssertEqual(store.notes(in: .all, matching: query).count, 1, query) }
        XCTAssertEqual(store.notes(in: .all, matching: "garage"), [])
        XCTAssertEqual(store.notes(in: .hidden, matching: "rapa"), [])
    }
}
