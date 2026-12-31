import XCTest
@testable import MacNotes

@MainActor
final class DataFolderTests: XCTestCase {
    func testTheFolderToShowInFinder() throws {
        let data = FileManager.default.temporaryDirectory.appending(path: "macnotes-folder-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: data) }
        let notes = data.appending(path: "Notes")
        XCTAssertEqual(DataFolder.toShow(notes: notes).path, data.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.path), "an empty folder would look like deleted notes")
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        XCTAssertEqual(DataFolder.toShow(notes: notes).path, notes.path)
    }

    /// Another app can put a program, or a link to one, in the place of the folder. Opening it would start it.
    func testTheFolderIsShownAndNotOpened() throws {
        let data = FileManager.default.temporaryDirectory.appending(path: "macnotes-folder-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: data) }
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let notes = data.appending(path: "Notes")
        try FileManager.default.createSymbolicLink(at: notes, withDestinationURL: URL(filePath: "/System/Applications/Calculator.app"))
        var shown: [URL] = []
        DataFolder.show(notes: notes) { shown += $0 }
        XCTAssertEqual(shown.map(\.path), [notes.path], "selected in Finder")
    }
}
