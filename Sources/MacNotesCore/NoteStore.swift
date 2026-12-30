import CoreGraphics
import Foundation
import Observation

/// Something the user should know about their files.
public enum StoreNotice: Equatable, Sendable {
    /// library.json could not be read: styles and positions were reset, texts are intact.
    case libraryReset
    /// A file in the notes folder that is not readable UTF-8 text. It is left as it is.
    case unreadableFile(String)
    case saveFailed(noteID: String, message: String)
    case librarySaveFailed(message: String)
}

/// All notes, and their files: one .md per note with only its text, and library.json for the rest.
/// Changes are kept in memory until `flush()`.
@MainActor @Observable
public final class NoteStore {
    public private(set) var notes: [Note] = []
    public private(set) var notices: [StoreNotice] = []

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let now: () -> Date
    /// Nothing is written before a successful load, so that a failed one cannot replace the library with an empty one.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var unsavedTexts: Set<String> = []
    @ObservationIgnored private var libraryIsUnsaved = false
    /// Entries of files that could not be read this time.
    @ObservationIgnored private var unreadableEntries: [LibraryFile.Entry] = []

    private var notesFolder: URL { folder.appending(path: "Notes", directoryHint: .isDirectory) }
    private var libraryURL: URL { folder.appending(path: "library.json", directoryHint: .notDirectory) }

    public init(folder: URL, now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.now = now
    }

    public var hasUnsavedChanges: Bool { !unsavedTexts.isEmpty || libraryIsUnsaved }

    // MARK: Loading

    /// Reads everything. Throws if the folder is there but cannot be read; nothing is changed then.
    public func load() throws {
        let files = try textFiles()
        var entries: [String: LibraryFile.Entry] = [:]
        var loadedNotices: [StoreNotice] = []
        if let data = try contentsIfPresent(of: libraryURL) {
            do {
                for entry in try LibraryFile(data: data).entries { entries[entry.id] = entry }
            } catch {
                try setLibraryAside()
                loadedNotices.append(.libraryReset)
            }
        }
        notes = []
        unreadableEntries = []
        for file in files {
            let id = file.deletingPathExtension().lastPathComponent
            guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else {
                loadedNotices.append(.unreadableFile(file.lastPathComponent))
                if let entry = entries[id] { unreadableEntries.append(entry) }
                continue
            }
            notes.append(entries[id]?.note(text: text) ?? adoptedNote(id: id, text: text, file: file))
        }
        notices = loadedNotices
        unsavedTexts = []
        libraryIsUnsaved = loadedNotices.contains(.libraryReset)
        isLoaded = true
    }

    /// The .md files in the notes folder. Links are left out, because they could lead anywhere.
    private func textFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: notesFolder.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: notesFolder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            .filter { file in
                file.pathExtension == "md" && (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func contentsIfPresent(of url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    private func setLibraryAside() throws {
        let name = "library-unreadable-\(Self.day(now()))-\(Self.randomPart()).json"
        try FileManager.default.moveItem(at: libraryURL, to: folder.appending(path: name))
    }

    private func adoptedNote(id: String, text: String, file: URL) -> Note {
        let dates = try? file.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return Note(
            id: id, text: text, created: dates?.creationDate ?? now(), modified: dates?.contentModificationDate ?? now(), state: .hidden)
    }

    // MARK: Changing

    @discardableResult
    public func create(text: String = "", style: NoteStyle, position: PositionMode, frame: CGRect? = nil) -> Note {
        let date = now()
        let note = Note(id: newID(date), text: text, created: date, modified: date, frame: frame, position: position, style: style)
        notes.append(note)
        unsavedTexts.insert(note.id)
        libraryIsUnsaved = true
        return note
    }

    public func setText(_ text: String, for id: String) {
        guard let index = index(of: id), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = now()
        unsavedTexts.insert(id)
        libraryIsUnsaved = true
    }

    /// For style, position and frame. Text and state have their own methods, and are not changed here.
    public func update(_ id: String, _ change: (inout Note) -> Void) {
        guard let index = index(of: id) else { return }
        var note = notes[index]
        change(&note)
        note.text = notes[index].text
        note.state = notes[index].state
        guard note != notes[index] else { return }
        notes[index] = note
        libraryIsUnsaved = true
    }

    private func index(of id: String) -> Int? { notes.firstIndex { $0.id == id } }

    private func newID(_ date: Date) -> String {
        let day = Self.day(date)
        while true {
            let id = "\(day)-\(Self.randomPart())"
            if index(of: id) == nil, !FileManager.default.fileExists(atPath: file(for: id).path) { return id }
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    private static func randomPart() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

    // MARK: Saving

    /// Writes every unsaved change. What fails stays unsaved, is reported in `notices` and is tried again next time.
    public func flush() {
        guard isLoaded, hasUnsavedChanges else { return }
        notices.removeAll { notice in
            switch notice {
            case .saveFailed, .librarySaveFailed: true
            default: false
            }
        }
        for id in unsavedTexts.sorted() {
            do {
                try saveText(of: id)
                unsavedTexts.remove(id)
            } catch {
                notices.append(.saveFailed(noteID: id, message: error.localizedDescription))
            }
        }
        guard libraryIsUnsaved else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let library = LibraryFile(entries: notes.map(LibraryFile.Entry.init) + unreadableEntries)
            try library.data().write(to: libraryURL, options: .atomic)
            libraryIsUnsaved = false
        } catch {
            notices.append(.librarySaveFailed(message: error.localizedDescription))
        }
    }

    private func file(for id: String) -> URL { notesFolder.appending(path: id + ".md", directoryHint: .notDirectory) }

    private func saveText(of id: String) throws {
        guard let index = index(of: id) else { return }
        try FileManager.default.createDirectory(at: notesFolder, withIntermediateDirectories: true)
        try Data(notes[index].text.utf8).write(to: file(for: id), options: .atomic)
    }
}
