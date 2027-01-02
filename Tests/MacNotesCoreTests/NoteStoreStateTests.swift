import XCTest
@testable import MacNotesCore

@MainActor
final class NoteStoreStateTests: XCTestCase {
    private func add(_ text: String, to store: NoteStore) -> String {
        store.create(text: text, color: .yellow, position: .onTop).id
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
        let note = store.create(text: "a", color: RGB(hex: 0x123456), position: .desktop)
        store.hide(note.id)
        let copy = try XCTUnwrap(store.duplicate(note.id))
        XCTAssertNotEqual(copy.id, note.id)
        XCTAssertEqual(copy.text, "a")
        XCTAssertEqual(copy.color, note.color)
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

    /// Words are found as the note shows them.
    func testSearchFindsWordsWithSymbolsBetweenThem() throws {
        let store = try StoreFixture(self).loadedStore()
        _ = add("# Lista\n- [ ] Köp **färsk** mjölk i [butiken](https://e.org/shop) nu, se [[Recept]] `a*b`\n2 * 3", to: store)
        for query in ["köp färsk mjölk", "FARSK MJOLK I", "butiken nu", "se recept", "recept a*b", "**färsk** mjölk", "shop) nu", "2 * 3"] {
            XCTAssertEqual(store.notes(in: .all, matching: query).count, 1, query)
        }
        for query in ["färsk i", "lista köp", "färsk, mjölk", "butiken https"] {
            XCTAssertEqual(store.notes(in: .all, matching: query).count, 0, query)
        }
    }

    /// Files from elsewhere may be left out when there are too many, but not what the user chose to keep.
    func testOnlyWhatTheUserDoesMakesANoteTheirs() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        first.create(text: "own", color: .yellow, position: .desktop)
        first.flush()
        try fixture.write("text", "restored")
        try fixture.write("text", "labelled")
        let store = try fixture.loadedStore()
        store.trash("restored")
        store.restore("restored")
        store.update("labelled", byUser: false) { $0.label = "label" }
        func isFromElsewhere(_ id: String) -> Bool? { store.notes.first { $0.id == id }?.isFromElsewhere }
        XCTAssertEqual(isFromElsewhere("restored"), false)
        XCTAssertEqual(isFromElsewhere("labelled"), true)
        store.update("labelled") { $0.isPinned = true }
        XCTAssertEqual(isFromElsewhere("labelled"), false)
    }

    func testANoteThatCanBeReadAgainIsNotTakenForARenamedOne() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let one = first.create(text: "same", color: .yellow, position: .desktop).id
        let other = first.create(text: "same", color: RGB(red: 1, green: 0, blue: 0), position: .desktop).id
        first.flush()
        try fixture.setPermissions(0, fixture.file(other))
        let store = try fixture.loadedStore()
        try fixture.setPermissions(0o600, fixture.file(other))
        try FileManager.default.removeItem(at: fixture.file(one))
        store.reloadChangedFiles()
        store.flush()
        let again = try fixture.loadedStore()
        XCTAssertEqual(Set(again.notes.map(\.id)), [one, other])
        XCTAssertEqual(again.notes.first { $0.id == other }?.color, RGB(red: 1, green: 0, blue: 0))
        XCTAssertEqual(again.notes.first { $0.id == one }?.color, .yellow)
    }

    func testANoteWithTheNameOfAnUnreadableOneKeepsItsLook() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let one = first.create(text: "one", color: .yellow, position: .desktop).id
        let other = first.create(text: "other", color: RGB(red: 1, green: 0, blue: 0), position: .desktop).id
        first.flush()
        try fixture.write(Data([0xFF, 0xFE, 0xFF]), other)
        let store = try fixture.loadedStore()
        try FileManager.default.removeItem(at: fixture.file(other))
        try FileManager.default.moveItem(at: fixture.file(one), to: fixture.file(other))
        store.reloadChangedFiles()
        XCTAssertEqual(store.notices, [], "the file can be read now")
        store.flush()
        let again = try fixture.loadedStore()
        XCTAssertEqual(again.notes.map(\.id), [other])
        XCTAssertEqual(again.notes.first?.text, "one")
        XCTAssertEqual(again.notes.first?.color, .yellow)
    }

    /// Those that were left out can be so many that nothing else is read.
    func testARenamedNoteIsFoundBehindNotesThatWereLeftOut() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        for _ in 0..<5 { first.create(text: String(repeating: "a", count: 500), color: .yellow, position: .desktop) }
        let id = first.create(text: "small", color: RGB(red: 1, green: 0, blue: 0), position: .desktop).id
        first.flush()
        let store = fixture.store()
        store.limits = StoreLimits(files: 100, bytes: 1000, library: 1_000_000)
        try store.load()
        XCTAssertEqual(store.notes.count, 2)
        store.setText("small and new", for: id)
        try FileManager.default.moveItem(at: fixture.file(id), to: fixture.file("Shopping"))
        store.reloadChangedFiles()
        XCTAssertTrue(store.notes.contains { $0.id == "Shopping" && $0.text == "small and new" })
        XCTAssertFalse(store.notes.contains { $0.id == id })
    }

    /// Some disks tell capital letters apart. To run it, set MACNOTES_TEST_DIR to a folder on one.
    func testAnUnreadableFileWithTheNameInOtherLettersIsStillReported() throws {
        let fixture = StoreFixture(self)
        try fixture.write("text", "Shopping")
        try fixture.write(Data([0xFF, 0xFE, 0xFF]), "shopping")
        guard try FileManager.default.contentsOfDirectory(atPath: fixture.files.path).count == 2 else {
            throw XCTSkip("this disk does not")
        }
        let store = try fixture.loadedStore()
        try FileManager.default.removeItem(at: fixture.file("Shopping"))
        store.reloadChangedFiles()
        XCTAssertEqual(store.notices, [.unreadableFile("shopping.md")])
    }
}
