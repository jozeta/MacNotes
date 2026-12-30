import AppKit
import MacNotesCore

/// One note on screen.
@MainActor
final class NoteWindowController: NSWindowController, NSWindowDelegate {
    private let id: String
    private unowned let controller: AppController
    private let panel: NotePanel
    private let textView = NoteTextView(size: FramePlacement.defaultSize)
    private let content: NoteContentView
    private var note: Note
    private var shownStyle: NoteStyle?
    private var shownColor: RGB?
    private var isRinging = false
    /// Has the keyboard.
    private var isEdited = false
    /// Only for a note stuck to the desktop: it was opened from the menu, the library or a shortcut, or rang, and has not
    /// been left since.
    private var isInFront = false
    private var alarmPopover: NSPopover?

    init(note: Note, frame: CGRect, controller: AppController) {
        id = note.id
        self.note = note
        self.controller = controller
        panel = NotePanel(frame: frame)
        content = NoteContentView(textView: textView)
        super.init(window: panel)
        panel.contentView = content
        panel.setFrame(frame, display: false)
        panel.delegate = self
        panel.takesKeyboardUnasked = { [weak self] in
            guard let self else { return false }
            return self.note.position != .desktop || isInFront
        }
        panel.onClose = { [weak self] in self?.hide() }
        textView.showsSymbolsAtCursor = false
        textView.onTextChange = { [weak self] text in self?.controller.setText(text, for: note.id) }
        content.strip.hideButton.target = self
        content.strip.hideButton.action = #selector(hide)
        content.strip.menuButton.target = self
        content.strip.menuButton.action = #selector(showNoteMenu(_:))
        content.ringingBar.dismissButton.target = self
        content.ringingBar.dismissButton.action = #selector(removeAlarm)
        update(note, problem: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Showing

    /// Behind nothing, but without taking the keyboard from the app in front.
    func setVisible(_ visible: Bool) {
        guard visible != panel.isVisible else { return }
        if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    func focus() {
        isInFront = true
        updateLevel()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    /// Also while its alarm is chosen or the colour panel is open for it.
    private var isInUse: Bool {
        isEdited || alarmPopover?.isShown == true || (controller.colorNoteID == id && NSColorPanel.shared.isVisible)
    }

    /// A note stuck to the desktop stays below the windows of all apps, also when it is clicked. It comes in front only when
    /// it is opened from elsewhere, or rings. Other notes are in front while they are used.
    private func updateLevel() {
        guard note.position == .desktop else { return panel.apply(position: note.position, raised: isRinging || isInUse) }
        if isRinging { isInFront = true }
        panel.apply(position: .desktop, raised: isInFront)
        guard isInFront, !isInUse, !isRinging else { return }
        // Not at once: the keyboard may be on its way to this note, or back from its alarm window.
        DispatchQueue.main.async { [weak self] in
            guard let self, !isInUse, !isRinging else { return }
            isInFront = false
            panel.apply(position: note.position, raised: false)
        }
    }

    func update(_ note: Note, problem: String?) {
        self.note = note
        let rings = controller.store.dueAlarms.contains(id)
        let startsToRing = rings && !isRinging
        isRinging = rings
        content.ringingBar.isHidden = !rings
        content.strip.setAlarm(note.alarm.map { AlarmText.time($0) })
        updateLevel()
        if startsToRing { panel.orderFrontRegardless() }
        panel.title = note.title
        content.show(problem: problem)
        let style = controller.preferences.noteStyle
        if shownStyle != style || shownColor != note.color {
            shownStyle = style
            shownColor = note.color
            let paper = NotePaper(theme: style.theme, color: note.color)
            content.apply(paper, padding: style.padding)
            panel.shadowPanel.update(paper: paper, strength: style.shadow)
            textView.apply(style: style, color: note.color)
        }
        if textView.string != note.text, !textView.hasMarkedText() { textView.replaceTextFromDisk(note.text) }
    }

    /// At a frame, or where it is now, but always where it can be reached.
    func place(at frame: CGRect?, on screens: [CGRect]) {
        panel.setFrame(FramePlacement.visible(frame ?? panel.frame, screens: screens), display: true)
    }

    // MARK: Actions

    @objc func hide() { controller.hide(id) }

    @objc func showNoteMenu(_ sender: Any?) {
        let menu = NoteMenu.make(for: note, target: self, now: .now)
        let button = content.strip.menuButton
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    @objc func setPosition(_ sender: NSMenuItem) {
        guard let position = sender.representedObject as? PositionMode else { return }
        isInFront = false
        controller.change(id) { $0.position = position }
        guard position == .desktop, isEdited else { return }
        // Gives the keyboard back: the note may now be behind the window of another app.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    @objc func setBackground(_ sender: NSMenuItem) {
        guard let color = sender.representedObject as? RGB else { return }
        controller.change(id) { $0.color = color }
    }

    @objc func chooseBackground() { controller.chooseColor(for: id, current: note.color) }

    @objc func setAlarmPreset(_ sender: NSMenuItem) {
        guard let preset = sender.representedObject as? AlarmPreset else { return }
        controller.change(id) { $0.alarm = preset.date(after: .now) }
    }

    @objc func removeAlarm() { controller.change(id) { $0.alarm = nil } }

    @objc func chooseAlarm() {
        let picker = AlarmPicker(date: note.alarm.flatMap { $0 > .now ? $0 : nil } ?? AlarmPreset.in1Hour.date(after: .now))
        let popover = NSPopover()
        popover.contentViewController = picker
        popover.behavior = .semitransient
        popover.delegate = self
        picker.onDone = { [weak self, weak popover] date in
            popover?.close()
            guard let self, let date else { return }
            controller.change(id) { $0.alarm = date }
        }
        alarmPopover = popover
        updateLevel()
        popover.show(relativeTo: content.strip.bounds, of: content.strip, preferredEdge: .minY)
        // It would get the level of the note, and open behind other windows when that is stuck to the desktop.
        popover.contentViewController?.view.window?.level = .floating
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc func duplicate() { controller.duplicate(id) }
    @objc func trash() { controller.trash(id) }

    @objc func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(textView.string, forType: .string)
    }

    // MARK: Following the user

    private func moved() { controller.windowMoved(to: panel.frame, for: id, byUser: NSEvent.pressedMouseButtons != 0) }

    func windowDidMove(_ notification: Notification) { moved() }
    func windowDidResize(_ notification: Notification) {
        panel.shadowPanel.follow(panel.frame)
        moved()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        isEdited = true
        content.isFocused = true
        textView.showsSymbolsAtCursor = true
        updateLevel()
        panel.orderFrontRegardless()
    }

    func windowDidResignKey(_ notification: Notification) {
        isEdited = false
        content.isFocused = false
        textView.showsSymbolsAtCursor = false
        updateLevel()
        controller.saveNow()
    }
}

extension NoteWindowController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        alarmPopover = nil
        updateLevel()
    }
}
