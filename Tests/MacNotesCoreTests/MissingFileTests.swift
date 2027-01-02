import XCTest
@testable import MacNotesCore

/// Files that were renamed, moved away or not there yet when the app started.
@MainActor
final class MissingFileTests: XCTestCase {
    private let pink = RGB(red: 1, green: 0.5, blue: 0.75)
    private let day = 86400.0

    private func move(_ fixture: StoreFixture, _ old: String, to new: String) throws {
        try FileManager.default.moveItem(at: fixture.file(old), to: fixture.file(new))
    }

    /// A pink note with a label and an alarm for each text, as they are after a restart.
    private func saved(_ texts: [String], _ fixture: StoreFixture) throws -> [String] {
        let store = try fixture.loadedStore()
        let ids = texts.map { store.create(text: $0, color: pink, position: .onTop).id }
        for id in ids {
            store.setAlarm(fixture.now + 90 * day, for: id)
            store.update(id) { $0.label = "urgent" }
        }
        store.flush()
        return ids
    }

    private func save(_ store: NoteStore) {
        store.create(text: "another", color: .yellow, position: .desktop)
        store.flush()
    }

    private func assertSame(_ note: Note?, _ fixture: StoreFixture, line: UInt = #line) {
        XCTAssertEqual(note?.color, pink, line: line)
        XCTAssertEqual(note?.state, .onScreen, line: line)
        XCTAssertEqual(note?.label, "urgent", line: line)
        XCTAssertNotNil(note?.alarm, line: line)
        XCTAssertEqual(note?.isFromElsewhere, false, line: line)
    }

    private func assertNew(_ note: Note?, line: UInt = #line) {
        XCTAssertEqual(note?.color, .yellow, line: line)
        XCTAssertEqual(note?.state, .hidden, line: line)
        XCTAssertNil(note?.label, line: line)
        XCTAssertNil(note?.alarm, line: line)
        XCTAssertEqual(note?.isFromElsewhere, true, line: line)
    }

