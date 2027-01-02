import MacNotesCore
import Observation
import SwiftUI

/// What the library can do to notes. The app also keeps windows and files up to date.
@MainActor
protocol LibraryActions: AnyObject {
    func open(_ id: String)
    func hide(_ id: String)
    func trash(_ id: String)
    func restore(_ id: String)
    func duplicate(_ id: String)
    func deletePermanently(_ id: String)
    func newNote()
    func setPinned(_ isPinned: Bool, _ id: String)
    func tick(_ task: NoteTask, in id: String)
}

/// What the library shows, and which note is selected.
@MainActor @Observable
final class LibraryModel {
    let store: NoteStore
    @ObservationIgnored private unowned let actions: LibraryActions

    var filter = NoteStore.Filter.all
    var query = ""
    private var chosenCondition = NoteCondition()
    /// Without a label that has been deleted since.
    var condition: NoteCondition {
        get {
            var condition = chosenCondition
            if !labels.contains(where: { $0.id == condition.label }) { condition.label = nil }
            return condition
        }
        set { chosenCondition = newValue }
    }
    var isSearching = false
    var selection: String?
    /// Waiting for the user to confirm.
    var noteToDelete: Note?
    /// Tiles per row, for the arrow keys.
    @ObservationIgnored var columns = 1

    @ObservationIgnored private let allLabels: () -> [NoteLabel]
    var labels: [NoteLabel] { allLabels() }

    init(store: NoteStore, actions: LibraryActions, labels: @escaping () -> [NoteLabel] = { NoteLabel.standard }) {
        allLabels = labels
        self.store = store
        self.actions = actions
    }

    var notes: [Note] { store.notes(in: filter, matching: query, where: condition) }

    /// Puts the cursor in the search field. It stays on when the user clicks elsewhere, and turning on what is on does nothing.
    func startSearching() {
        guard isSearching else { return isSearching = true }
        isSearching = false
        // Once the window has noticed.
        DispatchQueue.main.async { self.isSearching = true }
    }

    // MARK: Selection

    func selectFirst() { selection = notes.first?.id }

    func move(_ direction: MoveCommandDirection) {
        let notes = notes
        guard let index = notes.firstIndex(where: { $0.id == selection }) else { return selectFirst() }
        let next: Int
        switch direction {
        case .left: next = max(index - 1, 0)
        case .right: next = min(index + 1, notes.count - 1)
        case .up: next = index < columns ? index : index - columns
        case .down:
            let isInLastRow = index / columns == (notes.count - 1) / columns
            next = isInLastRow ? index : min(index + columns, notes.count - 1)
        @unknown default: next = index
        }
        selection = notes[next].id
    }

    func openSelected() {
        if let note = notes.first(where: { $0.id == selection }) { open(note) }
    }

    /// The Delete key: to the trash, or out of it for good.
    func deleteSelected() {
        guard let note = notes.first(where: { $0.id == selection }) else { return }
        if note.isTrashed { noteToDelete = note } else { trash(note) }
    }

    // MARK: Actions

    /// A note in the trash has to be restored first.
    func open(_ note: Note) {
        if !note.isTrashed { actions.open(note.id) }
    }

    func hide(_ note: Note) { keepingSelection(from: note) { actions.hide(note.id) } }
    func trash(_ note: Note) { keepingSelection(from: note) { actions.trash(note.id) } }
    func restore(_ note: Note) { keepingSelection(from: note) { actions.restore(note.id) } }
    func duplicate(_ note: Note) { actions.duplicate(note.id) }
    func newNote() { actions.newNote() }
    func togglePin(_ note: Note) { actions.setPinned(!note.isPinned, note.id) }
    func tick(_ task: NoteTask, in note: Note) { actions.tick(task, in: note.id) }

    /// Beside a place: how much is in it.
    func count(of filter: NoteStore.Filter) -> Int {
        let notes = store.notes(in: filter)
        return filter == .tasks ? notes.reduce(0) { $0 + $1.openTaskCount } : notes.count
    }

