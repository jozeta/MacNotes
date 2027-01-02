import Foundation

/// What is read at most. Another app can put any number of files in the notes folder, and all of them would be read again at every start.
struct StoreLimits {
    /// Of the notes together.
    var files = 20_000
    var bytes = 200_000_000
    /// Of library.json. More than all the notes that are allowed need, with the longest names.
    var library = 100_000_000
    /// Of the notes whose files are gone. Their settings are kept for a while, in case the files come back.
    var missing = 1000
}

extension NoteStore.TextFile {
    /// One that is too large by itself is not read, but reported.
    var sizeToRead: Int { stamp.size > NoteFile.maximumSize ? 0 : stamp.size }

    /// It is not too large by itself, but has grown, or others have.
    func lacksRoom(_ error: any Error, limit: Int) -> Bool {
        (error as? CocoaError)?.code == .fileReadTooLarge && limit < NoteFile.maximumSize && stamp.size <= NoteFile.maximumSize
    }
}

extension LibraryFile.Entry {
    /// Whether the user did something with the note, so that its entry must be kept while the file cannot be read.
    var isChosen: Bool {
        if case .trashed = state { return true }
        return isFromElsewhere != true
    }
}

/// What may still be read while the notes are loaded. Files can grow after their sizes were read.
struct ReadingRoom {
    private var all: Int, elsewhere: Int

    init(_ files: [NoteStore.TextFile], own: Set<String>?, limits: StoreLimits) {
        let ownSize = files.reduce(0) { $0 + (own?.contains($1.id) ?? true ? $1.sizeToRead : 0) }
        (all, elsewhere) = (limits.bytes, min(limits.bytes / 2, max(0, limits.bytes - ownSize)))
    }

    func limit(isOwn: Bool) -> Int { max(0, min(NoteFile.maximumSize, isOwn ? all : min(all, elsewhere))) }

    mutating func use(_ bytes: Int, isOwn: Bool) {
        all -= bytes
        if !isOwn { elsewhere -= bytes }
    }
}

extension NoteStore {
    /// The files to read, and how many are left out. `own` are those of the user's notes; nil if all are. Files from elsewhere only get
    /// half of the room, so that they never push out a note of the user. Of each kind the smallest come first.
    func readable(_ files: [TextFile], own: Set<String>?) -> (files: [TextFile], leftOut: Int) {
        var chosen: Set<String> = [], bytes = 0
        func choose(_ files: [TextFile], _ mostFiles: Int, _ mostBytes: Int) {
            var (filesLeft, bytesLeft) = (min(mostFiles, limits.files - chosen.count), min(mostBytes, limits.bytes - bytes))
            for file in files.sorted(by: { $0.stamp.size < $1.stamp.size }) {
                // One that is too large by itself is not read, but reported.
                let size = file.sizeToRead
                guard filesLeft > 0, size <= bytesLeft else { continue }
                chosen.insert(file.id)
                (filesLeft, bytesLeft, bytes) = (filesLeft - 1, bytesLeft - size, bytes + size)
            }
        }
        choose(files.filter { own?.contains($0.id) ?? true }, limits.files, limits.bytes)
        if let own { choose(files.filter { !own.contains($0.id) }, limits.files / 2, limits.bytes / 2) }
        return (files.filter { chosen.contains($0.id) }, files.count - chosen.count)
    }

    // MARK: library.json

    /// nil if there is none, or if it is too large to read. That one is set aside, or the app would never start again.
    func readLibrary() throws -> (data: Data?, isTooLarge: Bool) {
        do {
            return (try NoteFile.read(libraryURL, limit: limits.library), false)
        } catch CocoaError.fileReadNoSuchFile {
            return (nil, false)
        } catch CocoaError.fileReadTooLarge {
            try FileManager.default.moveItem(at: libraryURL, to: unreadableLibrary)
            return (nil, true)
        }
    }

    /// The original stays until the next save replaces it: what could be read is only in memory until then.
    func copyLibraryAside(_ data: Data) throws { try data.write(to: unreadableLibrary, options: .withoutOverwriting) }

    private var unreadableLibrary: URL {
        folder.appending(path: "library-unreadable-\(Self.day(currentDate))-\(Self.randomPart()).json")
    }

    func writeLibrary(_ entries: [LibraryFile.Entry]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try LibraryFile(entries: entries).data()
        guard data.count <= limits.library else { throw LibraryTooLarge() }
        try data.write(to: libraryURL, options: .atomic)
    }
}

private struct LibraryTooLarge: LocalizedError {
    var errorDescription: String? { "There are too many notes. Delete the ones you do not need." }
}

extension String {
    /// Unlike ==, which takes "é" written in two ways for the same, and can take minutes when a letter has very many accents.
    public func isWritten(like other: String) -> Bool {
        var one = self, two = other
        return one.withUTF8 { first in
            two.withUTF8 { second in
                first.count == second.count && (first.isEmpty || memcmp(first.baseAddress, second.baseAddress, first.count) == 0)
            }
        }
    }
}
