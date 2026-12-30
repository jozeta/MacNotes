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

    init(note: Note, frame: CGRect, controller: AppController) {
        id = note.id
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

    func update(_ note: Note, problem: String?) {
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

    @objc private func hide() { controller.hide(id) }

    @objc func showNoteMenu(_ sender: Any?) {
        let menu = NSMenu()
        menu.addItem(item("Duplicate", #selector(duplicate)))
        menu.addItem(item("Copy as Markdown", #selector(copyMarkdown)))
        menu.addItem(.separator())
        menu.addItem(item("Move to Trash", #selector(trash)))
        let button = content.strip.menuButton
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func duplicate() { controller.duplicate(id) }
    @objc private func trash() { controller.trash(id) }

    @objc private func copyMarkdown() {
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
    func windowDidBecomeKey(_ notification: Notification) { content.isFocused = true }

    func windowDidResignKey(_ notification: Notification) {
        content.isFocused = false
        controller.saveNow()
    }
}
