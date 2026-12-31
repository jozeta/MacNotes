import Foundation

enum NoteFile {
    /// Of one note. A larger file would fill the memory, and be read again at every start.
    static let maximumSize = 10_000_000
    /// Without waiting, in case it is a pipe.
    static let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC

    struct TooLong: LocalizedError {
        var errorDescription: String? { "The text is longer than 10 MB. Move a part of it to another note." }
    }

    struct IsLink: LocalizedError {
        let name: String
        var errorDescription: String? { "“\(name)” is a link. Put the file itself in its place." }
    }

    /// Never through a link: another app could have put it there, and what it leads to would be copied or replaced.
    static func read(_ file: URL, limit: Int) throws -> Data {
        let target = try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)
        guard target == nil else { throw IsLink(name: file.lastPathComponent) }
        return try read(open(file.path, flags), file.path, limit: limit)
    }

    /// Reads a file that was opened with `flags`, but never follows a link. The check is made on the opened file, so the file cannot
    /// be swapped for a link to something private in between: other apps may be allowed into the notes folder and nowhere else.
    static func read(_ descriptor: Int32, _ path: String, limit: Int) throws -> Data {
        guard descriptor >= 0 else { throw error(errno, path) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw error(EINVAL, path) }
        guard info.st_size <= limit else { throw error(EFBIG, path) }
        // Piece by piece, because it can grow while it is read.
        var data = Data()
        while let piece = try handle.read(upToCount: 1_000_000), !piece.isEmpty {
            data.append(piece)
            guard data.count <= limit else { throw error(EFBIG, path) }
        }
        return data
    }

    /// With the message that macOS has for it.
    static func error(_ number: Int32, _ path: String, isWriting: Bool = false) -> CocoaError {
        let code: CocoaError.Code = switch number {
        case ENOENT: isWriting ? .fileNoSuchFile : .fileReadNoSuchFile
        case EACCES, EPERM: isWriting ? .fileWriteNoPermission : .fileReadNoPermission
        case ENOSPC, EDQUOT: .fileWriteOutOfSpace
        case EROFS: .fileWriteVolumeReadOnly
        case EEXIST: .fileWriteFileExists
        case EFBIG where !isWriting: .fileReadTooLarge
        default: isWriting ? .fileWriteUnknown : .fileReadUnknown
        }
        return CocoaError(code, userInfo: [NSFilePathErrorKey: path])
    }
}

/// Parts of the names of files.
extension NoteStore {
    static func day(_ date: Date) -> String {
        date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    static func randomPart() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

    // MARK: The notes folder

    /// Opened each time, because it can be moved away and put back.
    func openNotes(create: Bool = false) throws -> OpenFolder {
        guard create else { return try OpenFolder(notesFolder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if mkdir(notesFolder.path, 0o777) != 0, errno != EEXIST { throw NoteFile.error(errno, notesFolder.path, isWriting: true) }
        return try OpenFolder(notesFolder)
    }

    /// nil if it is not there. Throws if something else is in its place.
    func openNotesIfPresent() throws -> OpenFolder? {
        do {
            return try openNotes()
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    struct TextFile {
        let id: String, stamp: FileStamp
        var name: String { id + ".md" }
    }

    /// The .md files in the notes folder. Links are left out, because they could lead anywhere.
    func textFiles(in folder: OpenFolder?) throws -> [TextFile] {
        guard let folder else { return [] }
        // Some disks can hold two names that Swift takes for the same.
        var seen: Set<String> = []
        return try folder.names().sorted().compactMap { name in
            guard name.hasSuffix(".md"), !name.hasPrefix("."), let stamp = try folder.stamp(name), stamp.isFile, !stamp.isHidden,
                  seen.insert(name).inserted
            else { return nil }
            return TextFile(id: String(name.dropLast(3)), stamp: stamp)
        }
    }
}

/// What another app put in the place of a note's file.
struct OutsideVersion {
    /// nil for a link, a folder or a file that is too large, which are never read.
    let data: Data?
    var text: String? { data.flatMap { String(data: $0, encoding: .utf8) } }
}
