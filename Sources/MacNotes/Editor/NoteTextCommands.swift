import AppKit
import MacNotesCore

// MARK: Commands

extension NoteTextView {
    /// Only ticking a box is possible in a locked note.
    func apply(_ edit: TextEdit, alsoIfLocked: Bool = false) {
        let isLocked = !isEditable
        guard !isLocked || alsoIfLocked else { return }
        // The system refuses every change otherwise.
        if isLocked { isEditable = true }
        defer { if isLocked { isEditable = false } }
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        breakUndoCoalescing()
        textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.replacement, attributes: baseAttributes))
        didChangeText()
        breakUndoCoalescing()
        setSelectedRange(edit.selection)
    }

    @objc func toggleBold(_ sender: Any?) { apply(MarkdownEditing.toggleWrap(in: string, selection: selectedRange(), with: "**")) }
    @objc func toggleItalic(_ sender: Any?) { apply(MarkdownEditing.toggleWrap(in: string, selection: selectedRange(), with: "*")) }
    @objc func toggleStrikethrough(_ sender: Any?) {
        apply(MarkdownEditing.toggleWrap(in: string, selection: selectedRange(), with: "~~"))
    }

    @objc func toggleHighlight(_ sender: Any?) { apply(MarkdownEditing.toggleWrap(in: string, selection: selectedRange(), with: "==")) }
    @objc func toggleCode(_ sender: Any?) { apply(MarkdownEditing.toggleWrap(in: string, selection: selectedRange(), with: "`")) }
    @objc func makeLink(_ sender: Any?) { apply(MarkdownEditing.link(in: string, selection: selectedRange())) }

    @objc func makeNoteLink(_ sender: Any?) {
        let range = selectedRange(), title = (string as NSString).substring(with: range)
        let cursor = NSRange(location: range.location + 2, length: range.length)
        apply(TextEdit(range: range, replacement: "[[\(title)]]", selection: cursor))
    }

    /// The menu item says which style.
    @objc func toggleLineStyle(_ sender: NSMenuItem) {
        guard let style = sender.representedObject as? LineStyle else { return }
        apply(MarkdownEditing.toggleLines(in: string, selection: selectedRange(), style: style))
    }

    @objc func toggleCheckbox(_ sender: Any?) { toggleCheckbox(at: selectedRange().location) }

    func toggleCheckbox(at index: Int) {
        if let edit = MarkdownEditing.toggleCheckbox(in: string, at: index, selection: selectedRange()) {
            apply(edit, alsoIfLocked: true)
        }
    }

    /// At the cursor, also when that is just behind the link.
    @objc func openLinkAtCursor(_ sender: Any?) {
        let index = selectedRange().location
        if !openLink(at: index) { openLink(at: index - 1) }
    }

    @discardableResult
    func openLink(at index: Int) -> Bool {
        guard let storage = textStorage, index >= 0, index < storage.length else { return false }
        if let title = storage.attribute(.linkedTitle, at: index, effectiveRange: nil) as? String {
            openNote(title)
            return true
        }
        guard let address = storage.attribute(.noteLink, at: index, effectiveRange: nil) as? String,
              let url = LinkPolicy.openableURL(address) else { return false }
        openURL(url)
        return true
    }
}

// MARK: Menu

extension NoteTextView {
    /// What cannot be chosen while the note is locked.
    static let changingActions: Set<Selector> = [
        #selector(toggleBold(_:)), #selector(toggleItalic(_:)), #selector(toggleStrikethrough(_:)), #selector(toggleHighlight(_:)),
        #selector(toggleCode(_:)), #selector(makeLink(_:)), #selector(makeNoteLink(_:)), #selector(toggleLineStyle(_:)),
    ]

    /// The line with the cursor.
    var currentLine: String {
        let text = string as NSString
        return text.substring(with: text.lineRange(for: NSRange(location: min(selectedRange().location, text.length), length: 0)))
    }

    func setLocked(_ isLocked: Bool) {
        guard isEditable == isLocked else { return }
        // Finished first: half-composed characters are not in the note yet.
        if hasMarkedText() { unmarkText() }
        isEditable = !isLocked
        // Undo would change the text too.
        if isLocked { undoManager?.removeAllActions() }
    }

    static func isForRichText(_ item: NSMenuItem) -> Bool {
        let actions = item.submenu?.items.compactMap(\.action) ?? []
        return actions.contains(#selector(NSFontManager.orderFrontFontPanel(_:)))
            || actions.contains(#selector(NSTextView.changeLayoutOrientation(_:)))
    }
}

// MARK: Lists

extension NoteTextView {
    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(), let edit = MarkdownEditing.newline(in: string, selection: selectedRange()) {
            apply(edit)
            scrollRangeToVisible(selectedRange())
        } else {
            super.insertNewline(sender)
        }
    }
}
