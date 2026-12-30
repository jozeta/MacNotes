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
}
