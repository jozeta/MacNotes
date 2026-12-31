import AppKit
import MacNotesCore

// MARK: Lock and transparency

extension NoteWindowController {
    /// The parts of a note that this file is about.
    func connectExtras() {
        content.strip.lockButton.target = self
        content.strip.lockButton.action = #selector(toggleLock)
        content.offerButton.target = self
        content.offerButton.action = #selector(acceptOffer)
        content.strip.foldButton.target = self
        content.strip.foldButton.action = #selector(toggleFold)
        content.strip.fitButton.target = self
        content.strip.fitButton.action = #selector(fitToText)
        content.onAppearanceChange = { [weak self] in self?.applyStyle() }
        content.onHover = { [weak self] in self?.updateOpacity() }
        textView.onLineChange = { [weak self] in self?.scheduleOffer() }
        textView.openNote = { [weak self] in self?.controller.openNote(titled: $0) }
    }

    @objc func toggleLock() {
        // Before the window is updated with the text of the note.
        textView.finishComposing()
        controller.change(id) { $0.isLocked.toggle() }
    }

    @objc func toggleTransparent() { controller.change(id) { $0.isTransparent.toggle() } }

    /// Solid whenever it is read or needs attention.
    func updateOpacity() {
        let preferences = controller.preferences
        let isTransparent = (note.isTransparent || preferences.allNotesAreTransparent) && !content.isHovered && !isInUse
            && !isRinging && !content.hasProblem && !reducesTransparency()
        let opacity = isTransparent ? preferences.transparency.opacity : 1
        for window in [panel, panel.shadowPanel] where window.alphaValue != opacity { window.alphaValue = opacity }
    }
}

// MARK: Offering an alarm

extension NoteWindowController {
    /// Not at every letter.
    func scheduleOffer() {
        offerTimer?.invalidate()
        guard isEdited, controller.preferences.offersAlarms else { return }
        offerTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateOffer() }
        }
    }

    func updateOffer() {
        let isPossible = isEdited && controller.preferences.offersAlarms && note.alarm == nil && !note.isLocked
        offer = isPossible ? DateOffer.find(in: textView.currentLine, now: .now) : nil
    }

    @objc func acceptOffer() {
        guard let offer else { return }
        controller.change(id) { $0.setAlarm(offer.date) }
    }
}

// MARK: Links

extension NoteWindowController {
    /// An empty title is on its way to another one, so the old one is remembered.
    func rememberTitle() { titleBeforeEditing = controller.store.linkTitle(of: id) ?? titleBeforeEditing }

    /// When the note is left, because half a title is not one.
    func linksFollowTitle() {
        guard let old = titleBeforeEditing, let new = controller.store.linkTitle(of: id), old != new else { return }
        titleBeforeEditing = new
        controller.store.titleChanged(of: id, from: old)
    }

    @objc func openLinkedNote(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { controller.open(id) }
    }
}

// MARK: Menu

extension NoteWindowController {
    func makeMenu() -> NSMenu {
        let preferences = controller.preferences, desktops = controller.desktops
        desktops.refresh()
        let display = desktops.display(at: panel.frame)
        let context = NoteMenu.Context(
            groups: preferences.groups, linkedFrom: controller.store.notesLinking(to: id), offer: offer,
            allAreTransparent: preferences.allNotesAreTransparent,
            desktops: display.map { display in
                display.desktops.enumerated().map { index, id in
                    NoteMenu.Desktop(id: id, number: display.firstNumber + index, isShown: id == display.current)
                }
            } ?? [])
        return NoteMenu.make(
            for: note, target: self, now: .now, apps: NoteVisibility.runningApps, labels: preferences.labelsToGive, context: context)
    }

    @objc func editGroups() { controller.showGroupSettings() }
}
