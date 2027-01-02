import AppKit
import MacNotesCore

// MARK: What the library does

extension AppController {
    func hide(_ id: String) {
        // A new note would seem to be empty, and be discarded.
        windows[id]?.textView.finishComposing()
        store.hide(id)
        changed()
        saveNow()
    }

    func trash(_ id: String) {
        windows[id]?.textView.finishComposing()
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

    func duplicate(_ id: String) {
        guard let original = store.notes.first(where: { $0.id == id }), let copy = store.duplicate(id) else { return }
        store.update(copy.id) {
            $0.frame = original.frame?.offsetBy(dx: 24, dy: -24)
            $0.displays = original.displays
        }
        open(copy.id)
    }

    func setPinned(_ isPinned: Bool, _ id: String) { change(id) { $0.isPinned = isPinned } }

    func tick(_ task: NoteTask, in id: String) {
        store.tick(task, in: id)
        changed()
    }
}

// MARK: Text and links

extension AppController {
    func setText(_ text: String, for id: String) {
        let old = store.notes.first { $0.id == id }
        store.setText(text, for: id)
        let new = store.notes.first { $0.id == id }
        guard new?.label != old?.label else { return scheduleSave() }
        // Its new label may put it in a group that is not shown, but the user is writing in it.
        visibility.open(id)
        if new?.position == .desktop, old?.position != .desktop { windows[id]?.stayInFront() }
        changed()
    }

    /// Makes the note if there is none.
    func openNote(titled title: String) {
        if let note = store.note(titled: title) { open(note.id) } else { newNote(text: title) }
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
        guard images.paths.isEmpty else { return _ = newNote(text: text) }
        do {
            newNote(text: try Self.text(from: pasteboard))
        } catch {
            let alert = NSAlert()
            alert.messageText = "The note could not be made"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }

    private struct TooLong: LocalizedError { let errorDescription: String? }

    /// Text that could not be changed in a note is refused.
    static func text(from pasteboard: NSPasteboard) throws -> String {
        let text = NotePasteboard.text(from: pasteboard) ?? ""
        if let refusal = ServiceLimit.refusal(of: text) { throw TooLong(errorDescription: refusal) }
        return text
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
        if let refusal = serviceLimit.refusal(at: ProcessInfo.processInfo.systemUptime) { return error.pointee = refusal as NSString }
        // Only text: another app must not be able to name a file for MacNotes to read.
        do { newNote(text: try Self.text(from: pasteboard)) } catch let problem { error.pointee = problem.localizedDescription as NSString }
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
                store.update(note.id, byUser: false) { $0.labelWasDeleted(label, defaults: preferences.noteDefaults) }
            }
        }
        for note in store.notes where preferences.label(note.label) != nil { store.update(note.id, byUser: false) { $0.labelExists() } }
    }

    func giveRingingLabel(_ id: String) {
        store.update(id, byUser: false) { $0.alarmRang(labels: preferences.labelsToGive, defaults: preferences.noteDefaults, now: .now) }
    }

    func showLabelSettings() { showSettings(tab: SettingsWindow.labels) }
    func showGroupSettings() { showSettings(tab: SettingsWindow.groups) }

    private func showSettings(tab: String) {
        showSettings(nil)
        if let settingsWindow { SettingsWindow.select(tab, in: settingsWindow) }
    }
}

// MARK: Groups

extension AppController {
    @objc func showGroup(_ sender: NSMenuItem) {
        // Saving it also updates the notes.
        preferences.shownGroup = sender.representedObject as? String
    }

    /// nil when no Focus decides.
    func focusChanged(to choice: FocusChoice?) {
        visibility.focus = choice
        updateWindows()
    }
}

// MARK: Time zone

extension AppController {
    /// It may also have changed while MacNotes was closed.
    func followTimeZone() {
        NotificationCenter.default.addObserver(self, selector: #selector(timeZoneChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        timeZoneChanged()
    }

    @objc private func timeZoneChanged() {
        store.keepAlarmsAtTheirTime()
        changed()
    }
}

// MARK: Tidy up

extension AppController {
    private var notesToTidy: [String] {
        store.notes(in: .onScreen).filter { showing($0, isRinging: false) == .here }.map(\.id)
            .filter { windows[$0]?.window?.isVisible == true }
    }

    /// Whether there are visible notes that Tidy Up has not put in their place yet.
    var canTidy: Bool { notesToTidy.contains { places.beforeTidy[$0] == nil } }

    /// Puts the visible notes of each display in columns.
    @objc func tidyNotes(_ sender: Any?) {
        let shown = notesToTidy
        var before: [String: CGRect] = [:], after: [String: CGRect] = [:]
        for screen in places.screens() {
            // Also those that are mostly out of sight.
            let ids = shown.filter { windows[$0]?.screen == screen }
            let frames = FramePlacement.tidied(ids.compactMap { windows[$0]?.window?.frame }, on: screen)
            for (id, frame) in zip(ids, frames) {
                before[id] = windows[id]?.wholeFrame
                after[id] = windows[id]?.tidy(to: frame)
            }
        }
        // Undo brings all notes back to where the user had them, also after notes were added and tidied too.
        places.tidied(after, before: before.merging(places.beforeTidy) { _, first in first })
        changed()
    }

    @objc func undoTidy(_ sender: Any?) {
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
