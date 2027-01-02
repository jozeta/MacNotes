import AppKit
import MacNotesCore

/// Owns the notes and their windows. Every change goes through here, so that windows and files keep up.
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let store: NoteStore
    let preferences: Preferences
    private(set) var settingsWindow: NSWindow?
    private var libraryWindow: NSWindow?
    private var helpWindow: NSWindow?
    private lazy var updater = Updater(preferences: preferences)
    private lazy var updateWindow = UpdateWindow(updater: updater)
    private lazy var library = LibraryModel(store: store, actions: self) { [preferences] in preferences.labels }
    private let folder: URL
    private(set) var windows: [String: NoteWindowController] = [:]
    private var statusMenu: StatusMenu?
    private var watcher: FolderWatcher?
    private var saveTimer: Timer?
    private var lastNewFrame: CGRect?
    private var alarmTimer: Timer?
    /// Ends the sound of the newest alarm.
    var soundTimer: Timer?
    private var trashTimer: Timer?
    /// Notes that ring, and when they ring again if nobody dismisses them: at their next repeat.
    var ringing: [String: Date] = [:]
    var serviceLimit = ServiceLimit()
    var alarmSound = NSSound(named: "Glass")
    private let hotKeys = HotKeys()
    let visibility = NoteVisibility()
    private(set) lazy var images = NoteImageCache(store: store)
    let colors = ColorChooser()
    let places = NotePlaces()
    let desktops = Desktops()
    /// Whether notes on top are behind the other windows of this app for now.
    var areNotesBack = false
    /// The note the colour panel is open for.
    var colorNoteID: String? { colors.noteID }

    init(folder: URL, defaults: UserDefaults = .standard) {
        self.folder = folder
        store = NoteStore(folder: folder)
        preferences = Preferences(defaults: defaults)
        super.init()
        store.labelRules = { [preferences] in (preferences.labelsToGive, preferences.noteDefaults) }
        visibility.isInUse = { [weak self] in self?.windows[$0]?.isInUse ?? false }
        places.onMove = { [weak self] id, frame in self?.remember(frame, for: id) }
        places.onSettled = { [weak self] in self?.displaysSettled() }
        places.start()
    }

    // MARK: Starting and quitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard loadNotes() else { return NSApp.terminate(nil) }
        statusMenu = StatusMenu(controller: self)
        preferences.onChange = { [weak self] in self?.applyPreferences() }
        visibility.start { [weak self] in self?.updateWindows() }
        NSApp.servicesProvider = self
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
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(desktopChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        followOwnWindows()
        followTimeZone()
        places.start() // again: the displays may have changed while the notes were read
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NotePanel.mayTakeFocus = true }
        checkForUpdatesAtStart()
        if DataFolder.isInstalledApp { Task { await NotesFocusFilter.readCurrent() } }
    }

    /// Asks until the notes are read or the user quits. Going on without them would show an empty app.
    private func loadNotes() -> Bool {
        while true {
            do {
                try store.load()
                store.removeUnusedImages()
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
        saveBeforeQuitting()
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
        visibility.group = preferences.shownGroup
        visibility.groups = preferences.groups.map(\.id)
        takeBackDeletedLabels()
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
            chooseColor: { [weak self] in self?.chooseDefaultColor() },
            chooseLabelColor: { [weak self] in self?.chooseColor(of: $0) })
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
        library.startSearching()
    }

    /// A click on the Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if store.isLoaded { showLibrary(nil) }
        return false
    }

    // MARK: Notes

    @discardableResult
    func newNote(text: String) -> String? {
        guard store.isLoaded else { return nil }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let frame = FramePlacement.newNote(on: screen?.visibleFrame ?? .zero, after: lastNewFrame)
        lastNewFrame = frame
        let note = store.create(text: text, color: preferences.newNoteColor, position: preferences.newNotePosition, frame: frame)
        store.update(note.id) { ($0.displays, $0.desktop) = (places.current, desktop(for: frame)) }
        open(note.id)
        return note.id
    }

    /// Shows a note and puts the cursor in it.
    func open(_ id: String) {
        store.show(id)
        visibility.open(id)
        changed()
        NotePanel.mayTakeFocus = true
        windows[id]?.focus()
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

    // MARK: Keeping up

    /// Call after any change to the notes: updates the windows, and saves shortly.
    func changed() {
        checkAlarms()
        scheduleSave()
    }

    func updateWindows() {
        let shown = store.notes.filter { $0.state == .onScreen }
        let ids = Set(shown.map(\.id))
        visibility.keepOnly(ids)
        // Not when no note needs it: it is done at every change.
        if shown.contains(where: { $0.desktop != nil }) { desktops.refresh() }
        for (id, window) in windows where !ids.contains(id) {
            windows[id] = nil
            window.close()
        }
        for note in shown {
            if let window = windows[note.id] {
                window.update(note, problem: problem(for: note.id))
            } else {
                let screens = places.screens()
                let frame = (places.frame(for: note) ?? note.frame).map { FramePlacement.visible($0, screens: screens) }
                    ?? FramePlacement.newNote(on: screens.first ?? .zero, after: nil)
                windows[note.id] = NoteWindowController(note: note, frame: frame, controller: self)
                if frame == note.frame { places.opened(note.id) }
            }
            windows[note.id]?.show(showing(note, isRinging: ringing[note.id] != nil))
        }
    }

    /// Shows notes whose alarm is due, and waits for the next one.
    @objc private func checkAlarms() {
        // One time for all of it, so that no alarm falls between two.
        let now = Date.now, due = Set(store.dueAlarms(at: now))
        due.forEach(store.show)
        let new = due.filter { (ringing[$0] ?? .distantPast) <= now }
        // Not one that rang already when all notes were hidden.
        visibility.hiddenForNow.subtract(new)
        ringing = Dictionary(uniqueKeysWithValues: due.map { ($0, store.nextRepeat(of: $0, after: now) ?? .distantFuture) })
        new.forEach(giveRingingLabel)
        updateWindows()
        if due.isEmpty {
            endSound()
        } else if !new.isEmpty {
            alarmSound?.loops = true
            alarmSound?.play()
            // Instead of the end for an earlier alarm, which would cut this one short.
            soundTimer?.invalidate()
            let timer = Timer(timeInterval: 10, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.endSound() } }
            // Also while a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            soundTimer = timer
        }
        setAlarmTimer(after: now)
    }

    func setAlarmTimer(after now: Date) {
        alarmTimer?.invalidate()
        alarmTimer = ([store.nextAlarm(after: now)].compactMap { $0 } + ringing.values.filter { $0 < .distantFuture }).min().map { date in
            let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkAlarms() }
            }
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    }

    private func reload() {
        store.reloadChangedFiles()
        takeBackDeletedLabels()
        changed()
    }

    func scheduleSave() {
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

// MARK: Places, displays and quitting

extension AppController {
    func saveBeforeQuitting() {
        places.commitMoves()
        windows.values.forEach { $0.textView.finishComposing() }
        windows.values.forEach { $0.linksFollowTitle() }
        // May notice that a note was dragged to another desktop, which has to be saved too.
        updateWindows()
        saveNow()
    }

    private func remember(_ frame: CGRect, for id: String) {
        store.update(id) {
            ($0.frame, $0.displays) = (frame, places.current)
            $0.desktop = desktop(of: $0, at: frame)
        }
        scheduleSave()
    }
}

// MARK: Hide All and global shortcuts

extension AppController {
    var allNotesAreHidden: Bool { !visibility.hiddenForNow.isEmpty }

    /// Temporary: the notes still count as on screen.
    @objc func toggleAllNotes(_ sender: Any?) {
        visibility.hiddenForNow = allNotesAreHidden ? [] : Set(store.notes(in: .onScreen).map(\.id))
        if allNotesAreHidden { endSound() } // the button for that is hidden too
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
    @objc func newNoteFromClipboard(_ sender: Any?) { newNote(from: .general) }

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
