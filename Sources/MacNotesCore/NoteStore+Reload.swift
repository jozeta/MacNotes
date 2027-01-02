import Foundation

// MARK: What other apps change while the app runs

extension NoteStore {
    /// Takes over what other apps changed in the notes folder. A note with unsaved text is left to `flush()`, which
    /// keeps both versions. A note whose file is gone is written again: notes are deleted in the app, not in Finder.
    public func reloadChangedFiles() {
        // Without a folder all files are gone. With a link in its place nothing is known.
        guard isLoaded, case .success(let folder) = Result(catching: openNotesIfPresent),
              let allFiles = try? textFiles(in: folder) else { return }
        for id in followRenames(allFiles, in: folder) {
            (knownHashes[id], readStamps[id]) = (nil, nil)
            unsavedTexts.insert(id)
        }
        // Files can come and go, but what was read of them stays. The user's own notes come first, and loaded ones before others.
        let indices = Dictionary(notes.indices.map { (notes[$0].id, $0) }) { first, _ in first }
        let entries = Dictionary(unreadableEntries.map { ($0.id, $0) }) { first, _ in first }
        let elsewhere = notes.filter(\.isFromElsewhere)
        var places = (all: limits.files - notes.count, elsewhere: limits.files / 2 - elsewhere.count)
        var room = (all: limits.bytes - Self.size(notes), elsewhere: limits.bytes / 2 - Self.size(elsewhere), reading: limits.bytes)
        var leftOut = 0, returned: Set<String> = []
        func isElsewhere(_ id: String) -> Bool {
            if let index = indices[id] { return notes[index].isFromElsewhere }
            return entries[id].map { $0.isFromElsewhere == true || $0.missingSince != nil } ?? true
        }
        func rank(_ id: String) -> Int { (isElsewhere(id) ? 2 : 0) + (indices[id] == nil ? 1 : 0) }
        let count = notes.count
        let changed = allFiles.filter { !unsavedTexts.contains($0.id) && readStamps[$0.id] != $0.stamp }
        for file in changed.map({ (rank($0.id), $0.stamp.size, $0) }).sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }).map(\.2) {
            let index = indices[file.id], isElsewhere = isElsewhere(file.id), old = index.map { notes[$0].text.utf8.count } ?? 0
            let most = min(NoteFile.maximumSize, room.reading, old + max(0, isElsewhere ? min(room.all, room.elsewhere) : room.all))
            guard file.sizeToRead <= most, index != nil || places.all > 0 && (!isElsewhere || places.elsewhere > 0) else {
                leftOut += 1
                continue
            }
            guard let data = read(file, in: folder, upTo: most, room: &room.reading, leftOut: &leftOut) else { continue }
            guard take(data, of: file, at: index, entry: entries[file.id]) else { continue }
            room.all -= data.count - old
            room.elsewhere -= isElsewhere ? data.count - old : 0
            guard index == nil else { continue }
            returned.insert(file.id)
            places.all -= 1
            if isElsewhere { places.elsewhere -= 1 }
        }
        unreadableEntries.removeAll { returned.contains($0.id) }
        giveBackSettings(to: (count..<notes.count).filter { entries[notes[$0].id]?.isAbout(knownHashes[notes[$0].id]) != true })
        notices.removeAll { if case .tooManyFiles = $0 { true } else { false } }
        if leftOut > 0 { notices.append(.tooManyFiles(leftOut)) }
    }

    private static func size(_ notes: [Note]) -> Int { notes.reduce(0) { $0 + $1.text.utf8.count } }

    /// Whether the notes have another text now.
    private func take(_ data: Data, of file: TextFile, at index: Int?, entry: LibraryFile.Entry?) -> Bool {
        let id = file.id, hash = LibraryFile.hash(data)
        readStamps[id] = file.stamp
        guard hash != knownHashes[id] else { return false }
        guard let text = String(data: data, encoding: .utf8) else {
            report(.unreadableFile(file.name))
            return false
        }
        notices.removeAll { $0 == .unreadableFile(file.name) }
        knownHashes[id] = hash
        if let index {
            guard !notes[index].text.isWritten(like: text) else { return false }
            changeText(at: index, to: text)
            notes[index].modified = currentDate
        } else {
            notes.append(note(entry, id: id, text: text, hash: hash, file: file))
        }
        libraryIsUnsaved = true
        return true
    }

    /// nil if it cannot be read.
    private func read(_ file: TextFile, in folder: OpenFolder?, upTo most: Int, room: inout Int, leftOut: inout Int) -> Data? {
        willRead(file)
        do {
            let data = try folder?.read(file.name, limit: most)
            room -= data?.count ?? 0
            return data
        } catch where file.lacksRoom(error, limit: most) {
            // It has grown, and may have been read up to there.
            (leftOut, room) = (leftOut + 1, room - most)
        } catch CocoaError.fileReadTooLarge {
            room -= min(most, file.sizeToRead)
            // Not tried again until it changes.
            readStamps[file.id] = file.stamp
            report(.unreadableFile(file.name))
        } catch {}
        return nil
    }

    /// Finds notes whose file was renamed, and returns the ids of those whose file is really gone.
    private func followRenames(_ files: [TextFile], in folder: OpenFolder?) -> [String] {
        let present = Set(files.map(\.id))
        let gone = notes.filter { knownHashes[$0.id] != nil && !present.contains($0.id) }
        guard !gone.isEmpty else { return [] }
        let entries = Dictionary(unreadableEntries.map { ($0.id, $0) }) { first, _ in first }
        let known = Set(notes.map(\.id)), names = Set(gone.map { $0.id.lowercased() })
        // Also with the three bytes that some editors write before the text.
        let sizes = Set(gone.flatMap { [$0.text.utf8.count, $0.text.utf8.count + 3] })
        // While text is unsaved, the size of its file is not known.
        let isAnySize = gone.contains { unsavedTexts.contains($0.id) }
        let indices = Dictionary(notes.indices.map { (notes[$0].id, $0) }) { first, _ in first }
        // Those with the same text take turns.
        var byHash = Dictionary(grouping: gone.reversed().map(\.id)) { knownHashes[$0] ?? "" }
        let byName = Dictionary(gone.map { ($0.id.lowercased(), $0.id) }) { first, _ in first }
        var missing = Set(gone.map(\.id)), left = limits.bytes
        // Not all of them: there can be very many. Those with the same name in other letters come first,
        // and those of notes that were left out last.
        let unread = files.filter { !known.contains($0.id) }
        let unknown = unread.filter { entries[$0.id] == nil } + unread.filter { entries[$0.id] != nil }
        let named = unknown.filter { names.contains($0.id.lowercased()) }
        let others = unknown.filter { !names.contains($0.id.lowercased()) && (isAnySize || sizes.contains($0.stamp.size)) }
        for file in (named + others).prefix(limits.files) where !missing.isEmpty && file.stamp.size <= left {
            let id = file.id
            let most = min(NoteFile.maximumSize, left), data = try? folder?.read(file.name, limit: most)
            left -= data?.count ?? file.sizeToRead
            // Not one that comes back with its own text, after it could not be read.
            guard let data, case let hash = LibraryFile.hash(data), entries[id].map({ $0.textHash != nil && $0.textHash != hash }) ?? true
            else { continue }
            var found = byName[id.lowercased()].flatMap { missing.contains($0) ? $0 : nil }
            while found == nil, let old = byHash[hash]?.popLast() { found = missing.contains(old) ? old : nil }
            guard let old = found, let index = indices[old] else { continue }
            notes[index].id = id
            knownHashes[id] = knownHashes.removeValue(forKey: old)
            if unsavedTexts.remove(old) != nil { unsavedTexts.insert(id) }
            missing.remove(old)
            if entries[id] != nil { unreadableEntries.removeAll { $0.id == id } }
            if String(data: data, encoding: .utf8) != nil { notices.removeAll { $0 == .unreadableFile(file.name) } }
            libraryIsUnsaved = true
        }
        return gone.map(\.id).filter(missing.contains)
    }

    static let mostNotices = 1000

    func report(_ notice: StoreNotice) {
        // More than anyone reads, and each is compared with all the others.
        if notices.count < Self.mostNotices, !notices.contains(notice) { notices.append(notice) }
    }
}
