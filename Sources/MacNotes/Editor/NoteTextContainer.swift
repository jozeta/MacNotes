import AppKit

/// Leaves the top left corner free for a ribbon. A line that starts with a word too long for the room beside it goes
/// lower, where the word fits, instead of splitting it.
final class NoteTextContainer: NSTextContainer {
    /// Along the sides, how far the slope across the corner goes.
    private(set) var cornerReach: CGFloat = 0
    /// How far down the ribbon covers the left edge of the visible part.
    var coveredHeight: CGFloat = 0
    /// Space before the letters of each line, besides the padding.
    private var indent: CGFloat = 0

    override var isSimpleRectangularTextContainer: Bool { cornerReach == 0 && super.isSimpleRectangularTextContainer }

    func leaveCorner(_ reach: CGFloat, indent: CGFloat) {
        cornerReach = reach
        self.indent = indent
        let corner = NSBezierPath()
        corner.move(to: .zero)
        corner.line(to: NSPoint(x: reach, y: 0))
        corner.line(to: NSPoint(x: 0, y: reach))
        corner.close()
        exclusionPaths = reach > 0 ? [corner] : []
    }

    override func lineFragmentRect(
        forProposedRect proposed: NSRect, at index: Int, writingDirection: NSWritingDirection, remaining: UnsafeMutablePointer<NSRect>?
    ) -> NSRect {
        func fragment(_ rect: NSRect) -> NSRect {
            super.lineFragmentRect(forProposedRect: rect, at: index, writingDirection: writingDirection, remaining: remaining)
        }
        let first = fragment(proposed)
        guard proposed.minY < cornerReach, first.minX > 0, size.width < 10_000 else { return first }
        let needed = firstWordWidth(at: index) + 2 * lineFragmentPadding + indent
        guard needed > first.width, needed <= size.width else { return first }
        var lower = proposed
        // Whole lines in a notebook, to stay on its ruled lines.
        let step = (layoutManager as? MarkdownLayout)?.fixedLineHeight ?? 2
        while lower.minY < cornerReach {
            lower.origin.y += step
            let next = fragment(lower)
            if next.width >= needed { return next }
        }
        return first
    }

    /// Of the part that cannot be broken over two lines. 0 for an image, which is made to fit.
    private func firstWordWidth(at index: Int) -> CGFloat {
        guard let storage = layoutManager?.textStorage, index < storage.length,
              storage.attribute(.noteImage, at: index, effectiveRange: nil) == nil else { return 0 }
        let text = storage.string as NSString
        // More than fits on any line beside the ribbon, but not of the next paragraph.
        let paragraph = text.paragraphRange(for: NSRange(location: index, length: 0))
        let range = NSRange(location: index, length: min(200, NSMaxRange(paragraph) - index))
        let tokenizer = CFStringTokenizerCreate(nil, text, CFRange(range), kCFStringTokenizerUnitLineBreak, nil)
        var end = index, width: CGFloat = 0
        // Markdown symbols that are not shown have no width: go on to the word after them.
        while width == 0, !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            end = token.location + token.length
            width = shownWidth(NSRange(location: index, length: end - index), of: storage)
        }
        return width
    }

    private func shownWidth(_ range: NSRange, of storage: NSTextStorage) -> CGFloat {
        let shown = NSMutableAttributedString()
        storage.enumerateAttribute(.hiddenSymbol, in: range) { value, part, _ in
            if value == nil { shown.append(storage.attributedSubstring(from: part)) }
        }
        shown.removeAttribute(.paragraphStyle, range: NSRange(location: 0, length: shown.length))
        let letters = shown.string.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) as NSString
        return shown.attributedSubstring(from: NSRange(location: 0, length: letters.length)).size().width.rounded(.up)
    }
}

private extension CFRange {
    init(_ range: NSRange) { self.init(location: range.location, length: range.length) }
}
