import Foundation

/// Links between notes: "[[title]]". They hold the title, so that the files can be read without the app.
extension NoteStore {
    /// The note that a link leads to. Of several with the same title, the first.
    public func note(titled title: String) -> Note? {
        let title = Note.plain(title)
        return notes.first { note in
            !note.isTrashed && note.writtenTitle.map { Self.isSame($0, title) } ?? false && !Self.isOnlyALink(note, to: title)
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

    /// Lets the links to a note follow its new title. They stay as they are if they would lead to another note, or if the
    /// title cannot be in a link.
    public func titleChanged(of id: String, from old: String) {
        guard let new = notes.first(where: { $0.id == id })?.writtenTitle, note(titled: old) == nil, note(titled: new)?.id == id,
              new.utf16.count <= MarkdownStyler.longestNoteLink, Self.links(in: "[[\(new)]]").map(\.title) == [new] else { return }
        for note in notesToSearch(for: old) {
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
        }
    }

    /// The notes that may link to the title. Up to 10 million characters of the user's own and 2 million of those from elsewhere, the
    /// short ones first: reading more would stop the app for a while.
    private func notesToSearch(for title: String) -> [Note] {
        func search(_ notes: [Note], upTo most: Int) -> [Note] {
            var left = most
            return notes.map { ($0, $0.text.utf16.count) }.sorted { $0.1 < $1.1 }.prefix { _, length in
                left -= length
                return left >= 0
            }
            .map(\.0)
        }
        let linking = notes.filter { $0.text.contains("[[") }
        // Or a link with symbols, which are not a part of the title.
        let symbols = #"\[\[[^\[\]\n]*[*_~=`\\][^\[\]\n]*\]\]"#
        let own = linking.filter {
            !$0.isFromElsewhere && ($0.text.range(of: title, options: .caseInsensitive) != nil
                || $0.text.range(of: symbols, options: .regularExpression) != nil)
        }
        return search(own, upTo: 10_000_000) + search(linking.filter(\.isFromElsewhere), upTo: 2_000_000)
    }

    private struct Link { let title: String, range: NSRange }

    private static func links(in text: String) -> [Link] {
        guard text.contains("[[") else { return [] }
        return MarkdownStyler.spans(in: text).compactMap { span in
            guard case .noteLink(let title) = span.kind else { return nil }
            // Most have no symbols, and need not be read once more.
            let hasSymbols = title.utf8.contains { !(48...57).contains($0) && !(65...90).contains($0 & 0xDF) && $0 != 32 && $0 < 128 }
            return Link(title: hasSymbols || title.first?.isNumber == true ? Note.plain(title) : title, range: span.range)
        }
        .sorted { $0.range.location < $1.range.location }
    }

    private static func isSame(_ one: String, _ other: String) -> Bool { one.compare(other, options: .caseInsensitive) == .orderedSame }
}

extension Note {
    var isTrashed: Bool { if case .trashed = state { true } else { false } }
}
