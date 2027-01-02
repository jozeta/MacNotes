import AppKit
import MacNotesCore

// MARK: Folding and size

extension NoteWindowController {
    /// Where the note is, also while only its strip is shown.
    var wholeFrame: CGRect { content.isFolded ? FramePlacement.unfolded(panel.frame, height: wholeHeight) : ownFrame }

    /// Without the room it has only while it rings.
    private var ownFrame: CGRect {
        guard let enlargedForNow, panel.frame.height == enlargedForNow.to.height else { return panel.frame }
        if panel.frame == enlargedForNow.to { return enlargedForNow.from }
        let frame = FramePlacement.unfolded(panel.frame, height: enlargedForNow.from.height)
        guard panel.frame.maxY == enlargedForNow.to.maxY else { return frame }
        // At the bottom of the screen it grew upwards. If it was not moved up or down since, it goes back there, unless
        // that is out of sight on another display.
        var lower = frame
        lower.origin.y = enlargedForNow.from.minY
        return FramePlacement.visible(lower, screens: controller.places.screens()) == lower ? lower : frame
    }

    /// The buttons of the alarm take room that a small note does not have.
    func enlargeForFirstLine() {
        let old = panel.frame, height = content.heightForFirstLine
        guard !content.isFolded, height > old.height else { return }
        let frame = FramePlacement.resized(old, height: height.rounded(.up), on: screen)
        setSize(frame)
        enlargedForNow = (old, frame)
    }

    func endEnlarging() {
        guard enlargedForNow != nil else { return }
        let own = ownFrame
        enlargedForNow = nil
        setSize(own)
    }

    /// Not a size that the user chose.
    private func setSize(_ frame: CGRect) {
        isChangingSize = true
        panel.setFrame(frame, display: true)
        isChangingSize = false
    }

    /// The one that most of the note is on.
    var screen: CGRect {
        let screens = controller.places.screens()
        func area(_ screen: CGRect) -> CGFloat {
            let part = screen.intersection(panel.frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return screens.max { area($0) < area($1) } ?? panel.frame
    }

    @objc func toggleFold() { controller.change(id) { $0.isFolded.toggle() } }

    func setFolded(_ isFolded: Bool) {
        content.strip.title = isFolded ? note.title + (note.progress.map { " (\($0.done)/\($0.total))" } ?? "") : nil
        if !note.isFolded, let place = unfoldedForNow, place.to == ownFrame {
            // It rang, and was then opened: it stays unfolded here.
            unfoldedForNow = nil
            controller.windowMoved(to: place.to, for: id, byUser: true)
        }
        guard isFolded != content.isFolded else { return }
        var whole = wholeFrame
        if isFolded, let unfoldedForNow, unfoldedForNow.to == ownFrame { whole = unfoldedForNow.from }
        unfoldedForNow = nil
        // Typing must not go on in text that is out of sight.
        if isFolded { panel.makeFirstResponder(nil) }
        isChangingSize = true
        content.isFolded = isFolded
        panel.minSize.height = isFolded ? FramePlacement.stripHeight : FramePlacement.minimumSize.height
        panel.maxSize.height = isFolded ? FramePlacement.stripHeight : .greatestFiniteMagnitude
        // At the bottom of the screen there may be no room to unfold downwards.
        let frame = isFolded ? FramePlacement.folded(whole) : FramePlacement.resized(whole, height: whole.height, on: screen)
        panel.setFrame(frame, display: true)
        isChangingSize = false
        guard !isFolded else { return }
        if panel.isKeyWindow { panel.makeFirstResponder(content.scrollView.documentView) }
        if note.isFolded {
            unfoldedForNow = (whole, frame)
        } else if frame != whole {
            wholeHeight = frame.height
            controller.windowMoved(to: frame, for: id, byUser: true)
        }
    }

    @objc func fitToText() {
        guard !content.isFolded else { return }
        let frame = FramePlacement.resized(wholeFrame, height: content.fittingHeightWithoutAlarm, on: screen)
        // The buttons of an alarm have room only while it rings.
        let withButtons = FramePlacement.resized(frame, height: content.fittingHeight, on: screen)
        setSize(withButtons)
        enlargedForNow = withButtons == frame ? nil : (frame, withButtons)
        wholeHeight = frame.height
        controller.windowMoved(to: frame, for: id, byUser: true)
    }

    /// By Tidy Up: what is visible goes there. Returns the place of the whole note.
    func tidy(to frame: CGRect) -> CGRect {
        setSize(frame)
        return wholeFrame
    }
}

// MARK: Choices in the menu

extension NoteWindowController {
    @objc func setApp(_ sender: NSMenuItem) {
        let app = sender.representedObject as? FollowedApp
        // Still visible until the next change of app, to see what was chosen.
        controller.visibility.open(id)
        let goesToDesktop = app == nil && note.isOnTopForApp
        controller.change(id) { $0.follow(app) }
        if goesToDesktop { giveKeyboardBack() }
    }

    @objc func setGroup(_ sender: NSMenuItem) {
        controller.visibility.open(id)
        controller.change(id) { $0.group = sender.representedObject as? String }
    }

    @objc func setLabel(_ sender: NSMenuItem) {
        // Still visible if the label puts it in a group that is not shown, to see what was chosen.
        controller.visibility.open(id)
        let old = note.position
        let label = sender.representedObject as? NoteLabel, preferences = controller.preferences
        controller.change(id) {
            $0.setLabel(label, replacing: preferences.label($0.label), defaults: preferences.noteDefaults, now: .now)
        }
        if note.position == .desktop, old != .desktop { giveKeyboardBack() }
    }

    @objc func editLabels() { controller.showLabelSettings() }

    func showLabelMenu() {
        let menu = NoteMenu.labels(for: note, target: self, now: .now, labels: controller.preferences.labelsToGive, offer: offer)
        menu.popUp(positioning: nil, at: NSPoint(x: 24, y: 36), in: content.ribbonView)
    }

    @objc func setRepeat(_ sender: NSMenuItem) {
        controller.change(id) { $0.setRepeat(sender.representedObject as? AlarmRepeat, now: .now) }
    }

    @objc func togglePin() { controller.change(id) { $0.isPinned.toggle() } }

    @objc func dismissAlarm() {
        controller.store.dismissAlarm(id)
        controller.changed()
    }

    @objc func snoozeAlarm() {
        controller.store.snoozeAlarm(id)
        controller.changed()
    }

    func saveImage(_ data: Data) -> String? {
        do {
            return try controller.store.addImage(data)
        } catch {
            Self.imageAlert(error).beginSheetModal(for: panel)
            return nil
        }
    }

    static func imageAlert(_ error: any Error) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "The image could not be added"
        alert.informativeText = switch error as? NoteImages.Problem {
        case .notAnImage: "MacNotes cannot read this kind of image."
        case .tooLarge: "Images can be up to \(NoteImages.maximumSize / 1_000_000) MB and 100 megapixels."
        case nil: error.localizedDescription
        }
        return alert
    }
}
