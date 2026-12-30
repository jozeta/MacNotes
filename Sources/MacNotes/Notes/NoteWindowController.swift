import AppKit
import MacNotesCore

/// One note on screen.
@MainActor
final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    private let id: String
    private unowned let controller: AppController
    private let panel: NotePanel
    private let textView: NSTextView
    private let content: NoteContentView
    private var note: Note
    private var isRinging = false
    private var alarmPopover: NSPopover?

    init(note: Note, frame: CGRect, controller: AppController) {
        id = note.id
        self.note = note
        self.controller = controller
        panel = NotePanel(frame: frame)
        textView = Self.makeTextView()
        content = NoteContentView(textView: textView)
        super.init(window: panel)
        panel.contentView = content
        panel.setFrame(frame, display: false)
        panel.delegate = self
        panel.onClose = { [weak self] in self?.hide() }
        textView.delegate = self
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

    private static func makeTextView() -> NSTextView {
        let view = NSTextView(frame: NSRect(origin: .zero, size: FramePlacement.defaultSize))
        view.autoresizingMask = [.width]
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 11, height: 4)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.setAccessibilityLabel("Note text")
        return view
    }

    // MARK: Showing

    /// Behind nothing, but without taking the keyboard from the app in front.
    func showWithoutFocus() { panel.orderFrontRegardless() }

    func focus() {
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    /// In front while it is edited or rings, also with a popover or the colour panel open.
    private func updateLevel() {
        let choosesColor = controller.colorNoteID == id && NSColorPanel.shared.isVisible
        let raised = panel.isKeyWindow || isRinging || alarmPopover?.isShown == true || choosesColor
        panel.apply(position: note.position, raised: raised)
    }

    func update(_ note: Note, problem: String?) {
        self.note = note
        let rings = controller.store.dueAlarms.contains(id)
        if rings, !isRinging { panel.orderFrontRegardless() }
        isRinging = rings
        content.ringingBar.isHidden = !rings
        content.strip.setAlarm(note.alarm.map { AlarmText.time($0) })
        updateLevel()
        panel.title = note.title
        content.apply(note.style)
        content.show(problem: problem)
        let color: NSColor = NoteColors.textIsDark(on: note.style.color) ? .black : .white
        textView.font = .systemFont(ofSize: note.style.fontSize)
        textView.textColor = color
        textView.insertionPointColor = color
        if textView.string != note.text, !textView.hasMarkedText() {
            textView.string = note.text
            textView.undoManager?.removeAllActions()
        }
    }

    func moveOntoAScreen() {
        panel.setFrame(FramePlacement.visible(panel.frame, screens: NSScreen.screens.map(\.visibleFrame)), display: true)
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
        controller.change(id) { $0.position = position }
    }

    @objc func setBackground(_ sender: NSMenuItem) {
        guard let color = sender.representedObject as? RGB else { return }
        controller.change(id) { $0.style.color = color }
    }

    @objc func chooseBackground() { controller.chooseColor(for: id, current: note.style.color) }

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
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc func duplicate() { controller.duplicate(id) }
    @objc func trash() { controller.trash(id) }

    @objc func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(textView.string, forType: .string)
    }

    // MARK: Following the user

    func textDidChange(_ notification: Notification) {
        // Half-composed characters are not the user's text yet; the next change brings the finished one.
        if !textView.hasMarkedText() { controller.setText(textView.string, for: id) }
    }

    func windowDidMove(_ notification: Notification) { controller.setFrame(panel.frame, for: id) }
    func windowDidResize(_ notification: Notification) { controller.setFrame(panel.frame, for: id) }
    func windowDidBecomeKey(_ notification: Notification) {
        content.isFocused = true
        updateLevel()
        panel.orderFrontRegardless()
    }

    func windowDidResignKey(_ notification: Notification) {
        content.isFocused = false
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
