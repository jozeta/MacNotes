import CoreGraphics
import Foundation
import Observation

/// All notes, and their files: one .md per note with only its text, and library.json for the rest.
/// Changes are kept in memory until `flush()`.
@MainActor @Observable
public final class NoteStore {
    public private(set) var notes: [Note] = []
    public private(set) var notices: [StoreNotice] = []

    @ObservationIgnored let folder: URL
    @ObservationIgnored private let now: () -> Date
    /// Nothing is written before a successful load, so that a failed one cannot replace the library with an empty one.
    @ObservationIgnored public private(set) var isLoaded = false
    @ObservationIgnored private var unsavedTexts: Set<String> = []
    @ObservationIgnored private var libraryIsUnsaved = false
    /// What each file held when it was last read or written. Anything else in it was put there by another app.
    @ObservationIgnored var knownContents: [String: Data] = [:]
    /// Entries without a readable file. They are kept, so that a note looks the same once its file is back.
    @ObservationIgnored var unreadableEntries: [LibraryFile.Entry] = []
    /// To the Trash of the Mac, because a note that is not here could still need the file.
    @ObservationIgnored var discardFile: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// The library knows notes whose files were not there: deleted, or still on their way in a synced folder.
    @ObservationIgnored var filesWereMissing = false
    /// The labels that notes get by themselves, and what a note goes back to without one.
    @ObservationIgnored public var labelRules: () -> (labels: [NoteLabel], defaults: NoteTraits) = { ([], NoteTraits()) }

    var notesFolder: URL { folder.appending(path: "Notes", directoryHint: .isDirectory) }
    private var libraryURL: URL { folder.appending(path: "library.json", directoryHint: .notDirectory) }

    public init(folder: URL, now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.now = now
    }

    var currentDate: Date { now() }

    public var hasUnsavedChanges: Bool { !unsavedTexts.isEmpty || libraryIsUnsaved }

    // MARK: Loading

    /// Reads everything, once: reading again would drop unsaved text. Throws if the folder is there but cannot be read;
    /// nothing is changed then.
    public func load() throws {
        precondition(!isLoaded, "Use reloadChangedFiles() after the first load")
        let files = try textFiles()
        var entries: [String: LibraryFile.Entry] = [:]
        var loadedNotices: [StoreNotice] = []
        if let data = try contentsIfPresent(of: libraryURL) {
            let library = try? LibraryFile(data: data)
            for entry in library?.entries ?? [] { entries[entry.id] = entry }
            if library?.isDamaged != false {
                try copyLibraryAside()
                loadedNotices.append(library == nil ? .libraryReset : .libraryDamaged)
            }
        }
        let folderIsMissing = !entries.isEmpty && !FileManager.default.fileExists(atPath: notesFolder.path)
        unreadableEntries = folderIsMissing ? Array(entries.values) : []
        if folderIsMissing { loadedNotices.append(.notesFolderMissing) }
        (notes, knownContents) = ([], [:])
        for file in files {
            let id = Self.id(of: file)
            guard let data = try? NoteFile.read(file), let text = String(data: data, encoding: .utf8) else {
                loadedNotices.append(.unreadableFile(file.lastPathComponent))
                if let entry = entries[id] { unreadableEntries.append(entry) }
                continue
            }
            notes.append(self.note(entries[id], id: id, text: text, data: data, file: file))
            knownContents[id] = data
        }
        filesWereMissing = !Set(entries.keys).isSubset(of: files.map(Self.id))
        notices = loadedNotices
        (unsavedTexts, libraryIsUnsaved) = ([], loadedNotices.contains(.libraryReset) || loadedNotices.contains(.libraryDamaged))
        isLoaded = true
    }

