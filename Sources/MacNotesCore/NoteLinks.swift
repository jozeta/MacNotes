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
        let line = note.text.split(whereSeparator: \.isNewline).first { !Note.plain(String($0)).isEmpty }
        return line.map { links(in: String($0)).contains { isSame($0.title, title) } } ?? false
    }

    /// What links to the note are called. nil if it has no title of its own, or only a link to another note.
    public func linkTitle(of id: String) -> String? {
        guard let note = notes.first(where: { $0.id == id }), let title = note.writtenTitle, !Self.isOnlyALink(note, to: title)
        else { return nil }
        return title
    }

    public func notesLinking(to id: String) -> [Note] {
        guard let title = notes.first(where: { $0.id == id })?.writtenTitle, note(titled: title)?.id == id else { return [] }
        return notes.filter { note in
            note.id != id && !note.isTrashed && Self.links(in: note.text).contains { Self.isSame($0.title, title) }
        }
    }

    /// Lets the links to a note follow its new title. They stay as they are if they would lead to another note, or if the
    /// title cannot be in a link.
    public func titleChanged(of id: String, from old: String) {
        guard let new = notes.first(where: { $0.id == id })?.writtenTitle, note(titled: old) == nil, note(titled: new)?.id == id,
              new.utf16.count <= MarkdownStyler.longestNoteLink, Self.links(in: "[[\(new)]]").map(\.title) == [new] else { return }
        for note in notes {
            let text = NSMutableString(string: note.text)
            for link in Self.links(in: note.text).reversed() where Self.isSame(link.title, old) {
                text.replaceCharacters(in: link.range, with: new)
            }
            // It is not a change by the user, so the order in the library stays.
            setText(text as String, for: note.id, keepingDate: true)
        }
    }

    private struct Link { let title: String, range: NSRange }

    private static func links(in text: String) -> [Link] {
        guard text.contains("[[") else { return [] }
        return MarkdownStyler.spans(in: text).compactMap { span in
            if case .noteLink(let title) = span.kind { Link(title: Note.plain(title), range: span.range) } else { nil }
        }
        .sorted { $0.range.location < $1.range.location }
    }

    private static func isSame(_ one: String, _ other: String) -> Bool { one.compare(other, options: .caseInsensitive) == .orderedSame }
}

extension Note {
    var isTrashed: Bool { if case .trashed = state { true } else { false } }
}
