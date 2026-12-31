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
        // Files can come and go, but what was read of them stays. Those of loaded notes come first, then the user's own, then the others.
        let loaded = Set(notes.map(\.id)), own = Set(unreadableEntries.filter { $0.isFromElsewhere != true }.map(\.id))
        let elsewhere = notes.filter(\.isFromElsewhere)
        var places = (all: limits.files - notes.count, elsewhere: limits.files / 2 - elsewhere.count)
        var room = (all: limits.bytes - Self.size(notes), elsewhere: limits.bytes / 2 - Self.size(elsewhere), reading: limits.bytes)
        var leftOut = 0
        func kind(_ file: TextFile) -> Int { loaded.contains(file.id) ? 0 : own.contains(file.id) ? 1 : 2 }
        for file in allFiles.map({ (kind($0), $0.stamp.size, $0) }).sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }).map(\.2)
        where !unsavedTexts.contains(file.id) && readStamps[file.id] != file.stamp {
            let index = index(of: file.id), old = index.map { notes[$0].text.utf8.count } ?? 0, isNew = kind(file) == 2
            // One that is too large by itself is not read, but reported.
            let size = file.stamp.size > NoteFile.maximumSize ? 0 : file.stamp.size
            func fits(_ size: Int) -> Bool { size - old <= room.all && (!isNew || size <= room.elsewhere) }
            guard fits(size), size <= room.reading, index != nil || places.all > 0 && (!isNew || places.elsewhere > 0) else {
                leftOut += 1
                continue
            }
            room.reading -= size
            // It may have grown in between.
            guard let data = read(file, in: folder), fits(data.count), take(data, of: file, at: index) else { continue }
            room.all -= data.count - old
            guard index == nil else { continue }
            places.all -= 1
            if isNew { (places.elsewhere, room.elsewhere) = (places.elsewhere - 1, room.elsewhere - data.count) }
        }
        notices.removeAll { if case .tooManyFiles = $0 { true } else { false } }
        if leftOut > 0 { notices.append(.tooManyFiles(leftOut)) }
    }

    private static func size(_ notes: [Note]) -> Int { notes.reduce(0) { $0 + $1.text.utf8.count } }

    /// Whether the notes have another text now.
    private func take(_ data: Data, of file: TextFile, at index: Int?) -> Bool {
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
            let entry = unreadableEntries.first { $0.id == id }
            unreadableEntries.removeAll { $0.id == id }
            notes.append(note(entry, id: id, text: text, hash: hash, file: file))
        }
        libraryIsUnsaved = true
        return true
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
    private func followRenames(_ files: [TextFile], in folder: OpenFolder?) -> [String] {
        let present = Set(files.map(\.id))
        let gone = notes.filter { knownHashes[$0.id] != nil && !present.contains($0.id) }
        guard !gone.isEmpty else { return [] }
        let known = Set(notes.map(\.id)), names = Set(gone.map { $0.id.lowercased() })
        // Also with the three bytes that some editors write before the text.
        let sizes = Set(gone.flatMap { [$0.text.utf8.count, $0.text.utf8.count + 3] })
        // While text is unsaved, the size of its file is not known.
        let isAnySize = gone.contains { unsavedTexts.contains($0.id) }
        var missing = gone.map(\.id), left = limits.bytes
        // Not all of them: there can be very many. Those with the same name in other letters come first.
        let unknown = files.filter { !known.contains($0.id) }
        let named = unknown.filter { names.contains($0.id.lowercased()) }
        let others = unknown.filter { !names.contains($0.id.lowercased()) && (isAnySize || sizes.contains($0.stamp.size)) }
        for file in named + others where !missing.isEmpty && file.stamp.size <= left {
            let id = file.id
            left -= file.stamp.size
            guard let hash = (try? folder?.read(file.name, limit: NoteFile.maximumSize)).map(LibraryFile.hash),
                  let old = missing.first(where: { knownHashes[$0] == hash || $0.lowercased() == id.lowercased() }),
                  let index = index(of: old) else { continue }
            notes[index].id = id
            knownHashes[id] = knownHashes.removeValue(forKey: old)
            if unsavedTexts.remove(old) != nil { unsavedTexts.insert(id) }
            missing.removeAll { $0 == old }
            libraryIsUnsaved = true
        }
        return missing
    }

    func report(_ notice: StoreNotice) {
        // More than anyone reads, and each is compared with all the others.
        if notices.count < 1000, !notices.contains(notice) { notices.append(notice) }
    }
}
