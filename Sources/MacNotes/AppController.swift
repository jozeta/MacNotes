import AppKit
import MacNotesCore

/// Owns the notes and their windows. Every change goes through here, so that windows and files keep up.
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let store: NoteStore
    let preferences: Preferences
    private var settingsWindow: NSWindow?
    private var libraryWindow: NSWindow?
    private var helpWindow: NSWindow?
    private lazy var updater = Updater(preferences: preferences)
    private lazy var updateWindow = UpdateWindow(updater: updater)
    private lazy var library = LibraryModel(store: store, actions: self)
    private let folder: URL
    private(set) var windows: [String: NoteWindowController] = [:]
    private var statusMenu: StatusMenu?
    private var watcher: FolderWatcher?
    private var saveTimer: Timer?
    private var lastNewFrame: CGRect?
    private var alarmTimer: Timer?
    private var trashTimer: Timer?
    private var ringing: Set<String> = []
    var alarmSound = NSSound(named: "Glass")
    private let hotKeys = HotKeys()
    /// On screen, but out of sight until Show All or the next start.
    private var hiddenForNow: Set<String> = []
    private let colors = ColorChooser()
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) }
    private lazy var knownScreens = screens()
    /// While the app moves notes because the displays changed.
    private var isPlacing = false
    /// The note the colour panel is open for.
    var colorNoteID: String? { colors.noteID }

    init(folder: URL) {
        self.folder = folder
        store = NoteStore(folder: folder)
        preferences = Preferences(defaults: .standard)
    }

    // MARK: Starting and quitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard loadNotes() else { return NSApp.terminate(nil) }
        statusMenu = StatusMenu(controller: self)
        preferences.onChange = { [weak self] in self?.applyPreferences() }
        hotKeys.onPress = { [weak self] in self?.run($0) }
        applyPreferences()
        emptyOldTrash()
        trashTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.emptyOldTrash() }
        }
        watcher = FolderWatcher(folder: folder.appending(path: "Notes")) { [weak self] in self?.reload() }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(saveNow), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkAlarms), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(checkAlarms), name: .NSSystemClockDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NotePanel.mayTakeFocus = true }
        checkForUpdatesAtStart()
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

    // MARK: Settings

    private func applyPreferences() {
        let policy: NSApplication.ActivationPolicy = preferences.showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            // Changing it sends the app to the back, with the settings the user is looking at.
            if settingsWindow?.isVisible == true { DispatchQueue.main.async { self.showSettings(nil) } }
        }
        hotKeys.update(preferences.shortcuts)
        changed()
    }

    /// At the start and once a day, not when the setting changes: trying out "7 days" must not delete anything at once.
    private func emptyOldTrash() {
        store.purgeTrash(olderThanDays: preferences.trashDays)
        changed()
    }

    @objc func showSettings(_ sender: Any?) {
        let window = settingsWindow ?? SettingsWindow.make(
            preferences: preferences, hotKeys: hotKeys, loginItem: LoginItem(),
            notesFolder: folder.appending(path: "Notes", directoryHint: .isDirectory),
            chooseColor: { [weak self] in self?.chooseDefaultColor() })
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Library

    @objc func showLibrary(_ sender: Any?) {
        let window = libraryWindow ?? LibraryWindow.make(model: library)
        if libraryWindow == nil { window.setFrameAutosaveName("Library") }
        libraryWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc func searchNotes(_ sender: Any?) {
        showLibrary(sender)
        library.isSearching = true
    }

    /// A click on the Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showLibrary(nil)
        return false
    }

    // MARK: Notes

    func newNote(text: String) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let frame = FramePlacement.newNote(on: screen?.visibleFrame ?? .zero, after: lastNewFrame)
        lastNewFrame = frame
        let note = store.create(text: text, color: preferences.newNoteColor, position: preferences.newNotePosition, frame: frame)
        open(note.id)
    }

    /// Shows a note and puts the cursor in it.
    func open(_ id: String) {
        store.show(id)
        hiddenForNow.remove(id)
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
        store.update(copy.id) { $0.frame = original.frame?.offsetBy(dx: 24, dy: -24) }
        open(copy.id)
    }

    /// For colour, position and alarm.
    func change(_ id: String, _ change: (inout Note) -> Void) {
        store.update(id, change)
        changed()
    }

    func chooseColor(for id: String, current: RGB) {
        colors.begin(current: current, noteID: id) { [weak self] color in self?.change(id) { $0.color = color } }
        colors.show()
        updateWindows()
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard notification.object is NSColorPanel else { return }
        colors.end()
        updateWindows()
    }

    func setText(_ text: String, for id: String) {
        store.setText(text, for: id)
        scheduleSave()
    }

    // MARK: Keeping up

    /// Call after any change to the notes: updates the windows, and saves shortly.
    func changed() {
        checkAlarms()
        scheduleSave()
    }

    private func updateWindows() {
        let shown = store.notes.filter { $0.state == .onScreen }
        let ids = Set(shown.map(\.id))
        hiddenForNow.formIntersection(ids)
        for (id, window) in windows where !ids.contains(id) {
            windows[id] = nil
            window.close()
        }
        for note in shown {
            if let window = windows[note.id] {
                window.update(note, problem: problem(for: note.id))
            } else {
                let screens = screens()
                let frame = note.frame.map { FramePlacement.visible($0, screens: screens) }
                    ?? FramePlacement.newNote(on: screens.first ?? .zero, after: nil)
                let window = NoteWindowController(note: note, frame: frame, controller: self)
                windows[note.id] = window
            }
            windows[note.id]?.setVisible(!hiddenForNow.contains(note.id))
        }
    }

    /// Shows notes whose alarm is due, and waits for the next one.
    @objc private func checkAlarms() {
        let due = Set(store.dueAlarms)
        due.forEach(store.show)
        hiddenForNow.subtract(due)
        updateWindows()
        if due.isEmpty {
            alarmSound?.stop()
        } else if !due.isSubset(of: ringing) {
            alarmSound?.loops = true
            alarmSound?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.alarmSound?.stop() }
        }
        ringing = due
        alarmTimer?.invalidate()
        alarmTimer = store.nextAlarm.map { date in
            let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkAlarms() }
            }
            RunLoop.main.add(timer, forMode: .common)
            return timer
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
}

