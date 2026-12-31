import XCTest
@testable import MacNotesCore

/// What happens when files change, move or vanish behind the app's back.
@MainActor
final class NoteStoreSafetyTests: XCTestCase {
    private let pink = RGB(hex: 0xFFB3C7)

    private func saved(_ texts: [String], _ fixture: StoreFixture) throws -> (NoteStore, [String]) {
        let store = try fixture.loadedStore()
        let ids = texts.map { store.create(text: $0, color: pink, position: .onTop).id }
        store.flush()
        return (store, ids)
    }

    func testAFileThatCannotBeReadIsNotOverwritten() throws {
        let fixture = StoreFixture(self), (store, ids) = try saved(["a"], fixture)
        try fixture.write("outside", ids[0])
        try fixture.setPermissions(0o000, fixture.file(ids[0]))
        store.setText("mine", for: ids[0])
        store.flush()
        XCTAssertTrue(store.hasUnsavedChanges)
        guard case .saveFailed(ids[0], _)? = store.notices.first else { return XCTFail("\(store.notices)") }
        store.setText("", for: ids[0])
        store.hide(ids[0])
        XCTAssertEqual(store.notes.map(\.state), [.hidden])
        try fixture.setPermissions(0o600, fixture.file(ids[0]))
        XCTAssertEqual(try fixture.read(ids[0]), "outside")
    }

    func testDeletingKeepsAnOutsideVersion() throws {
        for purge in [true, false] {
            let fixture = StoreFixture(self), (store, ids) = try saved(["a"], fixture)
            store.trash(ids[0])
            try fixture.write("outside", ids[0])
            fixture.now += 31 * 86400
            if purge { store.purgeTrash(olderThanDays: 30) } else { store.deletePermanently(ids[0]) }
            XCTAssertEqual(store.notes.map(\.text), ["outside"])
            XCTAssertEqual(store.notes.map(\.state), [.hidden])
            XCTAssertNotEqual(store.notes[0].id, ids[0])
            store.flush()
            XCTAssertEqual(try fixture.loadedStore().notes.map(\.text), ["outside"])
        }
    }

    func testRemovedFilesAreWrittenBack() throws {
        let fixture = StoreFixture(self), (store, _) = try saved(["a", "b"], fixture)
        try FileManager.default.removeItem(at: fixture.files)
        store.reloadChangedFiles()
        XCTAssertTrue(store.hasUnsavedChanges)
        store.flush()
        XCTAssertEqual(Set(try fixture.loadedStore().notes.map(\.text)), ["a", "b"])
    }

    func testARenamedFileIsStillTheSameNote() throws {
        for name in ["Groceries", nil] {
            let fixture = StoreFixture(self), (store, ids) = try saved(["a"], fixture)
            let newID = name ?? ids[0].uppercased()
            try FileManager.default.moveItem(at: fixture.file(ids[0]), to: fixture.file(newID))
            store.setText("mine", for: ids[0])
            store.reloadChangedFiles()
            XCTAssertEqual(store.notes.map(\.id), [newID])
            XCTAssertEqual(store.notes[0].color, pink)
            store.flush()
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.files.path), [newID + ".md"])
            XCTAssertEqual(try fixture.read(newID), "mine")
        }
    }

    func testAMissingNotesFolderKeepsTheColours() throws {
        let fixture = StoreFixture(self), (_, ids) = try saved(["a"], fixture)
        let elsewhere = fixture.folder.appending(path: "elsewhere")
        try FileManager.default.moveItem(at: fixture.files, to: elsewhere)
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notices, [.notesFolderMissing])
        store.create(text: "new", color: .yellow, position: .onTop)
        store.flush()
        try FileManager.default.moveItem(at: elsewhere.appending(path: ids[0] + ".md"), to: fixture.file(ids[0]))
        let note = try fixture.loadedStore().notes.first { $0.id == ids[0] }
        XCTAssertEqual(note?.color, pink)
        XCTAssertEqual(note?.state, .onScreen)
    }

    func testAChangeMadeWhileTheAppWasClosedCountsAsNew() throws {
        let fixture = StoreFixture(self), (_, ids) = try saved(["a", "b"], fixture)
        try fixture.write("changed", ids[0])
        let edited = fixture.now + 3600
        try FileManager.default.setAttributes([.modificationDate: edited], ofItemAtPath: fixture.file(ids[0]).path)
        let notes = try fixture.loadedStore().notes
        XCTAssertEqual(notes.first { $0.id == ids[0] }?.modified, edited)
        XCTAssertEqual(notes.first { $0.id == ids[1] }?.modified, fixture.now)
    }

    func testALinkInPlaceOfAFileIsNeverRead() throws {
        let fixture = StoreFixture(self), (store, ids) = try saved(["a"], fixture)
        let secret = fixture.folder.appending(path: "secret.txt")
        try Data("secret".utf8).write(to: secret)
        try FileManager.default.removeItem(at: fixture.file(ids[0]))
        try FileManager.default.createSymbolicLink(at: fixture.file(ids[0]), withDestinationURL: secret)
        store.setText("mine", for: ids[0])
        store.flush()
        XCTAssertEqual(store.notes.map(\.text), ["mine"])
        XCTAssertEqual(try fixture.read(ids[0]), "mine")
        XCTAssertEqual(try String(contentsOf: secret, encoding: .utf8), "secret")
    }

    /// Another app could swap a note for a link between listing the folder and reading the file.
    func testOnlyRegularFilesAreRead() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-read-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let note = folder.appending(path: "a.md"), link = folder.appending(path: "b.md"), pipe = folder.appending(path: "c.md")
        try Data("å".utf8).write(to: note)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: note)
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        try FileManager.default.createDirectory(at: folder.appending(path: "e.md"), withIntermediateDirectories: true)
        let opened = try OpenFolder(folder)
        XCTAssertEqual(try opened.read("a.md", limit: 10), Data("å".utf8))
        for other in ["b.md", "c.md", "e.md"] { XCTAssertThrowsError(try opened.read(other, limit: 10), other) }
        XCTAssertThrowsError(try opened.read("d.md", limit: 10)) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileReadNoSuchFile)
        }
    }
}