    func testAFileRenamedWhileTheAppWasClosedIsStillTheSameNote() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture)
        try move(fixture, ids[0], to: "Shopping")
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes.map(\.id), ["Shopping"])
        assertSame(store.notes.first, fixture)
        store.flush()
        let entries = try LibraryFile(data: Data(contentsOf: fixture.library)).entries
        XCTAssertEqual(entries.map(\.id), ["Shopping"], "the old name is forgotten")
        assertSame(try fixture.loadedStore().notes.first, fixture)
    }

    func testANoteThatComesBackLooksTheSame() throws {
        for (name, isRunning) in [("same", true), ("same", false), ("other", true), ("other", false)] {
            let fixture = StoreFixture(self), ids = try saved(["a"], fixture), away = fixture.folder.appending(path: "away")
            try FileManager.default.moveItem(at: fixture.file(ids[0]), to: away)
            for _ in 0..<3 { save(try fixture.loadedStore()) }
            var store = try fixture.loadedStore()
            XCTAssertFalse(store.notes.contains { $0.id == ids[0] })
            XCTAssertEqual(store.dueAlarms, [])
            let id = name == "same" ? ids[0] : name
            try FileManager.default.moveItem(at: away, to: fixture.file(id))
            if isRunning { store.reloadChangedFiles() } else { store = try fixture.loadedStore() }
            assertSame(store.notes.first { $0.id == id }, fixture)
            store.flush()
            let again = try fixture.loadedStore()
            assertSame(again.notes.first { $0.id == id }, fixture)
            XCTAssertEqual(again.unreadableEntries.count, 0)
        }
    }

    /// The name can be used again for something else.
    func testAnotherTextWithTheNameOfAMissingNoteIsANewNote() throws {
        for isRunning in [true, false] {
            let fixture = StoreFixture(self), ids = try saved(["a"], fixture)
            try FileManager.default.removeItem(at: fixture.file(ids[0]))
            save(try fixture.loadedStore())
            var store = try fixture.loadedStore()
            try fixture.write("something else", ids[0])
            if isRunning { store.reloadChangedFiles() } else { store = try fixture.loadedStore() }
            assertNew(store.notes.first { $0.id == ids[0] })
        }
    }

    func testFilesWithTheSameTextTakeTurns() throws {
        let fixture = StoreFixture(self), ids = try saved(["same", "same"], fixture)
        try move(fixture, ids[0], to: "one")
        try move(fixture, ids[1], to: "two")
        try fixture.write("same", "zero")
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes.filter { $0.color == pink }.map(\.id), ["one", "two"])
        assertNew(store.notes.first { $0.id == "zero" })
        XCTAssertEqual(Set(store.notes.map(\.text)), ["same"])
    }

    func testACopyOfANoteThatIsThereIsANewNote() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture)
        try fixture.write("a", "a copy")
        let store = try fixture.loadedStore()
        assertSame(store.notes.first { $0.id == ids[0] }, fixture)
        assertNew(store.notes.first { $0.id == "a copy" })
    }

    func testAnEmptyFileIsNotTakenForAMissingNote() throws {
        for text in ["", " \n"] {
            let fixture = StoreFixture(self), ids = try saved([text], fixture)
            try move(fixture, ids[0], to: "new")
            assertNew(try fixture.loadedStore().notes.first)
        }
    }

    /// It would be deleted with the trash, although someone has put it back.
    func testAMissingNoteOfTheTrashComesBackAsANewOne() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture), store = try fixture.loadedStore()
        store.trash(ids[0])
        store.flush()
        try move(fixture, ids[0], to: "rescued")
        fixture.now += 40 * day
        let again = try fixture.loadedStore()
        again.purgeTrash(olderThanDays: 30)
        again.flush()
        assertNew(again.notes.first)
        XCTAssertEqual(try fixture.read("rescued"), "a")
    }

    func testAMissingNoteIsForgottenAfterAMonth() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture)
        try FileManager.default.removeItem(at: fixture.file(ids[0]))
        save(try fixture.loadedStore())
        fixture.now += 29 * day
        save(try fixture.loadedStore())
        XCTAssertEqual(try fixture.loadedStore().unreadableEntries.map(\.id), [ids[0]], "the days count from when it was first missed")
        fixture.now += 2 * day
        save(try fixture.loadedStore())
        let entries = try LibraryFile(data: Data(contentsOf: fixture.library)).entries
        XCTAssertFalse(entries.contains { $0.id == ids[0] })
    }

    func testOnlySoManyMissingNotesAreKept() throws {
        let fixture = StoreFixture(self), ids = try saved((0..<30).map { "note \($0)" }, fixture)
        for id in ids { try FileManager.default.removeItem(at: fixture.file(id)) }
        let store = fixture.store()
        store.limits.missing = 10
        try store.load()
        XCTAssertEqual(store.unreadableEntries.count, 10)
        let small = fixture.store()
        small.limits.files = 5
        try small.load()
        XCTAssertEqual(small.unreadableEntries.count, 5, "the library never holds more than the notes that are allowed")
    }

    func testFilesFromElsewhereAreNotKept() throws {
        let fixture = StoreFixture(self)
        _ = try saved(["a"], fixture)
        try fixture.write("b", "new")
        save(try fixture.loadedStore())
        try FileManager.default.removeItem(at: fixture.file("new"))
        XCTAssertEqual(try fixture.loadedStore().unreadableEntries.count, 0)
    }

    /// Another app can know the name of a missing note, but not use it to push out the notes of the user.
    func testAFileWithTheNameOfAMissingNoteGetsNoMoreRoom() throws {
        let fixture = StoreFixture(self), ids = try saved(["a", "own text"], fixture)
        try FileManager.default.removeItem(at: fixture.file(ids[0]))
        let first = try fixture.loadedStore()
        first.setText("own", for: ids[1])
        first.flush()
        try fixture.write(String(repeating: "b", count: 80), ids[0])
        for isRunning in [true, false] {
            let store = fixture.store()
            store.limits = StoreLimits(files: 100, bytes: 100)
            if isRunning {
                let away = fixture.folder.appending(path: "away")
                try FileManager.default.moveItem(at: fixture.file(ids[0]), to: away)
                try store.load()
                try FileManager.default.moveItem(at: away, to: fixture.file(ids[0]))
                store.reloadChangedFiles()
            } else {
                try store.load()
            }
            XCTAssertEqual(store.notes.map(\.text), ["own"])
        }
    }

    func testManyMissingNotesAreFoundInTime() throws {
        let fixture = StoreFixture(self), ids = try saved((0..<1000).map { "note \($0 % 500)" }, fixture)
        for id in ids { try move(fixture, id, to: "new-" + id) }
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes.filter { $0.color == pink }.count, 1000)
    }

    func testTheDayANoteWasFirstMissedIsSavedByItself() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture)
        try FileManager.default.removeItem(at: fixture.file(ids[0]))
        let first = try fixture.loadedStore()
        XCTAssertTrue(first.hasUnsavedChanges)
        first.flush()
        fixture.now += 20 * day
        let second = try fixture.loadedStore()
        XCTAssertFalse(second.hasUnsavedChanges, "nothing is new")
        fixture.now += 20 * day
        let third = try fixture.loadedStore()
        XCTAssertEqual(third.unreadableEntries.count, 0)
    }

    func testAClockThatIsBehindForAWhileDoesNotForgetMissingNotes() throws {
        for isKnown in [true, false] {
            let fixture = StoreFixture(self), ids = try saved(["a"], fixture), lastChange = fixture.now
            try FileManager.default.removeItem(at: fixture.file(ids[0]))
            fixture.now += 100 * day
            if isKnown { try fixture.loadedStore().flush() }
            fixture.now = Date(timeIntervalSinceReferenceDate: 0)
            save(try fixture.loadedStore())
            fixture.now = lastChange + 120 * day
            save(try fixture.loadedStore())
            XCTAssertEqual(try fixture.loadedStore().unreadableEntries.map(\.id), [ids[0]], "known: \(isKnown)")
            fixture.now += 31 * day
            XCTAssertEqual(try fixture.loadedStore().unreadableEntries.count, 0)
        }
    }

    func testADayInTheFutureCountsAsToday() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture), today = fixture.now
        try FileManager.default.removeItem(at: fixture.file(ids[0]))
        fixture.now += 1000 * day
        try fixture.loadedStore().flush()
        fixture.now = today
        try fixture.loadedStore().flush()
        fixture.now += 31 * day
        XCTAssertEqual(try fixture.loadedStore().unreadableEntries.count, 0)
    }

    func testAFileOfTheTrashThatIsPutBackMuchLaterIsNotDeleted() throws {
        let fixture = StoreFixture(self), ids = try saved(["a"], fixture), store = try fixture.loadedStore()
        store.trash(ids[0])
        store.flush()
        let away = fixture.folder.appending(path: "away.md")
        try FileManager.default.moveItem(at: fixture.file(ids[0]), to: away)
        try fixture.loadedStore().flush()
        try FileManager.default.moveItem(at: away, to: fixture.file(ids[0]))
        fixture.now += 40 * day
        let again = try fixture.loadedStore()
        again.purgeTrash(olderThanDays: 30)
        XCTAssertEqual(again.notes.map(\.state), [.hidden])
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.file(ids[0]).path))
    }

    /// The files can still be on their way, in a folder that is synced.
    func testAStartWithoutTheFilesSavesNothingByItselfWhenThatWouldLoseSettings() throws {
        let fixture = StoreFixture(self), ids = try saved(["a", "b", "c"], fixture)
        for id in ids { try FileManager.default.removeItem(at: fixture.file(id)) }
        let small = fixture.store()
        small.limits.missing = 2
        try small.load()
        XCTAssertFalse(small.hasUnsavedChanges)
    }
}