// MARK: Places and displays

extension AppController {
    /// Remembers where the user puts a note. When a display is disconnected, macOS and the app move its notes to another
    /// one: that is not remembered, so that they can return.
    func windowMoved(to frame: CGRect, for id: String, byUser: Bool) {
        guard !isPlacing else { return }
        if !byUser {
            let screens = screens(), stored = store.notes.first { $0.id == id }?.frame
            guard screens == knownScreens, stored.map({ FramePlacement.visible($0, screens: screens) == $0 }) ?? true else { return }
        }
        store.update(id) { $0.frame = frame }
        scheduleSave()
    }

    @objc func screensChanged() {
        knownScreens = screens()
        isPlacing = true
        for window in windows.values { window.place(on: knownScreens) }
        isPlacing = false
    }
}

// MARK: Hide All and global shortcuts

extension AppController {
    var allNotesAreHidden: Bool { !hiddenForNow.isEmpty }

    /// Temporary: the notes still count as on screen.
    @objc func toggleAllNotes(_ sender: Any?) {
        hiddenForNow = allNotesAreHidden ? [] : Set(store.notes(in: .onScreen).map(\.id))
        updateWindows()
    }

    private func run(_ action: ShortcutAction) {
        switch action {
        case .newNote: newNote()
        case .hideAll: toggleAllNotes(nil)
        case .library: showLibrary(nil)
        }
    }
}

// MARK: Updates

extension AppController {
    /// Not in a development build, which must not be replaced by a release.
    private func checkForUpdatesAtStart() {
        guard DataFolder.isInstalledApp else { return }
        _ = updateWindow
        Task { await updater.checkAtStart() }
    }

    @objc func checkForUpdates(_ sender: Any?) {
        if DataFolder.isInstalledApp { updateWindow.checkNow() }
    }
}

// MARK: Default colour

extension AppController {
    private func chooseDefaultColor() {
        colors.begin(current: preferences.newNoteColor, noteID: nil) { [weak self] in self?.preferences.newNoteColor = $0 }
        colors.show()
        updateWindows()
    }
}

// MARK: Menu actions

extension AppController: LibraryActions {
    func newNote() { newNote(text: "") }
    @objc func newNote(_ sender: Any?) { newNote() }
    @objc func newNoteFromClipboard(_ sender: Any?) { newNote(text: NSPasteboard.general.string(forType: .string) ?? "") }

    @objc func openNoteFromMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { open(id) }
    }

    @objc func showMarkdownHelp(_ sender: Any?) {
        let window = helpWindow ?? MarkdownHelp.makeWindow()
        helpWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc func showAbout(_ sender: Any?) {
        showSettings(sender)
        if let settingsWindow { SettingsWindow.selectAbout(in: settingsWindow) }
    }

    @objc func quit(_ sender: Any?) { NSApp.terminate(sender) }
}
