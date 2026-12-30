import XCTest
@testable import MacNotesCore

@MainActor
final class NoteStoreConflictTests: XCTestCase {
    private func saved(_ text: String, _ fixture: StoreFixture) throws -> (NoteStore, String) {
        let store = try fixture.loadedStore()
        let id = store.create(text: text, color: .yellow, position: .onTop).id
        store.flush()
        return (store, id)
    }

    func testAnOutsideChangeIsReloaded() throws {
        let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
        try fixture.write("outside", id)
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), ["outside"])
        XCTAssertEqual(store.notes[0].state, .onScreen)
        store.setText("mine", for: id)
        store.flush()
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(try fixture.read(id), "mine")
    }

    func testBothVersionsAreKeptOnAConflict() throws {
        for reloadFirst in [true, false] {
            let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
            store.setText("mine", for: id)
            store.update(id) {
                $0.position = .onTop
                $0.isOnTopForApp = true
            }
            try fixture.write("outside", id)
            if reloadFirst { store.reloadChangedFiles() }
            store.flush()
            XCTAssertEqual(store.notes.first { $0.id == id }?.text, "mine")
            let other = try XCTUnwrap(store.notes.first { $0.id != id })
            XCTAssertEqual(other.text, "outside")
            XCTAssertEqual(other.state, .hidden)
            XCTAssertEqual(other.position, .desktop, "it does not follow the app")
            XCTAssertEqual(store.notes.count, 2)
            XCTAssertEqual(try fixture.read(id), "mine")
            XCTAssertEqual(try fixture.read(other.id), "outside")
            store.reloadChangedFiles()
            XCTAssertEqual(store.notes.count, 2)
            XCTAssertEqual(try fixture.loadedStore().notes.count, 2)
        }
    }

    func testTheSameChangeOnBothSidesIsNoConflict() throws {
        let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
        store.setText("same", for: id)
        try fixture.write("same", id)
        store.flush()
        XCTAssertEqual(store.notes.count, 1)
    }

    func testAnOutsideVersionThatIsNotTextIsKeptAsAFile() throws {
        let fixture = StoreFixture(self), (store, id) = try saved("a", fixture), latin1 = Data([0xE4])
        try fixture.write(latin1, id)
        store.reloadChangedFiles()
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), ["a"])
        XCTAssertEqual(store.notices, [.unreadableFile(id + ".md")])
        store.setText("mine", for: id)
        store.flush()
        XCTAssertEqual(try fixture.read(id), "mine")
        let others = try FileManager.default.contentsOfDirectory(at: fixture.files, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != id + ".md" }
        XCTAssertEqual(try others.map { try Data(contentsOf: $0) }, [latin1])
    }

    func testARemovedFileKeepsTheNoteAndIsWrittenAgain() throws {
        for removeFolder in [true, false] {
            let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
            try FileManager.default.removeItem(at: removeFolder ? fixture.folder : fixture.file(id))
            store.reloadChangedFiles()
            XCTAssertEqual(store.notes.map(\.text), ["a"])
            store.setText("b", for: id)
            store.flush()
            XCTAssertEqual(store.notices, [])
            XCTAssertEqual(try fixture.loadedStore().notes.map(\.text), ["b"])
        }
    }

    func testOurOwnSavesAreNotOutsideChanges() throws {
        let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
        store.setText("b", for: id)
        store.flush()
        let modified = store.notes[0].modified
        fixture.now += 60
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(store.notes[0].modified, modified)
        XCTAssertFalse(store.hasUnsavedChanges)
    }

    func testANewFileIsPickedUp() throws {
        let fixture = StoreFixture(self), (store, _) = try saved("a", fixture)
        try fixture.write("new", "Dropped in")
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), ["a", "new"])
        XCTAssertEqual(store.notes[1].state, .hidden)
    }

    func testHidingAnEmptiedNoteKeepsAnOutsideVersion() throws {
        let fixture = StoreFixture(self), (store, id) = try saved("a", fixture)
        store.setText("", for: id)
        try fixture.write("outside", id)
        store.hide(id)
        XCTAssertEqual(store.notes.map(\.text), ["outside"])
        XCTAssertEqual(store.notes[0].state, .hidden)
        XCTAssertEqual(try fixture.read(id), "outside")
    }
}
