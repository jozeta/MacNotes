import Foundation

enum NoteFile {
    /// Reads a note, but never follows a link. The check is made on the opened file, so the file cannot be swapped for a
    /// link to something private in between: other apps may be allowed into the notes folder and nowhere else.
    static func read(_ file: URL, limit: Int = .max) throws -> Data {
        // Without waiting, in case it is a pipe.
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw errno == ENOENT ? CocoaError(.fileReadNoSuchFile) : CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadUnknown) }
        guard info.st_size <= limit else { throw CocoaError(.fileReadTooLarge) }
        return try handle.readToEnd() ?? Data()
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
}
