import XCTest
@testable import MacNotesCore

/// Another app may be allowed into the notes folder and nowhere else. MacNotes must not be its way out.
@MainActor
final class HostileFolderTests: XCTestCase {
    private let files = FileManager.default

    /// Moves the folder away and puts a link to another one in its place.
    private func replaceWithLink(_ folder: URL, _ fixture: StoreFixture) throws -> URL {
        let elsewhere = fixture.folder.appending(path: "elsewhere")
        try files.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        if files.fileExists(atPath: folder.path) { try files.moveItem(at: folder, to: fixture.folder.appending(path: "away")) }
        try files.createSymbolicLink(at: folder, withDestinationURL: elsewhere)
        return elsewhere
    }

    func testANotesFolderThatBecomesALinkIsNotUsed() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        let other = store.create(text: "b", color: .yellow, position: .desktop).id
        store.flush()
        let elsewhere = try replaceWithLink(fixture.files, fixture)
        for name in [id, other, "more"] { try Data("private".utf8).write(to: elsewhere.appending(path: name + ".md")) }
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), ["a", "b"], "nothing is read")
        store.setText("mine", for: id)
        store.flush()
        XCTAssertTrue(store.hasUnsavedChanges)
        guard case .saveFailed(id, let message)? = store.notices.first else { return XCTFail("\(store.notices)") }
        XCTAssertTrue(message.contains("Notes"), message)
        store.trash(other)
        store.deletePermanently(other)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: elsewhere.path).count, 3)
        for name in [id, other, "more"] {
            XCTAssertEqual(try Data(contentsOf: elsewhere.appending(path: name + ".md")), Data("private".utf8))
        }
        // Once the folder is back, everything is saved.
        try files.removeItem(at: fixture.files)
        try files.moveItem(at: fixture.folder.appending(path: "away"), to: fixture.files)
        store.flush()
        XCTAssertEqual(try fixture.read(id), "mine")
    }

    func testANotesFolderThatIsALinkStopsLoading() throws {
        let fixture = StoreFixture(self)
        try files.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
        _ = try replaceWithLink(fixture.files, fixture)
        XCTAssertThrowsError(try fixture.store().load()) { XCTAssertTrue($0.localizedDescription.contains("Notes"), "\($0)") }
    }

    func testAnImagesFolderIsNotReachedThroughALinkedNotesFolder() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let elsewhere = try replaceWithLink(fixture.files, fixture), images = elsewhere.appending(path: "Images")
        try files.createDirectory(at: images, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: images.appending(path: "a.png"))
        XCTAssertNil(store.imageData("Images/a.png"))
    }

    func testOnlyImagesOfTheAppAreDeletedWithANote() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), images = fixture.files.appending(path: "Images")
        try files.createDirectory(at: images, withIntermediateDirectories: true)
        for name in ["holiday.png", "2026-01-01-0123abcd.png"] { try Data("a".utf8).write(to: images.appending(path: name)) }
        let text = "![](Images/holiday.png) ![](Images/2026-01-01-0123abcd.png)"
        let id = store.create(text: text, color: .yellow, position: .desktop).id
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: images.path), ["holiday.png"])
    }

    /// The folder does not tell capital letters apart, so a note that writes the name differently still uses the image.
    func testAnImageIsKeptForANoteThatWritesItsNameDifferently() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), images = fixture.files.appending(path: "Images")
        try files.createDirectory(at: images, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: images.appending(path: "2026-01-01-0123abcd.png"))
        store.create(text: "![](Images/2026-01-01-0123ABCD.png)", color: .yellow, position: .desktop)
        let id = store.create(text: "![](Images/2026-01-01-0123abcd.png)", color: .yellow, position: .desktop).id
        store.trash(id)
        store.deletePermanently(id)
        fixture.now = .now + 2 * 86400
        store.flush()
        store.removeUnusedImages()
        XCTAssertEqual(try files.contentsOfDirectory(atPath: images.path).count, 1)
    }

    func testAFileThatIsTooLargeIsLeftAlone() throws {
        let fixture = StoreFixture(self)
        try fixture.write("", "large")
        // Takes no room on the disk, but would fill the memory.
        XCTAssertEqual(truncate(fixture.file("large").path, off_t(NoteFile.maximumSize) + 1), 0)
        try fixture.write("a", "small")
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes.map(\.id), ["small"])
        XCTAssertEqual(store.notices, [.unreadableFile("large.md")])
        XCTAssertEqual(truncate(fixture.file("small").path, off_t(NoteFile.maximumSize) + 1), 0)
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.map(\.text), ["a"])
        XCTAssertEqual(store.notices, [.unreadableFile("large.md"), .unreadableFile("small.md")])
        store.setText("mine", for: "small")
        store.flush()
        XCTAssertFalse(store.hasUnsavedChanges, "what was written in the app is saved")
        XCTAssertEqual(try fixture.read("small"), "mine")
        let sizes = try files.contentsOfDirectory(at: fixture.files, includingPropertiesForKeys: [.fileSizeKey])
            .map { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
        XCTAssertEqual(sizes.sorted(), [4, NoteFile.maximumSize + 1, NoteFile.maximumSize + 1], "the large one has a name of its own")
    }

    func testANoteWhoseFileBecameTooLargeCanBeDeleted() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.flush()
        XCTAssertEqual(truncate(fixture.file(id).path, off_t(NoteFile.maximumSize) + 1), 0)
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertEqual(store.notes.count, 0)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: fixture.files.path).count, 1, "the version of the other app is kept")
    }

    /// Some keep it in a synced folder. It is the user's own choice: other apps are only let into the notes folder.
    func testTheLibraryMayBeALinkToAFile() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: RGB(hex: 0x123456), position: .desktop).id
        store.flush()
        let elsewhere = fixture.folder.appending(path: "synced.json")
        try files.moveItem(at: fixture.library, to: elsewhere)
        try files.createSymbolicLink(at: fixture.library, withDestinationURL: elsewhere)
        let again = try fixture.loadedStore()
        XCTAssertEqual(again.notes.first { $0.id == id }?.color, RGB(hex: 0x123456))
        again.update(id) { $0.color = RGB(hex: 0x654321) }
        again.flush()
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: fixture.library.path), elsewhere.path, "it stays a link")
        XCTAssertEqual(try LibraryFile(data: Data(contentsOf: elsewhere)).entries.first?.color, RGB(hex: 0x654321))
        try files.removeItem(at: elsewhere)
        XCTAssertThrowsError(try fixture.store().load(), "its disk may not be there yet: this is no first start")
    }

    func testADamagedLibraryBehindALinkIsReallyCopied() throws {
        let fixture = StoreFixture(self), elsewhere = fixture.folder.appending(path: "synced.json"), damaged = Data("damaged".utf8)
        try files.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
        try damaged.write(to: elsewhere)
        try files.createSymbolicLink(at: fixture.library, withDestinationURL: elsewhere)
        let store = try fixture.loadedStore()
        store.create(text: "a", color: .yellow, position: .desktop)
        store.flush()
        let copy = try XCTUnwrap(files.contentsOfDirectory(atPath: fixture.folder.path).first { $0.hasPrefix("library-unreadable") })
        XCTAssertEqual(try Data(contentsOf: fixture.folder.appending(path: copy)), damaged)
    }

    /// Each path must not be looked for in all the text of all notes.
    func testDeletingANoteWithManyImagesIsFast() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), images = fixture.files.appending(path: "Images")
        try files.createDirectory(at: images, withIntermediateDirectories: true)
        for _ in 0..<4 { store.create(text: String(repeating: "Some words. ", count: 40000), color: .yellow, position: .desktop) }
        let text = (0..<2000).map { String(format: "![](Images/2026-01-01-%08x.png)", $0) }.joined(separator: "\n")
        let id = store.create(text: text, color: .yellow, position: .desktop).id
        store.flush()
        store.trash(id)
        XCTAssertLessThan(ContinuousClock().measure { store.deletePermanently(id) }, .seconds(3))
    }

    /// Otherwise it would be saved, and not be there after the next start.
    func testANoteThatCouldNotBeReadAgainIsNotSaved() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.flush()
        store.setText(String(repeating: "a", count: NoteFile.maximumSize + 1), for: id)
        store.flush()
        XCTAssertTrue(store.hasUnsavedChanges)
        guard case .saveFailed(id, let message)? = store.notices.first else { return XCTFail("\(store.notices)") }
        XCTAssertTrue(message.contains("10 MB"), message)
        XCTAssertEqual(try fixture.read(id), "a")
    }

    /// Opening a pipe waits until something writes to it, which would be for ever.
    func testALibraryThatIsNoFileDoesNotHangTheApp() throws {
        let fixture = StoreFixture(self)
        try files.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: fixture.library, withDestinationURL: URL(filePath: "/dev/zero"))
        XCTAssertThrowsError(try fixture.store().load())
        try files.removeItem(at: fixture.library)
        XCTAssertEqual(mkfifo(fixture.library.path, 0o600), 0)
        XCTAssertThrowsError(try fixture.store().load())
    }

    func testFilesThatDidNotChangeAreNotReadAgain() throws {
        let fixture = StoreFixture(self), text = String(repeating: "å", count: 2_000_000)
        for number in 0..<20 { try fixture.write(text, "\(number)") }
        let store = fixture.store(), clock = ContinuousClock()
        let first = try clock.measure { try store.load() }
        let again = clock.measure { store.reloadChangedFiles() }
        XCTAssertLessThan(again * 10, first)
        try fixture.write("changed", "7")
        store.reloadChangedFiles()
        XCTAssertEqual(store.notes.filter { $0.text == "changed" }.map(\.id), ["7"])
    }

    func testSavingKeepsThePermissionsOfAFile() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.flush()
        try fixture.setPermissions(0o640, fixture.file(id))
        store.setText("b", for: id)
        store.flush()
        XCTAssertEqual(try files.attributesOfItem(atPath: fixture.file(id).path)[.posixPermissions] as? Int, 0o640)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: fixture.files.path), [id + ".md"], "nothing is left behind")
    }
}
