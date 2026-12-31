import XCTest
@testable import MacNotesCore

@MainActor
final class NoteStoreTests: XCTestCase {
    func testANoteSurvivesARestart() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let frame = CGRect(x: 1, y: 2, width: 300, height: 200)
        let note = store.create(text: "Å **b**\n", color: RGB(hex: 0x123456), position: .desktop, frame: frame)
        store.update(note.id) { $0.displays = [CGRect(x: 0, y: 0, width: 1400, height: 800)] }
        XCTAssertTrue(store.hasUnsavedChanges)
        store.flush()
        XCTAssertFalse(store.hasUnsavedChanges)
        XCTAssertEqual(try fixture.read(note.id), "Å **b**\n")
        XCTAssertEqual(try fixture.loadedStore().notes, store.notes)
        XCTAssertNotNil(note.id.wholeMatch(of: try Regex("2026-12-30-[0-9a-f]{8}")), note.id)
    }

    func testOnlyTheTextChangesTheModifiedDate() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let note = store.create(text: "a", color: .yellow, position: .onTop)
        let start = fixture.now
        fixture.now += 60
        store.update(note.id) { $0.position = .normal }
        store.setText("a", for: note.id)
        XCTAssertEqual(store.notes[0].modified, start)
        XCTAssertEqual(store.notes[0].position, .normal)
        store.setText("b", for: note.id)
        XCTAssertEqual(store.notes[0].modified, fixture.now)
    }

    func testAFileWithoutAnEntryBecomesAHiddenNote() throws {
        let fixture = StoreFixture(self)
        try fixture.write("hello", "From elsewhere")
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes.map(\.id), ["From elsewhere"])
        XCTAssertEqual(store.notes[0].text, "hello")
        XCTAssertEqual(store.notes[0].state, .hidden)
        XCTAssertEqual(store.notes[0].color, .yellow)
        XCTAssertEqual(store.notices, [])
    }

    func testAnEntryWithoutAFileIsDropped() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let gone = store.create(text: "a", color: .yellow, position: .onTop)
        let kept = store.create(text: "b", color: .yellow, position: .onTop)
        store.flush()
        try FileManager.default.removeItem(at: fixture.file(gone.id))
        XCTAssertEqual(try fixture.loadedStore().notes.map(\.id), [kept.id])
    }

    func testAnUnreadableLibraryIsSetAsideAndRebuilt() throws {
        for content in ["{ broken", "{\"version\": 99, \"entries\": []}"] {
            let fixture = StoreFixture(self)
            try fixture.write("hello", "a")
            try Data(content.utf8).write(to: fixture.library)
            let store = try fixture.loadedStore()
            XCTAssertEqual(store.notices, [.libraryReset])
            XCTAssertEqual(store.notes.map(\.state), [.hidden])
            let aside = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path)
                .filter { $0.hasPrefix("library-unreadable-") }
            XCTAssertEqual(aside.count, 1)
            XCTAssertEqual(try String(contentsOf: fixture.folder.appending(path: aside[0]), encoding: .utf8), content)
            store.flush()
            XCTAssertEqual(try fixture.loadedStore().notices, [])
        }
    }

    /// One damaged value must not cost the others anything.
    func testOnlyTheDamagedPartOfALibraryIsReset() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore(), color = RGB(hex: 0x123456)
        let ids = ["a", "b", "c", "d"].map { first.create(text: $0, color: color, position: .onTop).id }
        for id in ids { first.update(id) { $0.isPinned = true } }
        first.flush()
        var library = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.library)) as? [String: Any])
        var entries = try XCTUnwrap(library["entries"] as? [[String: Any]])
        for index in entries.indices {
            switch entries[index]["id"] as? String {
            case ids[1]: entries[index]["position"] = "sideways"
            case ids[2]: entries[index]["id"] = 7
            case ids[3]: entries[index]["state"] = nil
            default: break
            }
        }
        library["entries"] = entries + ["not an entry"]
        let damaged = try JSONSerialization.data(withJSONObject: library)
        try damaged.write(to: fixture.library)

        let store = try fixture.loadedStore()
        func note(_ index: Int) -> Note? { store.notes.first { $0.id == ids[index] } }
        XCTAssertEqual(store.notices, [.libraryDamaged])
        XCTAssertEqual(note(0), first.notes[0])
        XCTAssertEqual(note(1)?.position, .desktop)
        XCTAssertEqual(note(1)?.color, color)
        XCTAssertEqual(note(1)?.isPinned, true)
        XCTAssertEqual(note(2)?.text, "c")
        XCTAssertEqual(note(2)?.state, .hidden)
        XCTAssertEqual(note(3)?.state, .hidden, "it may have been in the trash")
        XCTAssertEqual(note(3)?.color, color)
        let aside = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path).filter { $0.hasPrefix("library-unreadable-") }
        XCTAssertEqual(try aside.map { try Data(contentsOf: fixture.folder.appending(path: $0)) }, [damaged])
        XCTAssertEqual(try Data(contentsOf: fixture.library), damaged, "there until the new one is saved")
        store.flush()
        XCTAssertEqual(try fixture.loadedStore().notices, [], "told once")
    }

    func testWhatDependsOnADamagedValueIsResetWithIt() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let id = first.create(text: "a", color: .yellow, position: .desktop).id
        first.update(id) {
            $0.setAlarm(fixture.now)
            $0.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        }
        XCTAssertEqual(first.notes[0].position, .onTop)
        first.flush()
        var library = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.library)) as? [String: Any])
        var entries = try XCTUnwrap(library["entries"] as? [[String: Any]])
        entries[0]["alarm"] = "soon"
        entries[0]["app"] = 1
        entries[0]["alarmMinutes"] = 600
        library["entries"] = entries
        try JSONSerialization.data(withJSONObject: library).write(to: fixture.library)
        let note = try XCTUnwrap(fixture.loadedStore().notes.first)
        XCTAssertNil(note.ringsAt)
        XCTAssertNil(note.alarmMinutes)
        XCTAssertEqual(note.position, .desktop)
        XCTAssertFalse(note.isOnTopForApp)
    }

    func testAReminderWithADamagedTimeStillRingsIfItsSnoozeOrRepeatIsKnown() throws {
        for isSnoozed in [true, false] {
            let fixture = StoreFixture(self), first = try fixture.loadedStore(), snooze = fixture.now + 600
            let id = first.create(text: "a", color: .yellow, position: .desktop).id
            first.update(id) {
                $0.setAlarm(fixture.now)
                $0.alarmRepeat = .daily
                if isSnoozed { $0.snoozedUntil = snooze }
            }
            let minutes = try XCTUnwrap(first.notes[0].alarmMinutes)
            first.flush()
            var library = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.library)) as? [String: Any])
            var entries = try XCTUnwrap(library["entries"] as? [[String: Any]])
            entries[0]["alarm"] = "soon"
            library["entries"] = entries
            try JSONSerialization.data(withJSONObject: library).write(to: fixture.library)
            let note = try XCTUnwrap(fixture.loadedStore().notes.first), alarm = try XCTUnwrap(note.alarm)
            XCTAssertEqual(note.alarmRepeat, .daily)
            XCTAssertEqual(note.alarmMinutes, minutes)
            if isSnoozed {
                XCTAssertEqual(note.ringsAt, snooze)
            } else {
                XCTAssertGreaterThan(alarm, .now)
                let time = Calendar.current.dateComponents([.hour, .minute], from: alarm)
                XCTAssertEqual(time.hour, minutes / 60 % 24)
                XCTAssertEqual(time.minute, minutes % 60)
            }
        }
    }

    func testAFileThatIsNotUTF8IsLeftAlone() throws {
        let fixture = StoreFixture(self), latin1 = Data([0x52, 0xE4, 0x70, 0x61])
        let first = try fixture.loadedStore()
        let note = first.create(text: "a", color: RGB(hex: 0x123456), position: .onTop)
        first.flush()
        try fixture.write(latin1, note.id)

        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes, [])
        XCTAssertEqual(store.notices, [.unreadableFile(note.id + ".md")])
        _ = store.create(text: "b", color: .yellow, position: .onTop)
        store.flush()
        XCTAssertEqual(try Data(contentsOf: fixture.file(note.id)), latin1)

        try fixture.write("fixed", note.id)
        XCTAssertEqual(try fixture.loadedStore().notes.first { $0.id == note.id }?.color, RGB(hex: 0x123456))
    }

    func testLoadingDoesNotChangeAFile() throws {
        let fixture = StoreFixture(self), windows = "\u{FEFF}# A\r\nb\r\n"
        try fixture.write(windows, "a")
        let store = try fixture.loadedStore()
        store.update("a") { $0.position = .normal }
        store.flush()
        XCTAssertEqual(try Data(contentsOf: fixture.file("a")), Data(windows.utf8))
    }

    func testEntriesCannotPointOutsideTheFolder() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let note = first.create(text: "a", color: .yellow, position: .onTop)
        first.flush()
        let json = try String(contentsOf: fixture.library, encoding: .utf8)
        try Data(json.replacingOccurrences(of: note.id, with: "../secret").utf8).write(to: fixture.library)
        try Data("secret".utf8).write(to: fixture.folder.appending(path: "secret.md"))
        XCTAssertEqual(try fixture.loadedStore().notes.map(\.id), [note.id])
    }

    func testSymbolicLinksAreIgnored() throws {
        let fixture = StoreFixture(self)
        try fixture.write("a", "a")
        let outside = fixture.folder.appending(path: "outside.md")
        try Data("secret".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: fixture.file("link"), withDestinationURL: outside)
        XCTAssertEqual(try fixture.loadedStore().notes.map(\.id), ["a"])
    }

    func testAnUnreadableFolderStopsLoadingAndChangesNothing() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        _ = first.create(text: "a", color: .yellow, position: .onTop)
        first.flush()
        let library = try Data(contentsOf: fixture.library)
        try fixture.setPermissions(0o000, fixture.files)
        let store = fixture.store()
        XCTAssertThrowsError(try store.load())
        store.flush()
        XCTAssertEqual(try Data(contentsOf: fixture.library), library)
    }

    func testAFailedSaveKeepsTheTextAndIsRetried() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let note = store.create(text: "a", color: .yellow, position: .onTop)
        store.flush()
        try fixture.setPermissions(0o500, fixture.files)
        store.setText("b", for: note.id)
        store.flush()
        store.flush()
        XCTAssertTrue(store.hasUnsavedChanges)
        XCTAssertEqual(store.notes[0].text, "b")
        XCTAssertEqual(store.notices.count, 1)
        guard case .saveFailed(note.id, let message)? = store.notices.first else { return XCTFail("\(store.notices)") }
        XCTAssertFalse(message.isEmpty)

        try fixture.setPermissions(0o700, fixture.files)
        store.flush()
        XCTAssertFalse(store.hasUnsavedChanges)
        XCTAssertEqual(store.notices, [])
        XCTAssertEqual(try fixture.read(note.id), "b")
    }
}
