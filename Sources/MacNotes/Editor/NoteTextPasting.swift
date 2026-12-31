import AppKit
import MacNotesCore

// MARK: Copying and pasting

extension NoteTextView {
    override func copy(_ sender: Any?) { copySelection(to: clipboard) }

    override func cut(_ sender: Any?) {
        guard isEditable, selectedRange().length > 0 else { return }
        copySelection(to: clipboard)
        if selectedRanges.count > 1 { delete(sender) } else { replaceSelection(with: "") }
    }

    /// Also of several parts, such as a column selected with ⌥.
    func copySelection(to pasteboard: NSPasteboard) {
        let parts = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !parts.isEmpty else { return }
        NotePasteboard.write(parts.map((string as NSString).substring(with:)).joined(separator: "\n"), to: pasteboard)
    }

    override func paste(_ sender: Any?) {
        // The system knows how to replace several parts, but only with plain text.
        if selectedRanges.count > 1, NotePasteboard.images(from: clipboard).isEmpty {
            super.pasteAsPlainText(sender)
        } else {
            insert(from: clipboard)
        }
    }

    /// The system does not know that images can be pasted into plain text.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(paste(_:)) ? canPaste : super.validateUserInterfaceItem(item)
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if !isEditable, let action = menuItem.action, Self.changingActions.contains(action) { return false }
        return menuItem.action == #selector(paste(_:)) ? canPaste : super.validateMenuItem(menuItem)
    }

    private var canPaste: Bool {
        isEditable && (clipboard.availableType(from: [.string, .html, .rtf]) != nil || NotePasteboard.hasImages(clipboard))
    }

    override func pasteAsPlainText(_ sender: Any?) {
        if let text = clipboard.string(forType: .string) { replaceSelection(with: text) }
    }

    /// Whether there was anything to insert.
    @discardableResult
    func insert(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable else { return false }
        let images = NotePasteboard.images(from: pasteboard)
        if !images.isEmpty {
            let text = images.compactMap(saveImage).map(NoteImages.markdown).joined(separator: "\n")
            if !text.isEmpty { replaceSelection(with: text) }
            return true
        }
        guard let text = NotePasteboard.text(from: pasteboard) else { return false }
        replaceSelection(with: text)
        return true
    }

    private func replaceSelection(with text: String) {
        // Half-composed characters are finished first.
        if hasMarkedText() { unmarkText() }
        let range = selectedRange()
        // Files on the clipboard can have other line breaks, which would look the same and work differently.
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let end = NSRange(location: range.location + (text as NSString).length, length: 0)
        apply(TextEdit(range: range, replacement: text, selection: end))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Dropping images

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL, .png, .tiff] }

    private func takesImages(_ sender: any NSDraggingInfo) -> Bool {
        isEditable && NotePasteboard.hasImages(sender.draggingPasteboard)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        takesImages(sender) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        takesImages(sender) ? .copy : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        takesImages(sender) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard takesImages(sender) else { return super.performDragOperation(sender) }
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil)), length: 0))
        return insert(from: sender.draggingPasteboard)
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        if let sender, takesImages(sender) { return }
        super.concludeDragOperation(sender)
    }

    // MARK: Images as one character

    override func deleteBackward(_ sender: Any?) {
        if !deleteImage(at: selectedRange().location - 1) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        if !deleteImage(at: selectedRange().location) { super.deleteForward(sender) }
    }

    /// Otherwise only a hidden bracket would go, and the image would turn into its Markdown.
    private func deleteImage(at index: Int) -> Bool {
        guard selectedRange().length == 0, !hasMarkedText(), index >= 0, index < length else { return false }
        guard let range = imageRange(at: index) else { return false }
        apply(TextEdit(range: range, replacement: "", selection: NSRange(location: range.location, length: 0)))
        return true
    }

    private func imageRange(at index: Int) -> NSRange? {
        var range = NSRange()
        let all = NSRange(location: 0, length: length)
        for key in [NSAttributedString.Key.noteImage, .waitingImage]
        where textStorage?.attribute(key, at: index, longestEffectiveRange: &range, in: all) != nil { return range }
        return nil
    }

    func imageElements() -> [NSAccessibilityElement] {
        guard let storage = textStorage else { return [] }
        var elements: [NSAccessibilityElement] = []
        storage.enumerateAttribute(.noteImage, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let image = value as? InlineImage else { return }
            let element = NSAccessibilityElement()
            element.setAccessibilityRole(.image)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(image.label)
            element.setAccessibilityFrameInParentSpace(
                layout.imageRect(at: range.location).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y))
            elements.append(element)
        }
        return elements
    }
}

// MARK: Size

extension NoteTextView {
    /// Lets the lines at the top go around a slope that cuts off the top left corner of this view, this far along its
    /// sides. The other lines stay where they are.
    func leaveCorner(_ reach: CGFloat) {
        guard let container = textContainer as? NoteTextContainer else { return }
        container.coveredHeight = max(0, reach)
        // Every line has some space before its letters already.
        // The title of a list starts further out than its rows.
        let indent = style.theme == .list ? Self.titleIndent : textIndent
        let space = container.lineFragmentPadding + indent
        let reach = max(0, (reach - textContainerInset.width - textContainerInset.height - space).rounded(.up))
        guard reach != layout.cornerReach else { return }
        layout.cornerReach = reach
        container.leaveCorner(reach, indent: rowMargins)
        needsDisplay = true
        if minSize.width > 0 { fill(minSize) }
    }

    /// Goes a little further up, so that a line at the top of a scrolled note is not under the ribbon.
    override func scrollRangeToVisible(_ range: NSRange) {
        super.scrollRangeToVisible(range)
        guard let container = textContainer as? NoteTextContainer, container.coveredHeight > 0,
              let clip = enclosingScrollView?.contentView, clip.bounds.minY > 0 else { return }
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let line = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: 0, dy: textContainerOrigin.y)
        let top = max(0, line.minY - container.coveredHeight + textContainerInset.width + container.lineFragmentPadding)
        guard top < clip.bounds.minY, line.maxY - top <= clip.bounds.height else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    /// How far down the first line goes.
    var firstLineEnd: CGFloat {
        guard let textContainer, layout.numberOfGlyphs > 0 else { return 0 }
        layout.ensureLayout(for: textContainer)
        return textContainerOrigin.y + layout.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil).maxY
    }

    /// Everything that is written, with its margins.
    var textHeight: CGFloat {
        guard let textContainer else { return 0 }
        layout.ensureLayout(for: textContainer)
        return (layout.usedRect(for: textContainer).height + 2 * textContainerInset.height).rounded(.up)
    }
}
