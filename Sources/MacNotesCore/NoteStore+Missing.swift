import Foundation

// MARK: Notes whose files are gone

extension LibraryFile.Entry {
    /// Whether it is about a file with this text. Once the file was gone, its name can be used for something else.
    func isAbout(_ hash: String?) -> Bool { missingSince == nil || textHash == hash }

    fileprivate var isTrashed: Bool { if case .trashed = state { true } else { false } }

    /// MacNotes did not exist before, so a clock that says so is wrong, such as after an empty battery.
    private static let firstDay = Date(timeIntervalSince1970: 1_796_083_200) // 1 December 2026

    private static let longestWait: TimeInterval = 30 * 86400

    /// As it is kept while the file is gone. nil if it is not worth it, or after a month.
    fileprivate func missing(now: Date) -> Self? {
        // One of the trash would be deleted again, although someone has put the file back.
        if isTrashed { return nil }
        var entry = self
        // While the clock is wrong, a day that is known stays, and another one is found out later: a day in the future counts as today.
        let since = now < Self.firstDay ? missingSince ?? .distantFuture : min(missingSince ?? now, now)
        entry.missingSince = since
        return isFromElsewhere != true && now.timeIntervalSince(since) < Self.longestWait ? entry : nil
    }
}

extension NoteStore {
    /// A file can have been renamed while the app was closed, or come back later: from a backup, or in a synced folder. What the user
    /// chose for the note is kept until then. For the start, once the files are read.
    func keepMissing(_ entries: [String: LibraryFile.Entry], files: [TextFile]) {
        let present = Set(files.map(\.id)), unreadable = unreadableEntries, now = currentDate
        let gone = entries.values.filter { !present.contains($0.id) }
        unreadableEntries = gone.compactMap { $0.missing(now: now) }
        giveBackSettings(to: notes.indices.filter { entries[notes[$0].id]?.isAbout(knownHashes[notes[$0].id]) != true })
        // Never more in the library than the notes that are allowed. The last ones to go are the most likely to come back.
        let most = max(0, min(limits.missing, limits.files - notes.count - unreadable.count))
        // Otherwise the days would start again each time, and the name would still count as the note's own. But if settings would be lost,
        // not before something else changes: the files can still be on their way.
        let isNew = unreadableEntries.contains { $0.missingSince != entries[$0.id]?.missingSince }
        // One of the trash must be forgotten at once: when its file is put back later, it would be deleted.
        if gone.contains(where: \.isTrashed) || (isNew && unreadableEntries.count <= most) { libraryIsUnsaved = true }
        unreadableEntries = unreadable + unreadableEntries.sorted { Self.isMissedLater($0, $1) }.prefix(most)
    }

    /// Notes that are new get the settings of missing ones with the same text: their files have another name now.
    func giveBackSettings(to new: [Int]) {
        guard !new.isEmpty else { return }
        // Those with the same text take turns.
        var missing = Dictionary(
            grouping: unreadableEntries.filter { $0.missingSince != nil }.sorted { Self.isMissedLater($1, $0) }, by: \.textHash)
        var found: Set<String> = []
        for index in new {
            let (id, text) = (notes[index].id, notes[index].text)
            // Empty files are all the same.
            guard let hash = knownHashes[id], !text.allSatisfy(\.isWhitespace), let entry = missing[hash]?.popLast() else { continue }
            notes[index] = entry.note(text: text, hash: hash, fileDate: nil)
            notes[index].id = id
            found.insert(entry.id)
        }
        guard !found.isEmpty else { return }
        unreadableEntries.removeAll { $0.missingSince != nil && found.contains($0.id) }
        libraryIsUnsaved = true
    }

    private static func isMissedLater(_ one: LibraryFile.Entry, _ other: LibraryFile.Entry) -> Bool {
        (one.missingSince ?? .distantPast, other.id) > (other.missingSince ?? .distantPast, one.id)
    }
}
