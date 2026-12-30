import AppKit
import MacNotesCore

// MARK: What the library does

extension AppController {
    func setPinned(_ isPinned: Bool, _ id: String) { change(id) { $0.isPinned = isPinned } }

    func tick(_ task: NoteTask, in id: String) {
        store.tick(task, in: id)
        changed()
    }
}
