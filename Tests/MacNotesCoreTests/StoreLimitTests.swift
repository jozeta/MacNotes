import XCTest
@testable import MacNotesCore

/// Another app can put any number of files in the notes folder. The app must still start, with the notes of the user.
@MainActor
final class StoreLimitTests: XCTestCase {
    private let pink = RGB(red: 1, green: 0.5, blue: 0.75)

    private func store(_ fixture: StoreFixture, files: Int = 1000, bytes: Int = 1_000_000, library: Int = 1_000_000) -> NoteStore {
        let store = fixture.store()
        store.limits = StoreLimits(files: files, bytes: bytes, library: library)
        return store
    }

    private func skipped(_ store: NoteStore) -> Int? {
        store.notices.lazy.compactMap { if case .tooManyFiles(let count) = $0 { count } else { nil } }.first
    }

    func testOnlySoManyNewFilesAreRead() throws {
        let fixture = StoreFixture(self)
        for number in 0..<20 { try fixture.write("text", "new-\(number)") }
        let store = store(fixture, files: 10)
        try store.load()
        XCTAssertEqual(store.notes.count, 5, "files from elsewhere leave room for the user's own notes")
        XCTAssertEqual(skipped(store), 15)
        store.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.files.path).count, 20, "the others are left alone")
    }

    func testOnlySoMuchTextIsRead() throws {
        let fixture = StoreFixture(self)
        for number in 0..<10 { try fixture.write(String(repeating: "a", count: 100), "new-\(number)") }
        let store = store(fixture, bytes: 800)
        try store.load()
        XCTAssertEqual(store.notes.count, 4)
        XCTAssertEqual(skipped(store), 6)
    }

    func testTheUsersOwnNotesComeFirst() throws {
        let fixture = StoreFixture(self), first = store(fixture, files: 10)
        try first.load()
        let own = (0..<7).map { first.create(text: "own \($0)", color: pink, position: .desktop).id }
        first.flush()
        for number in 0..<20 { try fixture.write("", "0-new-\(number)") }
        let second = store(fixture, files: 10)
        try second.load()
        XCTAssertTrue(Set(second.notes.map(\.id)).isSuperset(of: own))
        XCTAssertEqual(second.notes.filter { $0.color == pink }.count, 7)
        second.flush()
        XCTAssertEqual(skipped(second), 17)
    }

    func testFilesThatComeLaterAreLimitedToo() throws {
        let fixture = StoreFixture(self), store = store(fixture, files: 10)
        try store.load()
        let id = store.create(text: "own", color: pink, position: .desktop).id
        store.flush()
        for number in 0..<20 { try fixture.write("text", "0-new-\(number)") }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.count, 6)
        XCTAssertTrue(store.notes.contains { $0.id == id })
        XCTAssertEqual(skipped(store), 15)
        for number in 0..<20 { try FileManager.default.removeItem(at: fixture.file("0-new-\(number)")) }
        for note in store.notes where note.id != id {
            store.trash(note.id)
            store.deletePermanently(note.id)
        }
        store.reloadChangedFiles()
        XCTAssertNil(skipped(store), "the message goes when there is room again")
    }

    /// A note that does not fit comes back as it was once there is room.
    func testANoteThatIsNotReadKeepsItsColour() throws {
        let fixture = StoreFixture(self), first = store(fixture)
        try first.load()
        let ids = (0..<4).map { first.create(text: "own \($0)", color: pink, position: .desktop).id }
        first.flush()
        let small = store(fixture, files: 2)
        try small.load()
        XCTAssertEqual(small.notes.count, 2)
        small.create(text: "more", color: .yellow, position: .desktop)
        small.flush()
        let large = store(fixture)
        try large.load()
        XCTAssertEqual(large.notes.filter { $0.color == pink }.map(\.id).sorted(), ids.sorted())
    }

    func testALibraryThatIsTooLargeIsSetAside() throws {
        let fixture = StoreFixture(self), first = store(fixture)
        try first.load()
        first.create(text: "own", color: pink, position: .desktop)
        first.flush()
        let written = try Data(contentsOf: fixture.library)
        let second = store(fixture, library: 100)
        XCTAssertNoThrow(try second.load(), "or the app would never start again")
        XCTAssertEqual(second.notes.map(\.text), ["own"])
        XCTAssertEqual(second.notices, [.libraryReset])
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path)
        let aside = try XCTUnwrap(names.first { $0.hasPrefix("library-unreadable") })
        XCTAssertEqual(try Data(contentsOf: fixture.folder.appending(path: aside)), written)
    }

    func testALibraryThatWouldBeTooLargeIsNotWritten() throws {
        let fixture = StoreFixture(self), store = store(fixture)
        try store.load()
        store.create(text: "own", color: pink, position: .desktop)
        store.flush()
        let written = try Data(contentsOf: fixture.library)
        store.limits.library = 100
        store.create(text: "more", color: pink, position: .desktop)
        store.flush()
        XCTAssertTrue(store.hasUnsavedChanges)
        guard case .librarySaveFailed? = store.notices.first else { return XCTFail("\(store.notices)") }
        XCTAssertEqual(try Data(contentsOf: fixture.library), written)
    }

    /// With the longest names, whatever another app adds.
    func testTheLargestLibraryCanBeReadAgain() throws {
        let limits = StoreLimits(), name = String(repeating: "\u{1}", count: 250)
        let note = Note(id: name, text: "", created: .now, modified: .now, state: .hidden, color: .yellow)
        let hash = LibraryFile.hash(Data())
        let size = try LibraryFile(entries: Array(repeating: LibraryFile.Entry(note, textHash: hash), count: 100)).data().count / 100
        XCTAssertLessThan(size * limits.files, limits.library)
    }

    /// Files from elsewhere are in the library too once it is saved, and must not count as the user's own then.
    func testFilesFromElsewhereNeverPushOutTheUsersNotes() throws {
        let fixture = StoreFixture(self), first = store(fixture, files: 10, bytes: 1000)
        for number in 0..<5 { try fixture.write("a", "0-new-\(number)") }
        try first.load()
        let own = first.create(text: String(repeating: "own ", count: 100), color: pink, position: .desktop).id
        first.flush()
        for number in 0..<5 { try fixture.write(String(repeating: "a", count: 180), "0-new-\(number)") }
        let second = store(fixture, files: 10, bytes: 1000)
        try second.load()
        XCTAssertTrue(second.notes.contains { $0.id == own })
        XCTAssertEqual(second.notes.count, 3)
        second.setText("mine now", for: "0-new-0")
        second.flush()
        try fixture.write("", "0-more")
        let third = store(fixture, files: 2)
        try third.load()
        XCTAssertEqual(Set(third.notes.map(\.id)), [own, "0-new-0"], "what the user writes in is the user's")
    }

    func testFilesThatAreSwappedAllTheTimeDoNotAddUp() throws {
        let fixture = StoreFixture(self), store = store(fixture, files: 10, bytes: 2000)
        try store.load()
        for round in 0..<5 {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: fixture.files.path)) ?? [] {
                try FileManager.default.removeItem(at: fixture.files.appending(path: name))
            }
            for number in 0..<5 { try fixture.write("text \(round) \(number)", "\(round)-\(number)") }
            store.reloadChangedFiles()
        }
        XCTAssertEqual(store.notes.count, 5)
        for note in store.notes {
            for other in store.notes { try fixture.write("", other.id) }
            try fixture.write(String(repeating: "a", count: 900), note.id)
            store.reloadChangedFiles()
        }
        XCTAssertLessThanOrEqual(store.notes.reduce(0) { $0 + $1.text.utf8.count }, 2000)
    }

    func testARenamedNoteIsFoundInAFullFolder() throws {
        let fixture = StoreFixture(self), store = store(fixture, files: 10)
        for number in 0..<5 { try fixture.write("text", "0-new-\(number)") }
        try store.load()
        let id = store.create(text: "own text", color: pink, position: .desktop).id
        store.flush()
        try FileManager.default.moveItem(at: fixture.file(id), to: fixture.file("Shopping"))
        store.reloadChangedFiles()
        store.flush()
        XCTAssertEqual(store.notes.first { $0.id == "Shopping" }?.color, pink)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.file(id).path))
    }
}
