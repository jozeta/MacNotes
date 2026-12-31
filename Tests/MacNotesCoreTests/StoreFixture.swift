import XCTest
@testable import MacNotesCore

/// A data folder of its own for each test, removed afterwards.
@MainActor
final class StoreFixture {
    /// Another folder can be on a disk that tells capital letters apart.
    private static let parent = ProcessInfo.processInfo.environment["MACNOTES_TEST_DIR"].map { URL(filePath: $0) }
        ?? FileManager.default.temporaryDirectory
    let folder = parent.appending(path: "macnotes-\(UUID().uuidString)")
    var now = Date(timeIntervalSince1970: 1_798_643_176)
    var files: URL { folder.appending(path: "Notes") }
    var library: URL { folder.appending(path: "library.json") }

    init(_ test: XCTestCase) {
        let folder = folder
        test.addTeardownBlock {
            for path in [folder.appending(path: "Notes").path, folder.path] {
                try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
            }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func store() -> NoteStore {
        let store = NoteStore(folder: folder, now: { self.now })
        // Tests must not fill the user's Trash.
        store.discardFile = { try FileManager.default.removeItem(at: $0) }
        return store
    }

    func loadedStore() throws -> NoteStore {
        let store = store()
        try store.load()
        return store
    }

    func file(_ id: String) -> URL { files.appending(path: id + ".md") }
    func read(_ id: String) throws -> String { try String(contentsOf: file(id), encoding: .utf8) }

    func write(_ data: Data, _ id: String) throws {
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try data.write(to: file(id))
    }

    func write(_ text: String, _ id: String) throws { try write(Data(text.utf8), id) }

    func setPermissions(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
}

/// For limits of time: the Macs of GitHub are about three times slower.
let slowness = ProcessInfo.processInfo.environment["CI"] == nil ? 1 : 4
