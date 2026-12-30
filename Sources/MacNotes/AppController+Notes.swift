import AppKit
import MacNotesCore

// MARK: What the library does

extension AppController {
    func trash(_ id: String) {
        store.trash(id)
        changed()
    }

    func restore(_ id: String) {
        store.restore(id)
        changed()
    }

    func deletePermanently(_ id: String) {
        store.deletePermanently(id)
        changed()
    }

    func setPinned(_ isPinned: Bool, _ id: String) { change(id) { $0.isPinned = isPinned } }

    func tick(_ task: NoteTask, in id: String) {
        store.tick(task, in: id)
        changed()
    }
}

// MARK: Notes from other apps

extension AppController {
    func newNote(from pasteboard: NSPasteboard) {
        let images = NotePasteboard.images(from: pasteboard).compactMap { try? store.addImage($0) }
        let text = images.map(NoteImages.markdown).joined(separator: "\n")
        newNote(text: images.isEmpty ? NotePasteboard.text(from: pasteboard) ?? "" : text)
    }

    /// The service "New MacNotes Note", for text that is selected in another app. The name is also in make-app.sh.
    @objc func newNoteFromSelection(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        newNote(from: pasteboard)
    }
}

// MARK: Groups

extension AppController {
    @objc func showGroup(_ sender: NSMenuItem) {
        // Saving it also updates the notes.
        preferences.shownGroup = sender.representedObject as? NoteGroup
    }

    func focusChanged(to group: NoteGroup?) {
        visibility.focusGroup = group
        updateWindows()
    }
}

// MARK: Tidy up

extension AppController {
    /// Puts the visible notes of each display in columns, or back.
    @objc func tidyNotes(_ sender: Any?) {
        if places.beforeTidy.isEmpty { tidy() } else { undoTidy() }
    }

    private func tidy() {
        let shown = store.notes(in: .onScreen).map(\.id).filter { windows[$0]?.window?.isVisible == true }
        var before: [String: CGRect] = [:], after: [String: CGRect] = [:]
        for screen in places.screens() {
            let ids = shown.filter { id in
                guard let frame = windows[id]?.window?.frame else { return false }
                return screen.contains(CGPoint(x: frame.midX, y: frame.maxY - FramePlacement.stripHeight / 2))
            }
            let frames = FramePlacement.tidied(ids.compactMap { windows[$0]?.window?.frame }, on: screen)
            for (id, frame) in zip(ids, frames) {
                before[id] = windows[id]?.wholeFrame
                after[id] = windows[id]?.tidy(to: frame)
            }
        }
        places.tidied(after, before: before)
        changed()
    }

    private func undoTidy() {
        for (id, frame) in places.beforeTidy { windows[id]?.place(at: frame, on: places.screens()) }
        places.tidied(places.beforeTidy.filter { windows[$0.key] != nil }, before: [:])
        changed()
    }
}
