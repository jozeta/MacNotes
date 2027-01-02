import Foundation

/// Links between notes: "[[title]]". They hold the title, so that the files can be read without the app.
extension NoteStore {
    /// The note that a link leads to. Of several with the same title, the first.
    public func note(titled title: String) -> Note? {
        // As titles are read.
        let title = Note.plain(title).withoutEndlessMarks
        // Many first lines of other apps can be made to take long to read.
        var left = 2_000_000
        return notes.first { note in
            guard !note.isTrashed else { return false }
            guard !note.isFromElsewhere || left > 0 else { return note.plainlyHasTitle(title) }
            let (written, length) = note.readTitle()
            if note.isFromElsewhere { left -= length }
            return written.map { Self.isSame($0, title) } ?? false && !Self.isOnlyALink(note, to: title)
        }
    }

    /// The first line of such a note reads like the title of the other one.
    private static func isOnlyALink(_ note: Note, to title: String) -> Bool {
        note.titleLine.map { links(in: $0).contains { isSame($0.title, title) } } ?? false
    }

    /// What links to the note are called. nil if it has no title of its own, or only a link to another note.
    public func linkTitle(of id: String) -> String? {
        guard let note = notes.first(where: { $0.id == id }), let title = note.writtenTitle, !Self.isOnlyALink(note, to: title)
        else { return nil }
        return title
    }

    public func notesLinking(to id: String) -> [Note] {
        guard let title = notes.first(where: { $0.id == id })?.writtenTitle, note(titled: title)?.id == id else { return [] }
        let linking = Set(notesToSearch(for: title).filter { note in
            note.id != id && !note.isTrashed && Self.links(in: note.text).contains { Self.isSame($0.title, title) }
        }.map(\.id))
        return notes.filter { linking.contains($0.id) }
    }

    /// After the first, each needs a look at a million characters, which is more than most people write.
    private static let mostTitles = 10

    /// Lets the links to a note follow its new title. A title can hold such a link itself, so the links to that note follow too. Only so
    /// many, and each note once: titles can link to each other in a circle.
    public func titleChanged(of id: String, from old: String) {
        var changed = [(id: id, old: old)], next = 0
        while next < changed.count {
            for note in linksFollow(changed[next].id, from: changed[next].old, isFirst: next == 0)
            where changed.count < Self.mostTitles && !changed.contains(where: { $0.id == note.id }) { changed.append(note) }
            next += 1
        }
    }

    /// Returns the notes of the user that have another title now, with the old one. Links stay as they are if they would lead to another
    /// note, or if the title cannot be in a link.
    private func linksFollow(_ id: String, from old: String, isFirst: Bool) -> [(id: String, old: String)] {
        guard let new = notes.first(where: { $0.id == id })?.writtenTitle, note(titled: old) == nil, note(titled: new)?.id == id,
              new.utf16.count <= MarkdownStyler.longestNoteLink, Self.links(in: "[[\(new)]]").map(\.title) == [new] else { return [] }
        var changed: [(id: String, old: String)] = []
        for note in notesToSearch(for: old, in: isFirst ? notes : Self.shortest(of: notes, upTo: 1_000_000)) {
            // In one go: each change in a long text moves all that comes after it.
            let written = note.text as NSString, text = NSMutableString()
            var position = 0
            for link in Self.links(in: note.text) where Self.isSame(link.title, old) {
                text.append(written.substring(with: NSRange(position..<link.range.location)))
                text.append(new)
                position = NSMaxRange(link.range)
            }
            guard position > 0 else { continue }
            text.append(written.substring(from: position))
            let result = text as String
            // One that becomes too long could not be changed any more, or not even be saved.
            guard result.utf8.count <= NoteFile.maximumSize, LongText.shown(result) == nil || LongText.shown(note.text) != nil
            else { continue }
            // It is not a change by the user, so the order in the library stays.
            setText(result, for: note.id, keepingDate: true)
            // A very long title is cut, so no link holds it.
            guard !note.isFromElsewhere, let title = note.writtenTitle, title.utf16.count < MarkdownStyler.longestNoteLink,
                  !Self.isOnlyALink(note, to: title) else { continue }
            var copy = note
            copy.text = result
            if copy.writtenTitle != title { changed.append((note.id, title)) }
        }
        return changed
    }

    /// The notes that may link to the title. Up to 10 million characters of the user's own and 2 million of those from elsewhere, the
    /// short ones first: reading more would stop the app for a while.
    private func notesToSearch(for title: String, in some: [Note]? = nil) -> [Note] {
        let notes = some ?? notes
        return Self.shortest(of: notes.filter { !$0.isFromElsewhere && Self.mayLink($0.text, to: title) }, upTo: 10_000_000)
            + Self.shortest(of: notes.filter { $0.isFromElsewhere && $0.text.contains("[[") }, upTo: 2_000_000)
    }

    /// As many notes as fit in so many characters.
    private static func shortest(of notes: [Note], upTo most: Int) -> [Note] {
        var left = most
        return notes.map { ($0, $0.text.utf16.count) }.sorted { $0.1 < $1.1 }.prefix { _, length in
            left -= length
            return left >= 0
        }
        .map(\.0)
    }

    /// Reads the text once. Searching for the title in it can take hours in text that was made for that.
    private static func mayLink(_ text: String, to title: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            var start: Int?, hasSymbols = false
            for (index, byte) in bytes.enumerated() {
                switch byte {
                case 91: // [
                    (start, hasSymbols) = (index > 0 && bytes[index - 1] == 91 ? index + 1 : nil, false)
                case 93: // ]
                    guard let first = start else { continue }
                    start = nil
                    // At most three bytes for each UTF-16 unit.
                    guard index + 1 < bytes.count, bytes[index + 1] == 93, index - first <= 3 * MarkdownStyler.longestNoteLink
                    else { continue }
                    // Only the parser knows what symbols mean.
                    if hasSymbols { return true }
                    let written = (String(bytes: bytes[first..<index], encoding: .utf8) ?? "").trimmingCharacters(in: .whitespaces)
                    if isSame(written.withoutEndlessMarks, title) { return true }
                case 10, 13: start = nil
                default: hasSymbols = hasSymbols || isSymbol(byte)
                }
            }
            return false
        }
    }

    /// ASCII that is not a letter, a digit or a space.
    private static func isSymbol(_ byte: UInt8) -> Bool {
        !(48...57).contains(byte) && !(65...90).contains(byte & 0xDF) && byte != 32 && byte < 128
    }

    private struct Link { let title: String, range: NSRange }

    private static func links(in text: String) -> [Link] {
        guard text.contains("[[") else { return [] }
        return MarkdownStyler.spans(in: text).compactMap { span in
            guard case .noteLink(let title) = span.kind else { return nil }
            // Most have no symbols, and need not be read once more.
            let hasSymbols = title.utf8.contains(where: isSymbol)
            let plain = hasSymbols || title.first?.isNumber == true ? Note.plain(title) : title
            return Link(title: plain.withoutEndlessMarks, range: span.range)
        }
        .sorted { $0.range.location < $1.range.location }
    }

    private static func isSame(_ one: String, _ other: String) -> Bool { one.compare(other, options: .caseInsensitive) == .orderedSame }
}

extension Note {
    var isTrashed: Bool { if case .trashed = state { true } else { false } }
}
