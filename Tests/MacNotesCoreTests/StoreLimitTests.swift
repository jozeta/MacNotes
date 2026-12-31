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

    /// The app was used before. Without a library all files count as the user's.
    private func usedFixture() throws -> StoreFixture {
        let fixture = StoreFixture(self)
        try FileManager.default.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
        try Data(#"{"version":1,"entries":[]}"#.utf8).write(to: fixture.library)
        return fixture
    }

    private func skipped(_ store: NoteStore) -> Int? {
        store.notices.lazy.compactMap { if case .tooManyFiles(let count) = $0 { count } else { nil } }.first
    }

    func testOnlySoManyNewFilesAreRead() throws {
        let fixture = try usedFixture()
        for number in 0..<20 { try fixture.write("text", "new-\(number)") }
        let store = store(fixture, files: 10)
        try store.load()
        XCTAssertEqual(store.notes.count, 5, "files from elsewhere leave room for the user's own notes")
        XCTAssertEqual(skipped(store), 15)
        store.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.files.path).count, 20, "the others are left alone")
    }

    func testOnlySoMuchTextIsRead() throws {
        let fixture = try usedFixture()
        for number in 0..<10 { try fixture.write(String(repeating: "a", count: 100), "new-\(number)") }
        let store = store(fixture, bytes: 800)
        try store.load()
        XCTAssertEqual(store.notes.count, 4)
        XCTAssertEqual(skipped(store), 6)
    }

    func testTheUsersOwnNotesComeFirst() throws {
        let fixture = try usedFixture(), first = store(fixture, files: 10)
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
        let fixture = try usedFixture(), store = store(fixture, files: 10)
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
        let fixture = try usedFixture(), first = store(fixture)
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
        let fixture = try usedFixture(), first = store(fixture)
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
        let fixture = try usedFixture(), store = store(fixture)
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
        let fixture = try usedFixture(), first = store(fixture, files: 10, bytes: 1000)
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
        let fixture = try usedFixture(), store = store(fixture, files: 10, bytes: 2000)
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
        let fixture = try usedFixture(), store = store(fixture, files: 10)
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

// MARK: Whose the notes are

extension StoreLimitTests {
    func testWithoutALibraryAllNotesAreTheUsers() throws {
        let fixture = StoreFixture(self)
        for number in 0..<10 { try fixture.write("text", "note-\(number)") }
        let store = store(fixture, files: 10)
        try store.load()
        XCTAssertEqual(store.notes.count, 10, "only the notes were restored from a backup")
        XCTAssertNil(skipped(store))
    }

    /// What can be read of the library still says whose the notes are.
    func testADamagedLibraryDoesNotGiveFilesFromElsewhereMoreRoom() throws {
        let fixture = try usedFixture(), first = store(fixture, files: 10)
        try first.load()
        let own = (0..<4).map { first.create(text: "own text \($0)", color: pink, position: .desktop).id }
        first.flush()
        let text = try String(contentsOf: fixture.library, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "\"position\"", with: "\"other\"").utf8).write(to: fixture.library)
        for number in 0..<20 { try fixture.write("", "0-new-\(number)") }
        let second = store(fixture, files: 10)
        try second.load()
        XCTAssertTrue(second.notices.contains(.libraryDamaged))
        XCTAssertTrue(Set(second.notes.map(\.id)).isSuperset(of: own))
        XCTAssertEqual(second.notes.count, 9)
    }

    func testANoteThatThePersonPinnedIsTheirs() throws {
        let fixture = try usedFixture()
        for number in 0..<3 { try fixture.write("longer text", "new-\(number)") }
        let first = store(fixture, files: 10)
        try first.load()
        first.update("new-1") { _ in }
        first.update("new-2") { $0.isPinned = true }
        first.flush()
        for number in 0..<20 { try fixture.write("", "0-new-\(number)") }
        let second = store(fixture, files: 10)
        try second.load()
        XCTAssertTrue(second.notes.contains { $0.id == "new-2" })
        XCTAssertFalse(second.notes.contains { $0.id == "new-1" }, "nothing was changed")
    }

    func testLoadedNotesKeepFollowingTheirFiles() throws {
        let fixture = try usedFixture()
        for number in 0..<5 { try fixture.write("some text", "new-\(number)") }
        let store = store(fixture, files: 10)
        try store.load()
        for number in 0..<3 { try fixture.write("", "0-small-\(number)") }
        store.reloadChangedFiles()
        XCTAssertEqual(skipped(store), 3)
        for number in 0..<5 { try fixture.write("changed text", "new-\(number)") }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), Array(repeating: "changed text", count: 5))
    }

    func testAnOwnNoteThatCanBeReadAgainAlwaysHasAPlace() throws {
        let fixture = try usedFixture(), first = store(fixture, files: 10)
        try first.load()
        let id = first.create(text: "own", color: pink, position: .desktop).id
        first.flush()
        for number in 0..<5 { try fixture.write("text", "new-\(number)") }
        try fixture.setPermissions(0, fixture.file(id))
        let second = store(fixture, files: 10)
        try second.load()
        XCTAssertEqual(second.notes.count, 5)
        try fixture.setPermissions(0o600, fixture.file(id))
        second.reloadChangedFiles()
        XCTAssertEqual(second.notes.first { $0.id == id }?.color, pink)
    }

    /// Editors on Windows write three bytes before the text, which are not a part of it.
    func testARenamedFileWithAByteOrderMarkIsFound() throws {
        let fixture = try usedFixture()
        try fixture.write(Data([0xEF, 0xBB, 0xBF]) + Data("text".utf8), "old")
        let store = store(fixture)
        try store.load()
        try FileManager.default.moveItem(at: fixture.file("old"), to: fixture.file("new"))
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.id), ["new"])
    }

    func testLookingForARenamedFileReadsOnlySoMuch() throws {
        let fixture = try usedFixture(), store = store(fixture, bytes: 100)
        try store.load()
        let id = store.create(text: "0123456789", color: pink, position: .desktop).id
        store.flush()
        for number in 0..<20 { try fixture.write("other text", "0-new-\(number)") }
        try FileManager.default.moveItem(at: fixture.file(id), to: fixture.file("1-Shopping"))
        store.reloadChangedFiles()
        XCTAssertFalse(store.notes.contains { $0.id == "1-Shopping" }, "it would be found after 200 bytes")
        XCTAssertTrue(store.notes.contains { $0.id == id }, "and is kept under its old name")
    }

    func testLoadedNotesFollowTheirFilesWhenTheRoomIsNearlyUsed() throws {
        let fixture = try usedFixture()
        for number in 0..<5 { try fixture.write(String(repeating: "a", count: 90), "new-\(number)") }
        let store = store(fixture, files: 100, bytes: 1000)
        try store.load()
        let changed = String(repeating: "b", count: 95)
        try fixture.write(changed, "new-0")
        for number in 0..<5 { try fixture.write(String(repeating: "c", count: 40), "0-small-\(number)") }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.first { $0.id == "new-0" }?.text, changed)
    }

    /// Sizes are read before the texts, and another app can change the files in between.
    func testFilesThatGrowWhileTheyAreReadStayWithinTheLimits() throws {
        let fixture = try usedFixture()
        for number in 0..<10 { try fixture.write("", "new-\(number)") }
        let store = store(fixture, files: 100, bytes: 1000)
        store.willRead = { file in try? fixture.write(String(repeating: "a", count: 200), file.id) }
        try store.load()
        XCTAssertEqual(store.notes.count, 2, "files from elsewhere get half")
        XCTAssertEqual(skipped(store), 8)
        store.willRead = { _ in }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.count, 2)
    }

    func testLoadedNotesFromElsewhereOnlyGrowInTheirHalf() throws {
        let fixture = try usedFixture()
        for number in 0..<5 { try fixture.write("a", "new-\(number)") }
        let store = store(fixture, files: 100, bytes: 1000)
        try store.load()
        for number in 0..<5 { try fixture.write(String(repeating: "a", count: 190), "new-\(number)") }
        store.reloadChangedFiles()
        XCTAssertLessThanOrEqual(store.notes.reduce(0) { $0 + $1.text.utf8.count }, 500)
        XCTAssertEqual(skipped(store), 3)
    }

    func testManyFilesWithOtherNamesAreComparedInTime() throws {
        let fixture = try usedFixture(), store = store(fixture, files: 6000)
        for number in 0..<3000 { try fixture.write("a", "old-\(number)") }
        try store.load()
        for number in 0..<3000 {
            try FileManager.default.removeItem(at: fixture.file("old-\(number)"))
            try fixture.write("b", "new-\(number)")
        }
        XCTAssertLessThan(ContinuousClock().measure { store.reloadChangedFiles() }, .seconds(1.5) * slowness)
        XCTAssertEqual(store.notes.count, 3000)
    }

    func testNotesWithTheSameTextAreAllFoundUnderTheirNewNames() throws {
        let fixture = try usedFixture(), store = store(fixture)
        for number in 0..<3 { try fixture.write("same", "old-\(number)") }
        try store.load()
        for number in 0..<3 {
            try FileManager.default.moveItem(at: fixture.file("old-\(number)"), to: fixture.file("new-\(number)"))
        }
        store.reloadChangedFiles()
        XCTAssertEqual(Set(store.notes.map(\.id)), ["new-0", "new-1", "new-2"])
    }

    /// Otherwise files that come and go fill library.json until nothing can be saved.
    func testLeftOutFilesFromElsewhereDoNotStayInTheLibrary() throws {
        let fixture = try usedFixture()
        for round in 0..<4 {
            for number in 0..<5 { try fixture.write(String(repeating: "a", count: 10 - round), "\(round)-\(number)") }
            let store = store(fixture, files: 10)
            try store.load()
            store.create(text: "own \(round)", color: pink, position: .desktop)
            store.flush()
        }
        let entries = try LibraryFile(data: Data(contentsOf: fixture.library)).entries
        XCTAssertEqual(entries.filter { $0.isFromElsewhere == true }.count, 5)
        XCTAssertEqual(entries.count, 9)
    }

    func testFilesThatAreTooLargeByThemselvesTakeNoRoom() throws {
        let fixture = try usedFixture(), first = store(fixture)
        try first.load()
        let id = first.create(text: "own", color: pink, position: .desktop).id
        first.flush()
        try fixture.write(String(repeating: "a", count: NoteFile.maximumSize + 1), id)
        try fixture.write("text", "new")
        let second = store(fixture)
        try second.load()
        XCTAssertEqual(second.notes.map(\.id), ["new"])
        XCTAssertEqual(second.notices, [.unreadableFile(id + ".md")])
    }

    func testAFileWithoutRoomIsNotCalledUnreadable() throws {
        let fixture = try usedFixture()
        try fixture.write("", "new-0")
        try fixture.write(String(repeating: "a", count: 200), "new-1")
        try fixture.write(String(repeating: "a", count: 200), "new-2")
        let store = store(fixture, files: 100, bytes: 1000)
        store.willRead = { file in
            if file.id != "new-0" { try? fixture.write(String(repeating: "b", count: 400), file.id) }
        }
        try store.load()
        XCTAssertEqual(store.notes.count, 2)
        XCTAssertEqual(store.notices, [.tooManyFiles(1)])
    }

    func testAReloadCountsWhatItReallyReads() throws {
        let fixture = try usedFixture(), store = store(fixture, files: 100, bytes: 1000)
        try store.load()
        for number in 0..<5 { try fixture.write("", "new-\(number)") }
        store.willRead = { file in try? fixture.write(String(repeating: "a", count: 200), file.id) }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.count, 2)
        XCTAssertEqual(store.notices, [.tooManyFiles(3)])
    }
}
