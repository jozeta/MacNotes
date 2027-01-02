import AppKit
import MacNotesCore

/// One note on screen.
@MainActor
final class NoteWindowController: NSWindowController, NSWindowDelegate {
    let id: String
    unowned let controller: AppController
    let panel: NotePanel
    let textView = NoteTextView(size: FramePlacement.defaultSize)
    let content: NoteContentView
    private(set) var note: Note
    private var shownStyle: NoteStyle?
    private var shownColor: RGB?
    private var isShownDark = false
    private(set) var isRinging = false
    /// Has the keyboard.
    private(set) var isEdited = false
    /// Only for a note stuck to the desktop: it was opened from the menu, the library or a shortcut, or rang, and has not
    /// been left since.
    private var isInFront = false
    /// Of the whole note, also while it is folded.
    var wholeHeight: CGFloat
    /// The window changes its size by itself: not a move of the note.
    var isChangingSize = false
    /// macOS has said that the window is on the desktop of the note. If it is on another later, the user has dragged it there.
    var isAtHome = false
    /// Where a folded note was, and where it is while it is unfolded only because it rings.
    var unfoldedForNow: (from: CGRect, to: CGRect)?
    /// Where a note was that is too small to show its first line while it rings, and where it is until then.
    var enlargedForNow: (from: CGRect, to: CGRect)?
    private var alarmPopover: NSPopover?
    private var problem: String?
    /// While it is said that something was too long.
    private var refusal: Task<Void, Never>?
    var refusalTime = Duration.seconds(8)
    /// The date in the line that is being written.
    var offer: DateOffer? { didSet { content.offer = offer } }
    var offerTimer: Timer?
    /// Links to the note follow when it gets another one.
    var titleBeforeEditing: String?
    var reducesTransparency = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    init(note: Note, frame: CGRect, controller: AppController) {
        id = note.id
        self.note = note
        self.controller = controller
        wholeHeight = frame.height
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
        content.ringingBar.dismissButton.action = #selector(dismissAlarm)
        content.ringingBar.snoozeButton.target = self
        content.ringingBar.snoozeButton.action = #selector(snoozeAlarm)
        content.strip.onDoubleClick = { [weak self] in self?.toggleFold() }
        content.ribbonView.onClick = { [weak self] in self?.showLabelMenu() }
        content.resizeHandle.onDoubleClick = { [weak self] in self?.fitToText() }
        connectExtras()
        textView.loadImage = { [weak controller] in controller?.images.image($0, canBeSharp: $1) }
        textView.imagesMustWait = { [weak controller, weak textView] path, canBeSharp in
            textView.flatMap { controller?.images.mustWait(for: path, canBeSharp: canBeSharp, in: $0) } ?? false
        }
        textView.onTooLong = { [weak self] in
            NSSound.beep()
            self?.explainRefusal()
        }
        textView.saveImage = { [weak self] in self?.saveImage($0) }
        update(note, problem: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Showing

    /// Behind nothing, but without taking the keyboard from the app in front.
    func setVisible(_ visible: Bool) {
        guard visible != panel.isVisible else { return }
        guard visible else { return panel.orderOut(nil) }
        panel.orderFrontRegardless()
        controller.keepUsedWindowInFront()
    }

    func focus() {
        if note.isFolded { controller.change(id) { $0.isFolded = false } }
        isInFront = true
        updateLevel()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    /// Until it is left, also if a label that it gets by itself puts it on the desktop.
    func stayInFront() { if isEdited { isInFront = true } }

    /// Also while its alarm is chosen or the colour panel is open for it.
    var isInUse: Bool {
        isEdited || alarmPopover?.isShown == true || (controller.colorNoteID == id && NSColorPanel.shared.isVisible)
    }

    /// A note stuck to the desktop stays below the windows of all apps, also when it is clicked. It comes in front only when
    /// it is opened from elsewhere, or rings. Other notes are in front while they are used.
    private func updateLevel() {
        updateOpacity()
        guard note.position == .desktop else {
            let old = panel.level
            panel.apply(position: note.position, raised: isRinging || isInUse, stepsBack: controller.areNotesBack,
                        staysOnDesktop: staysOnDesktop)
            if panel.level != old { controller.keepUsedWindowInFront() }
            return
        }
        if isRinging { isInFront = true }
        panel.apply(position: .desktop, raised: isInFront, staysOnDesktop: staysOnDesktop)
        guard isInFront, !isInUse, !isRinging else { return }
        // Not at once: the keyboard may be on its way to this note, or back from its alarm window.
        DispatchQueue.main.async { [weak self] in
            guard let self, !isInUse, !isRinging else { return }
            isInFront = false
            panel.apply(position: note.position, raised: false, staysOnDesktop: staysOnDesktop)
        }
    }

    func update(_ note: Note, problem: String?) {
        self.note = note
        let rings = controller.store.dueAlarms.contains(id)
        let startsToRing = rings && !isRinging
        isRinging = rings
        content.isRinging = rings
        content.ribbon = NoteRibbon(
            label: controller.preferences.label(note.label), alarm: note.ringsAt.map { AlarmText.time($0) }, isRinging: rings)
        content.strip.lockButton.isHidden = !note.isLocked
        if note.alarm != nil { offer = nil }
        if !rings { endEnlarging() }
        setFolded(note.isFolded && !rings && problem == nil)
        panel.shadowPanel.ribbon = content.ribbonView.ribbon
        if !textView.shows(note.text), !textView.hasMarkedText() { textView.replaceTextFromDisk(note.text) }
        textView.setLocked(note.isLocked || textView.isCut)
        self.problem = problem
        showProblem()
        updateLevel()
        if startsToRing { panel.orderFrontRegardless() }
        panel.title = note.title
        applyStyle()
        content.strip.look = StripLook(theme: controller.preferences.noteStyle.theme, note: note)
        // Last, when everything that needs room is there.
        if startsToRing { enlargeForFirstLine() }
    }

    private func showProblem() {
        let isCut = "This note is too long. Only its beginning is shown, and it cannot be changed here."
        let refused = "That is too long for one note. Put it in another note."
        content.show(problem: problem ?? (content.isFolded ? nil : textView.isCut ? isCut : refusal != nil ? refused : nil))
    }

    /// Long enough to read it, also when the note is saved in the meantime.
    private func explainRefusal() {
        refusal?.cancel()
        refusal = Task { [weak self, refusalTime] in
            guard (try? await Task.sleep(for: refusalTime)) != nil, let self else { return }
            refusal = nil
            showProblem()
            updateOpacity()
        }
        showProblem()
    }

    /// Also when the Mac becomes dark or light.
    func applyStyle() {
        let style = controller.preferences.noteStyle, isDark = panel.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard shownStyle != style || shownColor != note.color || isShownDark != isDark else { return }
        var styleBefore = shownStyle
        styleBefore?.effects.seeThrough = style.effects.seeThrough
        styleBefore?.effects.shine = style.effects.shine
        let onlyPaperChanges = styleBefore == style && shownColor == note.color && isShownDark == isDark
        (shownStyle, shownColor, isShownDark) = (style, note.color, isDark)
        if onlyPaperChanges {
            textView.apply(effects: style.effects)
            return content.apply(textView.paper, padding: style.padding)
        }
        // First, because the room for the ribbon depends on where the text starts.
        textView.apply(style: style, color: note.color, isDark: isDark)
        content.apply(textView.paper, padding: style.padding)
        panel.shadowPanel.update(paper: textView.paper, strength: style.shadow)
    }

    /// At a frame, or where it is now, but always where it can be reached.
    func place(at frame: CGRect?, on screens: [CGRect]) {
        let whole = FramePlacement.visible(frame ?? wholeFrame, screens: screens), old = panel.frame
        wholeHeight = whole.height
        panel.setFrame(content.isFolded ? FramePlacement.folded(whole) : whole, display: true)
        enlargedForNow = nil
        if isRinging { enlargeForFirstLine() }
        // Not dragged by the user, but it may be on another desktop now.
        if panel.frame.minX != old.minX || panel.frame.maxY != old.maxY { askForHome() }
    }

    // MARK: Actions

    @objc func hide() { controller.hide(id) }

    @objc func showNoteMenu(_ sender: Any?) {
        let button = content.strip.menuButton
        makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    @objc func setPosition(_ sender: NSMenuItem) {
        guard let position = sender.representedObject as? PositionMode else { return }
        isInFront = false
        controller.change(id) {
            $0.position = position
            $0.isOnTopForApp = false
        }
        if position == .desktop { giveKeyboardBack() }
    }

    /// The note may now be behind the window of another app.
    func giveKeyboardBack() {
        guard isEdited else { return }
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
        controller.change(id) {
            $0.setAlarm(nil) // nor its repeats
            $0.setAlarm(preset.date(after: .now))
        }
    }

    @objc func removeAlarm() { controller.change(id) { $0.setAlarm(nil) } }

    @objc func chooseAlarm() {
        let picker = AlarmPicker(date: note.alarm.flatMap { $0 > .now ? $0 : nil } ?? AlarmPreset.in1Hour.date(after: .now))
        let popover = NSPopover()
        popover.contentViewController = picker
        popover.behavior = .semitransient
        popover.delegate = self
        picker.onDone = { [weak self, weak popover] date in
            popover?.close()
            guard let self, let date else { return }
            controller.change(id) { $0.setAlarm(date) }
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

    @objc func copyMarkdown() { writeMarkdown(to: .general) }

    func writeMarkdown(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(textView.wholeText ?? textView.string, forType: .string)
    }

    // MARK: Following the user

    private func moved() {
        guard !isChangingSize else { return }
        if !content.isFolded { wholeHeight = wholeFrame.height }
        controller.windowMoved(to: wholeFrame, for: id, byUser: controller.places.isMouseDown())
    }

    func windowDidMove(_ notification: Notification) { moved() }
    func windowDidResize(_ notification: Notification) {
        panel.shadowPanel.follow(panel.frame)
        moved()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        isEdited = true
        content.isFocused = true
        textView.showsSymbolsAtCursor = true
        rememberTitle()
        updateLevel()
        panel.orderFrontRegardless()
    }

    func windowDidResignKey(_ notification: Notification) {
        isEdited = false
        content.isFocused = false
        textView.showsSymbolsAtCursor = false
        updateLevel()
        offer = nil
        linksFollowTitle()
        controller.saveNow()
    }
}

extension NoteWindowController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        alarmPopover = nil
        updateLevel()
    }
}
