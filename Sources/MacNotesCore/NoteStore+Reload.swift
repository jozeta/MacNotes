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
        let own = notes.filter { !$0.isFromElsewhere }.map(\.id) + unreadableEntries.filter { $0.isFromElsewhere != true }.map(\.id)
        var (files, leftOut) = readable(allFiles, own: Set(own))
        // Files can come and go, but what was read of them stays.
        var room = limits.bytes - notes.reduce(0) { $0 + $1.text.utf8.count }
        var places = limits.files / 2 - notes.count(where: \.isFromElsewhere)
        for file in files where !unsavedTexts.contains(file.id) && readStamps[file.id] != file.stamp {
            let index = index(of: file.id), old = index.map { notes[$0].text.utf8.count } ?? 0
            let isTooLarge = file.stamp.size > NoteFile.maximumSize
            guard isTooLarge || file.stamp.size - old <= room, index != nil || places > 0 else {
                leftOut += 1
                continue
            }
            guard let data = read(file, in: folder), data.count - old <= room else { continue }
            guard take(data, of: file, at: index) else { continue }
            room -= data.count - old
            if index == nil { places -= 1 }
        }
        notices.removeAll { if case .tooManyFiles = $0 { true } else { false } }
        if leftOut > 0 { notices.append(.tooManyFiles(leftOut)) }
    }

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
        let known = Set(notes.map(\.id)), names = Set(gone.map { $0.id.lowercased() }), sizes = Set(gone.map(\.text.utf8.count))
        // While text is unsaved, the size of its file is not known.
        let isAnySize = gone.contains { unsavedTexts.contains($0.id) }
        var missing = gone.map(\.id)
        for file in files where !missing.isEmpty && !known.contains(file.id) {
            let id = file.id
            // Not all of them: there can be very many.
            guard isAnySize || sizes.contains(file.stamp.size) || names.contains(id.lowercased()),
                  let hash = (try? folder?.read(file.name, limit: NoteFile.maximumSize)).map(LibraryFile.hash),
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
        if !notices.contains(notice) { notices.append(notice) }
    }
}
