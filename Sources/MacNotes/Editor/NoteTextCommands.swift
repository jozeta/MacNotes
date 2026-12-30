import AppKit
import MacNotesCore

// MARK: Commands

extension NoteTextView {
    func apply(_ edit: TextEdit) {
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

    /// The menu item says which style.
    @objc func toggleLineStyle(_ sender: NSMenuItem) {
        guard let style = sender.representedObject as? LineStyle else { return }
        apply(MarkdownEditing.toggleLines(in: string, selection: selectedRange(), style: style))
    }

    @objc func toggleCheckbox(_ sender: Any?) { toggleCheckbox(at: selectedRange().location) }

    func toggleCheckbox(at index: Int) {
        if let edit = MarkdownEditing.toggleCheckbox(in: string, at: index, selection: selectedRange()) { apply(edit) }
    }

    @discardableResult
    func openLink(at index: Int) -> Bool {
        guard let storage = textStorage, index < storage.length,
              let address = storage.attribute(.noteLink, at: index, effectiveRange: nil) as? String,
              let url = LinkPolicy.openableURL(address) else { return false }
        openURL(url)
        return true
    }
}

// MARK: Menu

extension NoteTextView {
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