    /// The .md files in the notes folder. Links are left out, because they could lead anywhere.
    private func textFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: notesFolder.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: notesFolder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            .filter { file in
                guard file.pathExtension == "md" else { return false }
                do {
                    return try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
                } catch CocoaError.fileReadNoSuchFile {
                    return false
                }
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

    /// The original stays until the next save replaces it: what could be read is only in memory until then.
    private func copyLibraryAside() throws {
        let copy = folder.appending(path: "library-unreadable-\(Self.day(now()))-\(Self.randomPart()).json")
        try FileManager.default.copyItem(at: libraryURL, to: copy)
    }

    /// The note for a file. Without an entry, the file came from elsewhere and starts out hidden.
    private func note(_ entry: LibraryFile.Entry?, id: String, text: String, data: Data, file: URL) -> Note {
        let dates = try? file.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        if let entry { return entry.note(text: text, data: data, fileDate: dates?.contentModificationDate) }
        return Note(
            id: id, text: text, created: dates?.creationDate ?? now(), modified: dates?.contentModificationDate ?? now(), state: .hidden)
    }

    /// Takes over what other apps changed in the notes folder. A note with unsaved text is left to `flush()`, which
    /// keeps both versions. A note whose file is gone is written again: notes are deleted in the app, not in Finder.
    public func reloadChangedFiles() {
        guard isLoaded, let files = try? textFiles() else { return }
        for id in followRenames(files) {
            knownContents[id] = nil
            unsavedTexts.insert(id)
        }
        for file in files {
            let id = Self.id(of: file)
            guard !unsavedTexts.contains(id), let data = try? NoteFile.read(file), data != knownContents[id] else { continue }
            guard let text = String(data: data, encoding: .utf8) else {
                report(.unreadableFile(file.lastPathComponent))
                continue
            }
            notices.removeAll { $0 == .unreadableFile(file.lastPathComponent) }
            knownContents[id] = data
            if let index = index(of: id) {
                guard notes[index].text != text else { continue }
                changeText(at: index, to: text)
                notes[index].modified = now()
            } else {
                let entry = unreadableEntries.first { $0.id == id }
                unreadableEntries.removeAll { $0.id == id }
                notes.append(self.note(entry, id: id, text: text, data: data, file: file))
            }
            libraryIsUnsaved = true
        }
    }

    /// Finds notes whose file was renamed, and returns the ids of those whose file is really gone.
    private func followRenames(_ files: [URL]) -> [String] {
        let present = Set(files.map(Self.id))
        var missing = notes.map(\.id).filter { knownContents[$0] != nil && !present.contains($0) }
        for file in files where !missing.isEmpty {
            let id = Self.id(of: file)
            guard index(of: id) == nil, let data = try? NoteFile.read(file),
                  let old = missing.first(where: { knownContents[$0] == data || $0.lowercased() == id.lowercased() }),
                  let index = index(of: old) else { continue }
            notes[index].id = id
            knownContents[id] = knownContents.removeValue(forKey: old)
            if unsavedTexts.remove(old) != nil { unsavedTexts.insert(id) }
            missing.removeAll { $0 == old }
            libraryIsUnsaved = true
        }
        return missing
    }

    private func report(_ notice: StoreNotice) {
        if !notices.contains(notice) { notices.append(notice) }
    }

    // MARK: Changing

    @discardableResult
    public func create(text: String = "", color: RGB, position: PositionMode, frame: CGRect? = nil) -> Note {
        precondition(isLoaded, "Nothing can be saved before the notes are loaded")
        let date = now()
        let note = Note(id: newID(date), text: text, created: date, modified: date, frame: frame, position: position, color: color)
        notes.append(note)
        unsavedTexts.insert(note.id)
        libraryIsUnsaved = true
        return note
    }

    public func setText(_ text: String, for id: String, keepingDate: Bool = false) {
        guard let index = index(of: id), notes[index].text != text else { return }
        changeText(at: index, to: text)
        if !keepingDate { notes[index].modified = now() }
        unsavedTexts.insert(id)
        libraryIsUnsaved = true
    }

    private func changeText(at index: Int, to text: String) {
        var note = notes[index]
        note.text = text
        let rules = labelRules()
        note.textChanged(from: notes[index].text, labels: rules.labels, defaults: rules.defaults, now: now())
        notes[index] = note
    }

    /// For colour, position, frame and alarm. Text and state have their own methods, and are not changed here.
    public func update(_ id: String, _ change: (inout Note) -> Void) {
        guard let index = index(of: id) else { return }
        var note = notes[index]
        change(&note)
        note.id = id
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
            let library = LibraryFile(
                entries: notes.map { LibraryFile.Entry($0, savedText: knownContents[$0.id]) } + unreadableEntries)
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
        if let outside = try outsideVersion(of: id), outside.data != data { try setAside(outside, of: notes[index]) }
        try data.write(to: file(for: id), options: .atomic)
        knownContents[id] = data
    }

    /// What another app put in the place of a note's file.
    private struct OutsideVersion {
        /// nil for a link or a folder, which is never read.
        let data: Data?
        var text: String? { data.flatMap { String(data: $0, encoding: .utf8) } }
    }

    /// What another app wrote since we last read or wrote the file. Throws if there is something that cannot be read,
    /// so that it is not mistaken for nothing and overwritten.
    private func outsideVersion(of id: String) throws -> OutsideVersion? {
        let file = file(for: id)
        do {
            let type = try FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType
            guard type == .typeRegular else { return OutsideVersion(data: nil) }
            let data = try NoteFile.read(file)
            return data == knownContents[id] ? nil : OutsideVersion(data: data)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
    }

    /// Keeps an outside version as a note of its own. The file is moved, so there is no moment without a copy of it.
    private func setAside(_ outside: OutsideVersion, of note: Note) throws {
        let id = newID(now())
        try FileManager.default.moveItem(at: file(for: note.id), to: file(for: id))
        knownContents[note.id] = nil
        notices.removeAll { $0 == .unreadableFile(note.id + ".md") }
        guard let text = outside.text else {
            report(.unreadableFile(id + ".md"))
            return
        }
        // It does not follow the app of the note.
        notes.append(Note(
            id: id, text: text, created: now(), modified: now(), state: .hidden, position: note.chosenPosition, color: note.color))
        knownContents[id] = outside.data
        libraryIsUnsaved = true
    }
}

// MARK: Hiding, trash and copies

extension NoteStore {
    @discardableResult
    public func duplicate(_ id: String) -> Note? {
        guard let index = index(of: id) else { return nil }
        let original = notes[index]
        let copy = create(text: original.text, color: original.color, position: original.position)
        update(copy.id) {
            ($0.app, $0.isOnTopForApp) = (original.app, original.isOnTopForApp)
            $0.group = original.group
            ($0.label, $0.labelChange, $0.ruleLabel) = (original.label, original.labelChange, original.ruleLabel)
            $0.isTransparent = original.isTransparent
            // Alarms are not copied, nor the ones that its labels remember.
            $0.labelChange?.alarm = nil
            $0.ruleLabel?.change?.alarm = nil
        }
        return self.index(of: copy.id).map { notes[$0] }
    }

    public func show(_ id: String) { setState(.onScreen, of: id) { $0 == .hidden } }

    /// Hides a note. An empty one has nothing to keep, and is discarded.
    public func hide(_ id: String) {
        guard let index = index(of: id), notes[index].state == .onScreen else { return }
        setState(.hidden, of: id) { _ in true }
        if dueAlarms.contains(id) { dismissAlarm(id) }
        guard notes[index].text.allSatisfy(\.isWhitespace) else { return }
        do {
            guard let outside = try outsideVersion(of: id) else { return remove(id) }
            guard let text = outside.text else { return }
            notes[index].text = text
            notes[index].modified = now()
            knownContents[id] = outside.data
            unsavedTexts.remove(id)
        } catch {
            // The file cannot be read, so it may hold something: keep the note.
        }
    }

    public func trash(_ id: String) {
        setState(.trashed(now()), of: id) { state in
            if case .trashed = state { false } else { true }
        }
        setAlarm(nil, for: id)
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

    /// Deletes a note and its file. A version that another app wrote is not the one being deleted, and is kept.
    private func remove(_ id: String) {
        notices.removeAll { if case .deleteFailed(id, _) = $0 { true } else { false } }
        do {
            if let index = index(of: id), let outside = try outsideVersion(of: id) { try setAside(outside, of: notes[index]) }
            try FileManager.default.removeItem(at: file(for: id))
        } catch CocoaError.fileNoSuchFile {
            // Never saved, or removed by another app: nothing left to delete.
        } catch {
            notices.append(.deleteFailed(noteID: id, message: error.localizedDescription))
            return
        }
        let text = notes.first { $0.id == id }?.text ?? ""
        notes.removeAll { $0.id == id }
        unsavedTexts.remove(id)
        knownContents[id] = nil
        libraryIsUnsaved = true
        if allNotesAreReadable { removeImages(onlyIn: text) }
    }
}
