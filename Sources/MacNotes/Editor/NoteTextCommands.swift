import AppKit
import MacNotesCore

// MARK: Commands

extension NoteTextView {
    func apply(_ edit: TextEdit) { apply([edit]) }

    /// All in one step for undo. Each edit is as if it were the only one, in order and without overlaps.
    func apply(_ edits: [TextEdit]) {
        guard !isCut, isEditable, !edits.isEmpty,
              shouldChangeText(inRanges: edits.map { NSValue(range: $0.range) }, replacementStrings: edits.map(\.replacement))
        else { return }
        breakUndoCoalescing()
        // From the end, so that the other ranges stay right, and styled and laid out only once.
        textStorage?.beginEditing()
        for edit in edits.reversed() {
            textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.replacement, attributes: baseAttributes))
        }
        textStorage?.endEditing()
        didChangeText()
        breakUndoCoalescing()
        var moved = 0
        let selections = edits.map { edit in
            defer { moved += (edit.replacement as NSString).length - edit.range.length }
            return NSRange(location: edit.selection.location + moved, length: edit.selection.length)
        }
        // There can be several selected parts, but only one cursor.
        let parts = selections.filter { $0.length > 0 }
        selectedRanges = (parts.isEmpty ? [selections[0]] : parts).map { NSValue(range: $0) }
    }

    /// Ticking a box is possible in a locked note too, as the only change. The system refuses it there and cannot undo it,
    /// so this does both.
    private func tick(_ edit: TextEdit) {
        guard !isCut else { return }
        guard !isEditable else { return apply(edit) }
        let old = TextEdit(range: edit.range, replacement: (string as NSString).substring(with: edit.range), selection: selectedRange())
        textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.replacement, attributes: baseAttributes))
        didChangeText()
        setSelectedRange(edit.selection)
        undoManager?.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated { view.tick(old) }
        }
    }

    @objc func toggleBold(_ sender: Any?) { toggleWrap("**") }
    @objc func toggleItalic(_ sender: Any?) { toggleWrap("*") }
    @objc func toggleStrikethrough(_ sender: Any?) { toggleWrap("~~") }
    @objc func toggleHighlight(_ sender: Any?) { toggleWrap("==") }
    @objc func toggleCode(_ sender: Any?) { toggleWrap("`") }
    @objc func makeLink(_ sender: Any?) { apply(MarkdownEditing.link(in: string, selection: selectedRange())) }

    @objc func makeNoteLink(_ sender: Any?) { apply(MarkdownEditing.noteLink(in: string, selection: selectedRange())) }

    /// The menu item says which style.
    @objc func toggleLineStyle(_ sender: NSMenuItem) {
        guard let style = sender.representedObject as? LineStyle else { return }
        toggleLines(style)
    }

    @objc func toggleCheckbox(_ sender: Any?) { toggleCheckbox(at: selectedRange().location) }

    func toggleCheckbox(at index: Int) {
        if let edit = MarkdownEditing.toggleCheckbox(in: string, at: index, selection: selectedRange()) {
            tick(edit)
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

    /// Puts half-composed characters in the note.
    func finishComposing() {
        guard hasMarkedText() else { return }
        unmarkText()
        didChangeText()
    }

    func setLocked(_ isLocked: Bool) {
        guard isEditable == isLocked else { return }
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