    func confirmDeletion() {
        guard let note = noteToDelete else { return }
        noteToDelete = nil
        keepingSelection(from: note) { actions.deletePermanently(note.id) }
    }

    /// When the selected note leaves the list, the one that takes its place is selected.
    private func keepingSelection(from note: Note, _ action: () -> Void) {
        let index = notes.firstIndex { $0.id == note.id }
        action()
        let left = notes
        guard selection == note.id, let index, !left.contains(where: { $0.id == note.id }) else { return }
        selection = left.isEmpty ? nil : left[min(index, left.count - 1)].id
    }

    // MARK: Words

    struct EmptyState {
        let title: String
        let symbol: String
        let text: String
    }

    var emptyState: EmptyState? {
        guard notes.isEmpty else { return nil }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let title = "No Results for “\(query)”"
            return EmptyState(title: title, symbol: "magnifyingglass", text: "Check the spelling or try another word.")
        }
        if !condition.isEmpty {
            let symbol = "line.3.horizontal.decrease.circle"
            return EmptyState(title: "No Matching Notes", symbol: symbol, text: "Clear the filter to see more.")
        }
        return switch filter {
        case .tasks: EmptyState(title: "No Open Tasks", symbol: "checklist", text: "Checkboxes you have not ticked are listed here.")
        case .all: EmptyState(title: "No Notes Yet", symbol: "note.text", text: "Press ⌘N to write your first note.")
        case .onScreen: EmptyState(title: "No Notes on Screen", symbol: "macwindow", text: "Double-click a hidden note to show it.")
        case .hidden: EmptyState(title: "No Hidden Notes", symbol: "eye.slash", text: "Notes you hide are kept here.")
        case .trash: EmptyState(title: "Trash Is Empty", symbol: "trash", text: "Notes you move to the trash are kept here for a while.")
        }
    }

    var messages: [String] { Self.messages(for: store.notices) }

    static func messages(for notices: [StoreNotice]) -> [String] {
        let unreadable = notices.filter { if case .unreadableFile = $0 { true } else { false } }.count
        // Each on a line of its own would leave no room for the notes.
        guard unreadable > 3 else { return notices.compactMap(message) }
        let others = notices.filter { if case .unreadableFile = $0 { false } else { true } }
        return ["\(unreadable < 1000 ? "" : "At least ")\(unreadable) files could not be read as text or are larger than 10 MB, "
            + "so they are not shown here. They have not been changed."] + others.compactMap(message)
    }

    /// nil for what is shown on the note itself.
    static func message(for notice: StoreNotice) -> String? {
        switch notice {
        case .saveFailed: nil
        case .libraryReset: "The colours, positions and alarms of your notes could not be read and were reset. All texts are intact."
        case .libraryDamaged:
            "Some colours, positions, labels or alarms could not be read and were reset. The rest of your notes and all texts are intact."
        case .unreadableFile(let name):
            "“\(name)” could not be read as text or is larger than 10 MB, so it is not shown here. It has not been changed."
        case .tooManyFiles(1):
            "1 file in your notes folder is not shown here, because the folder holds too much. It has not been changed."
        case .tooManyFiles(let count):
            "\(count) files in your notes folder are not shown here, because the folder holds too much. They have not been changed."
        case .librarySaveFailed(let message): "Colours, positions and alarms could not be saved: \(message)"
        case .deleteFailed(_, let message): "A note could not be deleted: \(message)"
        case .notesFolderMissing:
            "Your notes folder is missing. If you moved it, quit MacNotes, put the folder back and start MacNotes again."
        }
    }
}

extension Note {
    var isTrashed: Bool { if case .trashed = state { true } else { false } }
}

extension NoteStore.Filter {
    var title: String {
        switch self {
        case .all: "All Notes"
        case .onScreen: "On Screen"
        case .hidden: "Hidden"
        case .tasks: "Open Tasks"
        case .trash: "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .all: "note.text"
        case .onScreen: "macwindow"
        case .hidden: "eye.slash"
        case .tasks: "checklist"
        case .trash: "trash"
        }
    }
}
