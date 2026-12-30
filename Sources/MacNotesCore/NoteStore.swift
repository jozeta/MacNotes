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
    case deleteFailed(noteID: String, message: String)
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
    /// What each file held when it was last read or written. Anything else in it was put there by another app.
    @ObservationIgnored private var knownContents: [String: Data] = [:]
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
        knownContents = [:]
        for file in files {
            let id = Self.id(of: file)
            guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else {
                loadedNotices.append(.unreadableFile(file.lastPathComponent))
                if let entry = entries[id] { unreadableEntries.append(entry) }
                continue
            }
            notes.append(entries[id]?.note(text: text) ?? adoptedNote(id: id, text: text, file: file))
            knownContents[id] = data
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

    private static func id(of file: URL) -> String { file.deletingPathExtension().lastPathComponent }

    private func setLibraryAside() throws {
        let name = "library-unreadable-\(Self.day(now()))-\(Self.randomPart()).json"
        try FileManager.default.moveItem(at: libraryURL, to: folder.appending(path: name))
    }

    private func adoptedNote(id: String, text: String, file: URL) -> Note {
        let dates = try? file.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return Note(
            id: id, text: text, created: dates?.creationDate ?? now(), modified: dates?.contentModificationDate ?? now(), state: .hidden)
    }

    /// Takes over what other apps changed in the notes folder. A note with unsaved text is left to `flush()`, which
    /// keeps both versions; a note whose file is gone stays, and is written again when it changes.
    public func reloadChangedFiles() {
        guard isLoaded, let files = try? textFiles() else { return }
        for file in files {
            let id = Self.id(of: file)
            guard !unsavedTexts.contains(id), let data = try? Data(contentsOf: file), data != knownContents[id] else { continue }
            guard let text = String(data: data, encoding: .utf8) else {
                report(.unreadableFile(file.lastPathComponent))
                continue
            }
            notices.removeAll { $0 == .unreadableFile(file.lastPathComponent) }
            knownContents[id] = data
            if let index = index(of: id) {
                guard notes[index].text != text else { continue }
                notes[index].text = text
                notes[index].modified = now()
            } else {
                let entry = unreadableEntries.first { $0.id == id }
                unreadableEntries.removeAll { $0.id == id }
                notes.append(entry?.note(text: text) ?? adoptedNote(id: id, text: text, file: file))
            }
            libraryIsUnsaved = true
        }
    }

    private func report(_ notice: StoreNotice) {
        if !notices.contains(notice) { notices.append(notice) }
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
        let data = Data(notes[index].text.utf8)
        try FileManager.default.createDirectory(at: notesFolder, withIntermediateDirectories: true)
        if let outside = outsideVersion(of: id), outside != data { try setAside(outside, of: notes[index]) }
        try data.write(to: file(for: id), options: .atomic)
        knownContents[id] = data
    }

    /// What another app wrote to the note's file since we last read or wrote it.
    private func outsideVersion(of id: String) -> Data? {
        guard let data = try? Data(contentsOf: file(for: id)), data != knownContents[id] else { return nil }
        return data
    }

    /// Keeps an outside version as a note of its own. The file is moved, so there is no moment without a copy of it.
    private func setAside(_ data: Data, of note: Note) throws {
        let id = newID(now())
        try FileManager.default.moveItem(at: file(for: note.id), to: file(for: id))
        knownContents[note.id] = nil
        notices.removeAll { $0 == .unreadableFile(note.id + ".md") }
        guard let text = String(data: data, encoding: .utf8) else {
            report(.unreadableFile(id + ".md"))
            return
        }
        notes.append(Note(id: id, text: text, created: now(), modified: now(), state: .hidden, position: note.position, style: note.style))
        knownContents[id] = data
        libraryIsUnsaved = true
    }
}

// MARK: Hiding, trash and copies

extension NoteStore {
    @discardableResult
    public func duplicate(_ id: String) -> Note? {
        guard let index = index(of: id) else { return nil }
        return create(text: notes[index].text, style: notes[index].style, position: notes[index].position)
    }

    public func show(_ id: String) { setState(.onScreen, of: id) { $0 == .hidden } }

    /// Hides a note. An empty one has nothing to keep, and is discarded.
    public func hide(_ id: String) {
        guard let index = index(of: id), notes[index].state == .onScreen else { return }
        setState(.hidden, of: id) { _ in true }
        guard notes[index].text.allSatisfy(\.isWhitespace) else { return }
        if let outside = outsideVersion(of: id) {
            guard let text = String(data: outside, encoding: .utf8) else { return }
            notes[index].text = text
            notes[index].modified = now()
            knownContents[id] = outside
            unsavedTexts.remove(id)
        } else {
            remove(id)
        }
    }

    public func trash(_ id: String) {
        setState(.trashed(now()), of: id) { state in
            if case .trashed = state { false } else { true }
        }
    }

    public func restore(_ id: String) {
        guard isTrashed(id) else { return }
        setState(.hidden, of: id) { _ in true }
    }

    public func deletePermanently(_ id: String) {
        guard isTrashed(id) else { return }
        remove(id)
    }

    /// Deletes what has been in the trash for longer than `days`; nil keeps everything.
    public func purgeTrash(olderThanDays days: Int?) {
        guard let days else { return }
        let limit = now().addingTimeInterval(-Double(days) * 86400)
        for note in notes {
            if case .trashed(let date) = note.state, date < limit { remove(note.id) }
        }
    }

    private func isTrashed(_ id: String) -> Bool {
        guard let index = index(of: id), case .trashed = notes[index].state else { return false }
        return true
    }

    private func setState(_ state: NoteState, of id: String, if allowed: (NoteState) -> Bool) {
        guard let index = index(of: id), allowed(notes[index].state) else { return }
        notes[index].state = state
        libraryIsUnsaved = true
    }

    private func remove(_ id: String) {
        notices.removeAll { if case .deleteFailed(id, _) = $0 { true } else { false } }
        do {
            try FileManager.default.removeItem(at: file(for: id))
        } catch CocoaError.fileNoSuchFile {
            // Never saved, or removed by another app: nothing left to delete.
        } catch {
            notices.append(.deleteFailed(noteID: id, message: error.localizedDescription))
            return
        }
        notes.removeAll { $0.id == id }
        unsavedTexts.remove(id)
        knownContents[id] = nil
        libraryIsUnsaved = true
    }
}

// MARK: Search

extension NoteStore {
    public enum Filter: CaseIterable, Sendable {
        case all, onScreen, hidden, trash

        func includes(_ state: NoteState) -> Bool {
            switch state {
            case .onScreen: self == .all || self == .onScreen
            case .hidden: self == .all || self == .hidden
            case .trashed: self == .trash
            }
        }
    }

    /// The newest change first. Searching ignores case and accents in every language, so "rapa" finds "Räpa".
    public func notes(in filter: Filter, matching query: String = "") -> [Note] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes
            .filter { note in
                filter.includes(note.state)
                    && (query.isEmpty || note.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
            }
            .sorted { ($0.modified, $0.id) > ($1.modified, $1.id) }
    }
}
