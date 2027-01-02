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
            && (!hasOpenTasks || note.openTaskCount > 0)
    }
}

extension Note {
    public var openTasks: [NoteTask] {
        let string = text as NSString
        return MarkdownStyler.checkboxes(in: text).filter { !$0.isDone }.map { box in
            let start = NSMaxRange(box.range)
            // More than fits anywhere it is shown.
            let words = string.substring(with: NSRange(location: start, length: min(NSMaxRange(box.line) - start, 10_000)))
            return NoteTask(location: box.range.location, text: Note.plain(words))
        }
    }

    public var openTaskCount: Int { MarkdownStyler.checkboxes(in: text).filter { !$0.isDone }.count }
}

private extension Unicode.Scalar {
    /// Only such marks make searching slow: the order of all that follow each other is compared.
    var isSorted: Bool { value >= 0x300 && properties.canonicalCombiningClass != .notReordered }
}

extension String {
    /// A letter can have any number of accents and other marks, and searching takes hours with very many. No language has this many.
    var withoutEndlessMarks: String {
        let most = 50
        var run = 0, isEndless = false
        for scalar in unicodeScalars {
            run = scalar.isSorted ? run + 1 : 0
            if run > most { isEndless = true; break }
        }
        guard isEndless else { return self }
        run = 0
        return String(String.UnicodeScalarView(unicodeScalars.filter { scalar in
            run = scalar.isSorted ? run + 1 : 0
            return run <= most
        }))
    }
}

/// Looks for text as it is written, and then as a note shows it: "fresh milk" is also in "**fresh** milk".
private struct TextSearch {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private let query: String
    /// The longest word, if there is more than that. Only lines with it are read without their symbols, which takes longer.
    private let word: String?
    /// How many characters of such lines are read at most, in the user's own notes and in those from elsewhere.
    private var left = (own: 2_000_000, elsewhere: 500_000)

    init(_ query: String) {
        self.query = query
        let words = query.split { !$0.isLetter && !$0.isNumber }
        word = words.max { $0.count < $1.count }.flatMap { $0.count < query.count ? String($0) : nil }
    }

    mutating func finds(_ note: Note) -> Bool {
        if query.isEmpty { return true }
        let text = note.text.withoutEndlessMarks
        if text.range(of: query, options: Self.options) != nil { return true }
        guard let word, text.utf8.contains(where: Self.isSymbol) else { return false }
        return note.isFromElsewhere ? finds(word, in: text, &left.elsewhere) : finds(word, in: text, &left.own)
    }

    private func finds(_ word: String, in text: String, _ left: inout Int) -> Bool {
        let string = text as NSString
        var position = 0
        while left > 0 {
            let rest = NSRange(location: position, length: string.length - position)
            let match = string.range(of: word, options: Self.options, range: rest)
            guard match.location != NSNotFound else { return false }
            let line = string.lineRange(for: match)
            position = NSMaxRange(line)
            // Finding a short line takes time too.
            left -= max(line.length, 50)
            guard left > 0 else { return false }
            let written = string.substring(with: line)
            guard written.utf8.contains(where: Self.isSymbol) else { continue }
            if Note.plain(written).withoutEndlessMarks.range(of: query, options: Self.options) != nil { return true }
        }
        return false
    }

    /// One that a note can hide: * [ ] _ ` ~ =
    private static func isSymbol(_ byte: UInt8) -> Bool { [42, 61, 91, 93, 95, 96, 126].contains(byte) }
}

extension NoteStore {
    public enum Filter: CaseIterable, Sendable {
        case all, onScreen, hidden, tasks, trash

        func includes(_ note: Note) -> Bool {
            switch note.state {
            case .onScreen where self == .onScreen, .hidden where self == .hidden: true
            case .onScreen, .hidden: self == .all || (self == .tasks && note.openTaskCount > 0)
            case .trashed: self == .trash
            }
        }
    }

    /// Pinned notes first, then the newest change. Searching ignores case and accents in every language, so "rapa"
    /// finds "Räpa".
    public func notes(in filter: Filter, matching query: String = "", where condition: NoteCondition = NoteCondition()) -> [Note] {
        var search = TextSearch(query.trimmingCharacters(in: .whitespacesAndNewlines))
        func isPinned(_ note: Note) -> Bool { note.isPinned && filter != .trash }
        return notes
            .filter { note in
                filter.includes(note) && condition.includes(note) && search.finds(note)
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
