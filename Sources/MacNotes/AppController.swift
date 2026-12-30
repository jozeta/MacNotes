import AppKit
import MacNotesCore

/// Owns the notes and their windows. Every change goes through here, so that windows and files keep up.
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let store: NoteStore
    private let folder: URL
    private var windows: [String: NoteWindowController] = [:]
    private var statusMenu: StatusMenu?
    private var watcher: FolderWatcher?
    private var saveTimer: Timer?
    private var lastNewFrame: CGRect?

    init(folder: URL) {
        self.folder = folder
        store = NoteStore(folder: folder)
    }

    // MARK: Starting and quitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard loadNotes() else { return NSApp.terminate(nil) }
        statusMenu = StatusMenu(controller: self)
        watcher = FolderWatcher(folder: folder.appending(path: "Notes")) { [weak self] in self?.reload() }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(saveNow), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NotePanel.mayTakeFocus = true }
    }

    /// Asks until the notes are read or the user quits. Going on without them would show an empty app.
    private func loadNotes() -> Bool {
        while true {
            do {
                try store.load()
                return true
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = "Your notes could not be read"
                alert.informativeText = "\(error.localizedDescription)\n\nNothing has been changed. The notes are in \(folder.path)."
                alert.addButton(withTitle: "Try Again")
                alert.addButton(withTitle: "Quit")
                NSApp.activate()
                if alert.runModal() != .alertFirstButtonReturn { return false }
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { reload() }
    func applicationDidResignActive(_ notification: Notification) { saveNow() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        saveNow()
        guard store.hasUnsavedChanges else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Some changes could not be saved"
        alert.informativeText = "If you quit now, they are lost. Copy the text you need, or free up space on the disk and try again."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    // MARK: Notes

    func newNote(text: String = "") {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let frame = FramePlacement.newNote(on: screen?.visibleFrame ?? .zero, after: lastNewFrame)
        lastNewFrame = frame
        let note = store.create(text: text, style: .standard, position: .onTop, frame: frame)
        open(note.id)
    }

    /// Shows a note and puts the cursor in it.
    func open(_ id: String) {
        store.show(id)
        changed()
        NotePanel.mayTakeFocus = true
        windows[id]?.focus()
    }

    func hide(_ id: String) {
        store.hide(id)
        changed()
        saveNow()
    }

    func trash(_ id: String) {
        store.trash(id)
        changed()
    }

    func duplicate(_ id: String) {
        guard let original = store.notes.first(where: { $0.id == id }), let copy = store.duplicate(id) else { return }
        store.update(copy.id) { $0.frame = original.frame?.offsetBy(dx: 24, dy: -24) }
        open(copy.id)
    }

    func setText(_ text: String, for id: String) {
        store.setText(text, for: id)
        scheduleSave()
    }

    func setFrame(_ frame: CGRect, for id: String) {
        store.update(id) { $0.frame = frame }
        scheduleSave()
    }

    // MARK: Keeping up

    /// Call after any change to the notes: updates the windows, and saves shortly.
    func changed() {
        updateWindows()
        scheduleSave()
    }

    private func updateWindows() {
        let shown = store.notes.filter { $0.state == .onScreen }
        let ids = Set(shown.map(\.id))
        for (id, window) in windows where !ids.contains(id) {
            windows[id] = nil
            window.close()
        }
        for note in shown {
            if let window = windows[note.id] {
                window.update(note, problem: problem(for: note.id))
            } else {
                let screens = NSScreen.screens.map(\.visibleFrame)
                let frame = note.frame.map { FramePlacement.visible($0, screens: screens) }
                    ?? FramePlacement.newNote(on: screens.first ?? .zero, after: nil)
                let window = NoteWindowController(note: note, frame: frame, controller: self)
                windows[note.id] = window
                window.showWithoutFocus()
            }
        }
    }

    private func problem(for id: String) -> String? {
        for notice in store.notices {
            if case .saveFailed(id, let message) = notice { return "Not saved: \(message)" }
        }
        return nil
    }

    private func reload() {
        store.reloadChangedFiles()
        changed()
    }

    private func scheduleSave() {
        guard store.hasUnsavedChanges else { return }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    @objc func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        store.flush()
        updateWindows()
    }

    @objc private func screensChanged() {
        for window in windows.values { window.moveOntoAScreen() }
    }

    // MARK: Menu actions

    @objc func newNote(_ sender: Any?) { newNote() }
    @objc func newNoteFromClipboard(_ sender: Any?) { newNote(text: NSPasteboard.general.string(forType: .string) ?? "") }

    @objc func openNoteFromMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { open(id) }
    }

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(sender)
    }

    @objc func quit(_ sender: Any?) { NSApp.terminate(sender) }
}
