import Foundation

extension NoteStore {
    public enum Filter: CaseIterable, Sendable {
        case all, onScreen, hidden, trash

        func includes(_ state: NoteState) -> Bool {
            switch state {
            case .onScreen: self == .all || self == .onScreen
            case .hidden: self == .all || self == .hidden
            case .trashed: self == .trash
            }
        }
    }

    /// The newest change first. Searching ignores case and accents in every language, so "rapa" finds "Räpa".
    public func notes(in filter: Filter, matching query: String = "") -> [Note] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes
            .filter { note in
                filter.includes(note.state)
                    && (query.isEmpty || note.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
            }
            .sorted { ($0.modified, $0.id) > ($1.modified, $1.id) }
    }
}
