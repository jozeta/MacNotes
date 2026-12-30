import AppKit
import MacNotesCore

// MARK: Copying and pasting

extension NoteTextView {
    override func copy(_ sender: Any?) { copySelection(to: .general) }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copySelection(to: .general)
        replaceSelection(with: "")
    }

    func copySelection(to pasteboard: NSPasteboard) {
        guard selectedRange().length > 0 else { return }
        NotePasteboard.write((string as NSString).substring(with: selectedRange()), to: pasteboard)
    }

    override func paste(_ sender: Any?) { insert(from: .general) }

    override func pasteAsPlainText(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string) { replaceSelection(with: text) }
    }

    /// Whether there was anything to insert.
    @discardableResult
    func insert(from pasteboard: NSPasteboard) -> Bool {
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

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        NotePasteboard.hasImages(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        NotePasteboard.hasImages(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        NotePasteboard.hasImages(sender.draggingPasteboard) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard NotePasteboard.hasImages(sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil)), length: 0))
        return insert(from: sender.draggingPasteboard)
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        if let sender, NotePasteboard.hasImages(sender.draggingPasteboard) { return }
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
        return textStorage?.attribute(.noteImage, at: index, longestEffectiveRange: &range, in: all) == nil ? nil : range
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
    /// Everything that is written, with its margins.
    var textHeight: CGFloat {
        guard let textContainer else { return 0 }
        layout.ensureLayout(for: textContainer)
        return (layout.usedRect(for: textContainer).height + 2 * textContainerInset.height).rounded(.up)
    }
}
