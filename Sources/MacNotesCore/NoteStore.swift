import CoreGraphics
import Foundation
import Observation

/// All notes, and their files: one .md per note with only its text, and library.json for the rest.
/// Changes are kept in memory until `flush()`.
@MainActor @Observable
public final class NoteStore {
    public internal(set) var notes: [Note] = []
    public internal(set) var notices: [StoreNotice] = []

    @ObservationIgnored let folder: URL
    @ObservationIgnored private let now: () -> Date
    /// Nothing is written before a successful load, so that a failed one cannot replace the library with an empty one.
    @ObservationIgnored public private(set) var isLoaded = false
    @ObservationIgnored var unsavedTexts: Set<String> = []
    @ObservationIgnored var libraryIsUnsaved = false
    /// What each file held when it was last read or written. Anything else in it was put there by another app.
    /// Only a hash of it, or every note would be in memory twice.
    @ObservationIgnored var knownHashes: [String: String] = [:]
    @ObservationIgnored var limits = StoreLimits()
    /// What each file looked like when it was last read, so that one that did not change is not read again.
    @ObservationIgnored var readStamps: [String: FileStamp] = [:]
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
    /// For tests: before a file is read, once its size is known.
    var willRead: (TextFile) -> Void = { _ in }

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
        var isReset = data == nil
        if let data {
            let library = try? LibraryFile(data: data)
            for entry in library?.entries ?? [] { entries[entry.id] = entry }
            if library?.isDamaged != false {
                try copyLibraryAside(data)
                loadedNotices.append(library == nil ? .libraryReset : .libraryDamaged)
                isReset = library == nil
            }
        }
        let folderIsMissing = !entries.isEmpty && notesFolder == nil
        unreadableEntries = folderIsMissing ? Array(entries.values) : []
        if folderIsMissing { loadedNotices.append(.notesFolderMissing) }
        // Without a library nobody knows whose they are, and most are the user's.
        // Another app can use the name of a note that is gone.
        let own = isReset ? nil : Set(entries.values.filter { $0.isFromElsewhere != true && $0.missingSince == nil }.map(\.id))
        var (files, leftOut) = readable(allFiles, own: own)
        if leftOut > 0 {
            let read = Set(files.map(\.id))
            // Those from elsewhere hold nothing that the user chose, and could fill the library.
            unreadableEntries += allFiles.compactMap { read.contains($0.id) ? nil : entries[$0.id] }.filter(\.isChosen)
        }
        let unreadable = readNotes(files, own: own, entries: entries, in: notesFolder, leftOut: &leftOut)
        loadedNotices += unreadable.prefix(Self.mostNotices).map { .unreadableFile($0) }
        if leftOut > 0 { loadedNotices.append(.tooManyFiles(leftOut)) }
        filesWereMissing = !Set(entries.keys).isSubset(of: allFiles.map(\.id))
        notices = loadedNotices
        (unsavedTexts, libraryIsUnsaved) = ([], loadedNotices.contains(.libraryReset) || loadedNotices.contains(.libraryDamaged))
        if !folderIsMissing { keepMissing(entries, files: allFiles) }
        isLoaded = true
    }

    /// Returns the names of those that cannot be read.
    private func readNotes(
        _ files: [TextFile], own: Set<String>?, entries: [String: LibraryFile.Entry], in folder: OpenFolder?, leftOut: inout Int
    ) -> [String] {
        (notes, knownHashes) = ([], [:])
        var unreadable: [String] = [], room = ReadingRoom(files, own: own, limits: limits)
        for file in files {
            let id = file.id
            willRead(file)
            let isOwn = own?.contains(id) ?? true, limit = room.limit(isOwn: isOwn), data: Data?, isWithoutRoom: Bool
            do {
                (data, isWithoutRoom) = (try folder?.read(file.name, limit: limit), false)
                // One that could not be read is tried again.
                readStamps[id] = file.stamp
            } catch {
                (data, isWithoutRoom) = (nil, file.lacksRoom(error, limit: limit))
            }
            room.use(data?.count ?? 0, isOwn: isOwn)
            guard let data, let text = String(data: data, encoding: .utf8) else {
                if isWithoutRoom { leftOut += 1 } else { unreadable.append(file.name) }
                if let entry = entries[id], entry.isChosen { unreadableEntries.append(entry) }
                continue
            }
            let hash = LibraryFile.hash(data)
            notes.append(note(entries[id], id: id, text: text, hash: hash, file: file, isOwn: own == nil))
            knownHashes[id] = hash
        }
        return unreadable
    }

    /// The note for a file. Without an entry, the file came from elsewhere and starts out hidden.
    func note(_ entry: LibraryFile.Entry?, id: String, text: String, hash: String, file: TextFile, isOwn: Bool = false) -> Note {
        if let entry, entry.isAbout(hash) { return entry.note(text: text, hash: hash, fileDate: file.stamp.modified) }
        var note = Note(id: id, text: text, created: file.stamp.created, modified: file.stamp.modified, state: .hidden)
        note.isFromElsewhere = !isOwn
        return note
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
        if !keepingDate { (notes[index].modified, notes[index].isFromElsewhere) = (now(), false) }
        unsavedTexts.insert(id)
        libraryIsUnsaved = true
    }

    func changeText(at index: Int, to text: String) {
        var note = notes[index]
        note.text = text
        let rules = labelRules()
        note.textChanged(from: notes[index].text, labels: rules.labels, defaults: rules.defaults, now: now())
        notes[index] = note
    }

    /// For colour, position, frame and alarm. Text and state have their own methods, and are not changed here. What the app changes
    /// by itself does not make a file from elsewhere a note of the user.
    public func update(_ id: String, byUser: Bool = true, _ change: (inout Note) -> Void) {
        guard let index = index(of: id) else { return }
        var note = notes[index]
        change(&note)
        note.id = id
        note.text = notes[index].text
        note.state = notes[index].state
        guard note != notes[index] else { return }
        if byUser { note.isFromElsewhere = false }
        notes[index] = note
        libraryIsUnsaved = true
    }

    func index(of id: String) -> Int? { notes.firstIndex { $0.id == id } }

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
        var version = Note(
            id: id, text: text, created: now(), modified: now(), state: .hidden, position: note.chosenPosition, color: note.color)
        version.isFromElsewhere = true
        notes.append(version)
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

    public func show(_ id: String) {
        setState(.onScreen, of: id) { $0 == .hidden }
        if let index = index(of: id), notes[index].isFromElsewhere { notes[index].isFromElsewhere = false }
    }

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
        if let index = index(of: id) { notes[index].isFromElsewhere = false }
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
