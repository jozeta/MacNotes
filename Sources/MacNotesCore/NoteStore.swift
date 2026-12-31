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
    /// Only a hash of it, or every note would be in memory twice.
    @ObservationIgnored var knownHashes: [String: String] = [:]
    @ObservationIgnored var limits = StoreLimits()
    /// What each file looked like when it was last read, so that one that did not change is not read again.
    @ObservationIgnored private var readStamps: [String: FileStamp] = [:]
    /// Entries without a readable file. They are kept, so that a note looks the same once its file is back.
    @ObservationIgnored var unreadableEntries: [LibraryFile.Entry] = []
    /// To the Trash of the Mac, because a note that is not here could still need the file.
    @ObservationIgnored var discardFile: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// The library knows notes whose files were not there: deleted, or still on their way in a synced folder.
    @ObservationIgnored var filesWereMissing = false
    /// The labels that notes get by themselves, and what a note goes back to without one.
    @ObservationIgnored public var labelRules: () -> (labels: [NoteLabel], defaults: NoteTraits) = { ([], NoteTraits()) }

    var notesFolder: URL { folder.appending(path: "Notes", directoryHint: .isDirectory) }
    var libraryURL: URL { folder.appending(path: "library.json", directoryHint: .notDirectory) }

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
        let notesFolder = try openNotesIfPresent()
        let allFiles = try textFiles(in: notesFolder)
        var entries: [String: LibraryFile.Entry] = [:]
        var loadedNotices: [StoreNotice] = []
        let (data, isTooLarge) = try readLibrary()
        if isTooLarge { loadedNotices.append(.libraryReset) }
        if let data {
            let library = try? LibraryFile(data: data)
            for entry in library?.entries ?? [] { entries[entry.id] = entry }
            if library?.isDamaged != false {
                try copyLibraryAside(data)
                loadedNotices.append(library == nil ? .libraryReset : .libraryDamaged)
            }
        }
        let folderIsMissing = !entries.isEmpty && notesFolder == nil
        unreadableEntries = folderIsMissing ? Array(entries.values) : []
        if folderIsMissing { loadedNotices.append(.notesFolderMissing) }
        let (files, leftOut) = readable(allFiles, known: Set(entries.keys))
        if leftOut > 0 {
            loadedNotices.append(.tooManyFiles(leftOut))
            let read = Set(files.map(\.id))
            unreadableEntries += allFiles.compactMap { read.contains($0.id) ? nil : entries[$0.id] }
        }
        (notes, knownHashes) = ([], [:])
        for file in files {
            let id = file.id
            let data = try? notesFolder?.read(file.name, limit: NoteFile.maximumSize)
            // One that could not be read is tried again.
            if data != nil { readStamps[id] = file.stamp }
            guard let data, let text = String(data: data, encoding: .utf8) else {
                loadedNotices.append(.unreadableFile(file.name))
                if let entry = entries[id] { unreadableEntries.append(entry) }
                continue
            }
            let hash = LibraryFile.hash(data)
            notes.append(self.note(entries[id], id: id, text: text, hash: hash, file: file))
            knownHashes[id] = hash
        }
        filesWereMissing = !Set(entries.keys).isSubset(of: allFiles.map(\.id))
        notices = loadedNotices
        (unsavedTexts, libraryIsUnsaved) = ([], loadedNotices.contains(.libraryReset) || loadedNotices.contains(.libraryDamaged))
        isLoaded = true
    }

    /// The note for a file. Without an entry, the file came from elsewhere and starts out hidden.
    private func note(_ entry: LibraryFile.Entry?, id: String, text: String, hash: String, file: TextFile) -> Note {
        if let entry { return entry.note(text: text, hash: hash, fileDate: file.stamp.modified) }
        return Note(id: id, text: text, created: file.stamp.created, modified: file.stamp.modified, state: .hidden)
    }

    /// Takes over what other apps changed in the notes folder. A note with unsaved text is left to `flush()`, which
    /// keeps both versions. A note whose file is gone is written again: notes are deleted in the app, not in Finder.
    public func reloadChangedFiles() {
        // Without a folder all files are gone. With a link in its place nothing is known.
        guard isLoaded, case .success(let folder) = Result(catching: openNotesIfPresent),
              let allFiles = try? textFiles(in: folder) else { return }
        let (files, leftOut) = readable(allFiles, known: Set(notes.map(\.id) + unreadableEntries.map(\.id)))
        notices.removeAll { if case .tooManyFiles = $0 { true } else { false } }
        if leftOut > 0 { notices.append(.tooManyFiles(leftOut)) }
        for id in followRenames(files, present: Set(allFiles.map(\.id)), in: folder) {
            (knownHashes[id], readStamps[id]) = (nil, nil)
            unsavedTexts.insert(id)
        }
        for file in files {
            let id = file.id
            guard !unsavedTexts.contains(id), readStamps[id] != file.stamp, let data = read(file, in: folder) else { continue }
            readStamps[id] = file.stamp
            let hash = LibraryFile.hash(data)
            guard hash != knownHashes[id] else { continue }
            guard let text = String(data: data, encoding: .utf8) else {
                report(.unreadableFile(file.name))
                continue
            }
            notices.removeAll { $0 == .unreadableFile(file.name) }
            knownHashes[id] = hash
            if let index = index(of: id) {
                guard !notes[index].text.isWritten(like: text) else { continue }
                changeText(at: index, to: text)
                notes[index].modified = now()
            } else {
                let entry = unreadableEntries.first { $0.id == id }
                unreadableEntries.removeAll { $0.id == id }
                notes.append(self.note(entry, id: id, text: text, hash: hash, file: file))
            }
            libraryIsUnsaved = true
        }
    }

    /// nil if it cannot be read. One that is too large is not tried again until it changes.
    private func read(_ file: TextFile, in folder: OpenFolder?) -> Data? {
        do {
            return try folder?.read(file.name, limit: NoteFile.maximumSize)
        } catch CocoaError.fileReadTooLarge {
            readStamps[file.id] = file.stamp
            report(.unreadableFile(file.name))
        } catch {}
        return nil
    }

    /// Finds notes whose file was renamed, and returns the ids of those whose file is really gone.
    private func followRenames(_ files: [TextFile], present: Set<String>, in folder: OpenFolder?) -> [String] {
        var missing = notes.map(\.id).filter { knownHashes[$0] != nil && !present.contains($0) }
        for file in files where !missing.isEmpty {
            let id = file.id
            guard index(of: id) == nil, let data = try? folder?.read(file.name, limit: NoteFile.maximumSize),
                  let old = missing.first(where: { [hash = LibraryFile.hash(data)] in
                      knownHashes[$0] == hash || $0.lowercased() == id.lowercased()
                  }),
                  let index = index(of: old) else { continue }
            notes[index].id = id
            knownHashes[id] = knownHashes.removeValue(forKey: old)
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
        guard let index = index(of: id), !notes[index].text.isWritten(like: text) else { return }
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
        let day = Self.day(date), folder = try? openNotes()
        while true {
            let id = "\(day)-\(Self.randomPart())"
            if index(of: id) == nil, (try? folder?.stamp(id + ".md")) == nil { return id }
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
            try writeLibrary(notes.map { LibraryFile.Entry($0, textHash: knownHashes[$0.id]) } + unreadableEntries)
            libraryIsUnsaved = false
        } catch {
            notices.append(.librarySaveFailed(message: error.localizedDescription))
        }
    }

    private func saveText(of id: String) throws {
        guard let index = index(of: id) else { return }
        let data = Data(notes[index].text.utf8)
        guard data.count <= NoteFile.maximumSize else { throw NoteFile.TooLong() }
        let folder = try openNotes(create: true)
        if let outside = try outsideVersion(of: id, in: folder), outside.data != data {
            try setAside(outside, of: notes[index], in: folder)
        }
        try folder.write(data, to: id + ".md")
        knownHashes[id] = LibraryFile.hash(data)
    }

    /// What another app wrote since we last read or wrote the file. Throws if there is something that cannot be read,
    /// so that it is not mistaken for nothing and overwritten.
    private func outsideVersion(of id: String, in folder: OpenFolder) throws -> OutsideVersion? {
        guard let stamp = try folder.stamp(id + ".md") else { return nil }
        guard stamp.isFile else { return OutsideVersion(data: nil) }
        do {
            let data = try folder.read(id + ".md", limit: NoteFile.maximumSize)
            return LibraryFile.hash(data) == knownHashes[id] ? nil : OutsideVersion(data: data)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch CocoaError.fileReadTooLarge {
            // Moved aside unread, like a link: what is written in the app must be saved all the same.
            return OutsideVersion(data: nil)
        }
    }

    /// Keeps an outside version as a note of its own. The file is moved, so there is no moment without a copy of it.
    private func setAside(_ outside: OutsideVersion, of note: Note, in folder: OpenFolder) throws {
        let id = newID(now())
        try folder.move(note.id + ".md", to: id + ".md")
        knownHashes[note.id] = nil
        notices.removeAll { $0 == .unreadableFile(note.id + ".md") }
        guard let text = outside.text else {
            report(.unreadableFile(id + ".md"))
            return
        }
        // It does not follow the app of the note.
        notes.append(Note(
            id: id, text: text, created: now(), modified: now(), state: .hidden, position: note.chosenPosition, color: note.color))
        knownHashes[id] = outside.data.map(LibraryFile.hash)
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
            ($0.isTransparent, $0.desktop) = (original.isTransparent, original.desktop)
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
            guard let folder = try openNotesIfPresent(), let outside = try outsideVersion(of: id, in: folder) else { return remove(id) }
            guard let text = outside.text else { return }
            notes[index].text = text
            notes[index].modified = now()
            knownHashes[id] = outside.data.map(LibraryFile.hash)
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
            let folder = try openNotes()
            if let index = index(of: id), let outside = try outsideVersion(of: id, in: folder) {
                try setAside(outside, of: notes[index], in: folder)
            }
            try folder.remove(id + ".md")
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            // Never saved, or removed by another app: nothing left to delete.
        } catch {
            notices.append(.deleteFailed(noteID: id, message: error.localizedDescription))
            return
        }
        let text = notes.first { $0.id == id }?.text ?? ""
        notes.removeAll { $0.id == id }
        unsavedTexts.remove(id)
        (knownHashes[id], readStamps[id]) = (nil, nil)
        libraryIsUnsaved = true
        if allNotesAreHere { removeImages(onlyIn: text) }
    }
}
