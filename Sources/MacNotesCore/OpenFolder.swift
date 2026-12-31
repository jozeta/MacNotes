import Foundation

/// Another app put a link or a file in the place of a folder of the app.
struct NotAFolder: LocalizedError {
    let name: String
    var errorDescription: String? { "“\(name)” must be a folder, not a link or a file. Put the folder itself back in its place." }
}

/// A folder that is open. What is in it is reached through the opened folder and not by its path, so another app cannot put a
/// link in the folder's place between a check and its use. Links in the folder are never followed either.
final class OpenFolder {
    private let descriptor: Int32
    private let path: String

    init(_ url: URL) throws {
        path = url.path
        descriptor = try Self.opened(open(url.path, Self.flags), path)
    }

    private init(_ name: String, in parent: OpenFolder) throws {
        path = parent.path + "/" + name
        descriptor = try Self.opened(openat(parent.descriptor, name, Self.flags), path)
    }

    deinit { close(descriptor) }

    private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC

    private static func opened(_ descriptor: Int32, _ path: String) throws -> Int32 {
        if descriptor >= 0 { return descriptor }
        if [ELOOP, ENOTDIR].contains(errno) { throw NotAFolder(name: (path as NSString).lastPathComponent) }
        throw NoteFile.error(errno, path)
    }

    /// A folder in this one, made if it is not there.
    func folder(_ name: String, create: Bool = false) throws -> OpenFolder {
        if create, mkdirat(descriptor, name, 0o777) != 0, errno != EEXIST { throw error(name) }
        return try OpenFolder(name, in: self)
    }

    /// Whether the path still leads to this folder. For what macOS only does by path.
    func isStill(at url: URL) -> Bool {
        var mine = stat(), other = stat()
        return fstat(descriptor, &mine) == 0 && lstat(url.path, &other) == 0 && mine.st_dev == other.st_dev && mine.st_ino == other.st_ino
    }

    func names() throws -> [String] {
        // Opened again, because reading moves a position that copies of a descriptor share.
        let copy = openat(descriptor, ".", Self.flags)
        guard copy >= 0 else { throw error(nil) }
        guard let list = fdopendir(copy) else {
            defer { close(copy) }
            throw error(nil)
        }
        defer { closedir(list) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(list) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
            errno = 0
        }
        // The end of the list looks like an error. A part of it must not be taken for all.
        guard errno == 0 else { throw error(nil) }
        return names
    }

    /// nil if there is nothing with this name.
    func stamp(_ name: String) throws -> FileStamp? {
        var info = stat()
        if fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return FileStamp(info) }
        guard errno == ENOENT else { throw error(name) }
        return nil
    }

    func read(_ name: String, limit: Int) throws -> Data {
        try NoteFile.read(openat(descriptor, name, NoteFile.flags), path + "/" + name, limit: limit)
    }

    /// Replaces the file only once all of the new one is on the disk.
    func write(_ data: Data, to name: String) throws {
        let new = ".saving-" + UUID().uuidString
        do {
            // Another app may have made the file readable for fewer or more people.
            let old = try stamp(name)
            try add(data, as: new, permissions: old.flatMap { $0.isFile ? $0.permissions : nil })
            guard renameat(descriptor, new, descriptor, name) == 0 else { throw error(name) }
        } catch {
            unlinkat(descriptor, new, 0)
            throw error
        }
    }

    /// Fails if there is something with this name.
    func add(_ data: Data, as name: String, permissions: mode_t? = nil) throws {
        let file = openat(descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
        guard file >= 0 else { throw error(name) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        do {
            if let permissions { fchmod(file, permissions) }
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch {
            unlinkat(descriptor, name, 0)
            throw error
        }
    }

    /// Fails if there is something with the new name.
    func move(_ name: String, to new: String, in other: OpenFolder? = nil) throws {
        let other = other ?? self
        if renameatx_np(descriptor, name, other.descriptor, new, UInt32(RENAME_EXCL)) == 0 { return }
        // Not every disk can do it in one step.
        guard errno == ENOTSUP else { throw error(name) }
        guard try other.stamp(new) == nil else { throw CocoaError(.fileWriteFileExists) }
        guard renameat(descriptor, name, other.descriptor, new) == 0 else { throw error(name) }
    }

    func remove(_ name: String) throws {
        guard unlinkat(descriptor, name, 0) == 0 else { throw error(name) }
    }

    private func error(_ name: String?) -> CocoaError { NoteFile.error(errno, name.map { path + "/" + $0 } ?? path, isWriting: true) }
}

/// Tells whether a file is still the one it was, without reading it.
struct FileStamp: Hashable {
    let isFile, isHidden: Bool
    let permissions: mode_t
    let size: Int
    let created, modified: Date
    private let numbers: [Int]

    init(_ info: stat) {
        func date(_ time: timespec) -> Date { Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9) }
        isFile = info.st_mode & S_IFMT == S_IFREG
        isHidden = info.st_flags & UInt32(UF_HIDDEN) != 0
        permissions = info.st_mode & 0o777
        size = Int(info.st_size)
        created = date(info.st_birthtimespec)
        modified = date(info.st_mtimespec)
        // The last change of the file itself cannot be set by an app.
        numbers = [
            Int(info.st_dev), Int(truncatingIfNeeded: info.st_ino), Int(info.st_size), info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec,
            info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec,
        ]
    }

    var text: String { numbers.map(String.init).joined(separator: "-") }
}
