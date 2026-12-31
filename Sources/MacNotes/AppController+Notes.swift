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
        guard store.isLoaded else { return }
        let images = Self.adding(NotePasteboard.images(from: pasteboard), with: store.addImage)
        if let problem = images.problem {
            NSApp.activate()
            NoteWindowController.imageAlert(problem).runModal()
            guard !images.paths.isEmpty else { return }
        }
        let text = images.paths.map(NoteImages.markdown).joined(separator: "\n")
        newNote(text: images.paths.isEmpty ? NotePasteboard.text(from: pasteboard) ?? "" : text)
    }

    /// Those that could be added, and why another could not.
    static func adding(_ data: [Data], with add: (Data) throws -> String) -> (paths: [String], problem: (any Error)?) {
        var paths: [String] = [], problem: (any Error)?
        for image in data {
            do { paths.append(try add(image)) } catch { problem = error }
        }
        return (paths, problem)
    }

    /// The service "New MacNotes Note", for text that is selected in another app. The name is also in make-app.sh.
    @objc func newNoteFromSelection(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        // Only text: another app must not be able to name a file for MacNotes to read.
        newNote(text: NotePasteboard.text(from: pasteboard) ?? "")
    }
}

// MARK: Labels

extension AppController {
    func chooseColor(of label: NoteLabel) {
        colors.begin(current: label.color, noteID: nil) { [weak self] color in
            guard let self, let index = preferences.labels.firstIndex(where: { $0.id == label.id }) else { return }
            preferences.labels[index].color = color
        }
        colors.show()
        updateWindows()
    }

    /// Notes with a label that was deleted go back to the defaults. Not only at that moment: a note may not have been
    /// readable then.
    func takeBackDeletedLabels() {
        for label in preferences.deletedLabels {
            for note in store.notes where note.label == label.id {
                store.update(note.id) { $0.labelWasDeleted(label, defaults: preferences.noteDefaults) }
            }
        }
        for note in store.notes where preferences.label(note.label) != nil { store.update(note.id) { $0.labelExists() } }
    }

    func showLabelSettings() {
        showSettings(nil)
        if let settingsWindow { SettingsWindow.selectLabels(in: settingsWindow) }
    }
}

// MARK: Groups

extension AppController {
    @objc func showGroup(_ sender: NSMenuItem) {
        // Saving it also updates the notes.
        preferences.shownGroup = sender.representedObject as? NoteGroup
    }

    /// nil when no Focus decides.
    func focusChanged(to choice: FocusChoice?) {
        visibility.focus = choice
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
        // Also those that were hidden since, for when they are shown again.
        let ids = Set(store.notes.map(\.id))
        places.tidied(places.beforeTidy.filter { ids.contains($0.key) }, before: [:])
        changed()
    }
}

// MARK: Before the notes are read

extension AppController: NSMenuItemValidation {
    /// Its shortcuts would still work while the app says that the notes could not be read.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { store.isLoaded }
}

// MARK: Alarms and problems

extension AppController {
    func endSound() {
        soundTimer?.invalidate()
        soundTimer = nil
        alarmSound?.stop()
    }

    func problem(for id: String) -> String? {
        for notice in store.notices {
            if case .saveFailed(id, let message) = notice { return "Not saved: \(message)" }
        }
        return nil
    }
}
