import Foundation

/// An unticked checkbox.
public struct NoteTask: Equatable, Sendable {
    /// Where its "-" is, in UTF-16 units.
    public let location: Int
    public let text: String
}

/// Narrows the library down. Everything that is set must be true.
public struct NoteCondition: Equatable, Sendable {
    public var color: RGB?
    /// The id of a label.
    public var label: String?
    public var hasAlarm = false
    public var hasOpenTasks = false

    public init() {}

    public var isEmpty: Bool { self == NoteCondition() }

    func includes(_ note: Note) -> Bool {
        (color == nil || note.color == color) && (label == nil || note.label == label) && (!hasAlarm || note.alarm != nil)
            && (!hasOpenTasks || !note.openTasks.isEmpty)
    }
}

extension Note {
    public var openTasks: [NoteTask] {
        let string = text as NSString
        return MarkdownStyler.spans(in: text).compactMap { span in
            guard case .checkbox(false) = span.kind else { return nil }
            let line = string.lineRange(for: span.range)
            let start = NSMaxRange(span.range)
            let words = string.substring(with: NSRange(location: start, length: NSMaxRange(line) - start))
            return NoteTask(location: span.range.location, text: Note.plain(words))
        }
    }
}

extension NoteStore {
    public enum Filter: CaseIterable, Sendable {
        case all, onScreen, hidden, tasks, trash

        func includes(_ note: Note) -> Bool {
            switch note.state {
            case .onScreen where self == .onScreen, .hidden where self == .hidden: true
            case .onScreen, .hidden: self == .all || (self == .tasks && !note.openTasks.isEmpty)
            case .trashed: self == .trash
            }
        }
    }

    /// Pinned notes first, then the newest change. Searching ignores case and accents in every language, so "rapa"
    /// finds "Räpa".
    public func notes(in filter: Filter, matching query: String = "", where condition: NoteCondition = NoteCondition()) -> [Note] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func isPinned(_ note: Note) -> Bool { note.isPinned && filter != .trash }
        return notes
            .filter { note in
                filter.includes(note) && condition.includes(note)
                    && (query.isEmpty || note.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
            }
            .sorted { isPinned($0) != isPinned($1) ? isPinned($0) : ($0.modified, $0.id) > ($1.modified, $1.id) }
    }

    /// Ticks an open task, if it is still where it was when it was shown.
    public func tick(_ task: NoteTask, in id: String) {
        guard let note = notes.first(where: { $0.id == id }), note.openTasks.contains(task),
              let edit = MarkdownEditing.toggleCheckbox(in: note.text, at: task.location, selection: NSRange()) else { return }
        setText((note.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement), for: id)
    }
}
