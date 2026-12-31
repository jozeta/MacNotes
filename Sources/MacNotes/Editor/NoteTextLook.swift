import AppKit
import MacNotesCore

/// What a theme draws behind the text, and how it shows the first line.
extension NoteTextView {
    /// Space before the letters of each line, for what the theme draws there.
    var textIndent: CGFloat {
        switch style.theme {
        case .notebook: 28 // right of the margin line
        case .list: 10
        default: 0
        }
    }

    /// What the lines lose in width: a list has cards with the same space on both sides.
    var rowMargins: CGFloat { style.theme == .list ? 2 * textIndent : textIndent }
    static let titleIndent: CGFloat = 2

    var paragraphStyle: NSParagraphStyle? {
        guard textIndent > 0 else { return nil }
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = textIndent
        paragraph.headIndent = textIndent
        if style.theme == .notebook {
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
        } else {
            paragraph.tailIndent = -textIndent
            paragraph.paragraphSpacingBefore = 5
            paragraph.paragraphSpacing = 5
        }
        return paragraph
    }

    func headingScale(_ level: Int) -> CGFloat {
        let scales: [CGFloat] = switch style.theme {
        case .notebook: [1.25, 1.15, 1.05, 1, 1, 1]
        case .slate: [1.8, 1.4, 1.2, 1.05, 1, 1]
        default: [1.5, 1.3, 1.15, 1.05, 1, 1]
        }
        return scales[level - 1]
    }

    // MARK: Title

    /// The first line, if it is a title of its own and not a part of a list or a long text.
    var titleRange: NSRange? {
        guard style.theme.hasTitleLine, length > 0 else { return nil }
        let line = (string as NSString).lineRange(for: NSRange(location: 0, length: 0))
        guard line.length <= 80, !(string as NSString).substring(with: line).allSatisfy(\.isWhitespace) else { return nil }
        let isInList = MarkdownStyler.spans(in: string, range: line).contains { span in
            switch span.kind {
            case .bullet, .number, .checkbox, .image: true
            default: false
            }
        }
        return isInList ? nil : line
    }

    func styleTitle(in storage: NSTextStorage) {
        guard let title = titleRange else { return }
        let isHeading = MarkdownStyler.spans(in: string, range: title).contains { if case .heading = $0.kind { true } else { false } }
        storage.enumerateAttribute(.font, in: title) { value, part, _ in
            guard !isHeading, let font = value as? NSFont else { return }
            storage.addAttribute(.font, value: NSFont.bold(font.withSize(font.pointSize * headingScale(2))), range: part)
        }
        storage.enumerateAttribute(.hiddenSymbol, in: title) { value, part, _ in
            if value == nil { storage.addAttribute(.foregroundColor, value: paper.accentColor, range: part) }
        }
        guard style.theme == .list else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = Self.titleIndent
        paragraph.headIndent = Self.titleIndent
        paragraph.paragraphSpacing = 6
        storage.addAttribute(.paragraphStyle, value: paragraph, range: title)
    }

    /// The accent has enough contrast on the paper, but not on a highlight.
    func keepMarkedTextReadable(in storage: NSTextStorage, _ range: NSRange) {
        guard style.theme.hasAccents else { return }
        storage.enumerateAttributes(in: range) { attributes, part, _ in
            guard attributes[.backgroundColor] != nil, attributes[.foregroundColor] as? NSColor == paper.accentColor else { return }
            storage.addAttribute(.foregroundColor, value: paper.textColor, range: part)
        }
    }

    // MARK: Background

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        switch style.theme {
        case .notebook: drawRuledLines(in: rect)
        case .list: drawCards(in: rect)
        default: break
        }
    }

    private func drawRuledLines(in rect: NSRect) {
        NSColor(srgbRed: 0.24, green: 0.39, blue: 0.63, alpha: 0.28).setFill()
        for line in ruledLines(in: rect) { NSRect(x: rect.minX, y: line, width: rect.width, height: 1).intersection(rect).fill() }
    }

    /// Only those in the part to draw: a long note has very many.
    func ruledLines(in rect: NSRect) -> [CGFloat] {
        let first = textContainerOrigin.y + lineHeight - 1
        let above = max(0, ((rect.minY - 1 - first) / lineHeight).rounded(.up))
        return stride(from: first + above * lineHeight, to: min(rect.maxY, bounds.maxY), by: lineHeight).filter { $0 + 1 > rect.minY }
    }

    /// Paragraphs that follow each other share a card, with a thin line between them. An empty line starts a new card.
    private func drawCards(in rect: NSRect) {
        guard length > 0, let container = textContainer else { return }
        let text = string as NSString, title = titleRange, origin = textContainerOrigin
        func isRow(_ paragraph: NSRange) -> Bool {
            // Without a copy of the text, which can be very long.
            paragraph.length > 0 && paragraph != title
                && text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, range: paragraph).location != NSNotFound
        }
        let glyphs = layout.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let shown = text.paragraphRange(for: layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
        var position = shown.location
        while position < NSMaxRange(shown) {
            let paragraph = text.paragraphRange(for: NSRange(location: position, length: 0))
            position = max(NSMaxRange(paragraph), position + 1)
            guard isRow(paragraph) else { continue }
            let isFirst = paragraph.location == 0 || !isRow(text.paragraphRange(for: NSRange(location: paragraph.location - 1, length: 0)))
            let end = NSMaxRange(paragraph)
            let isLast = end >= length || !isRow(text.paragraphRange(for: NSRange(location: end, length: 0)))
            let row = rowRect(paragraph).offsetBy(dx: 0, dy: origin.y)
            let card = NSRect(x: origin.x, y: row.minY, width: bounds.width - 2 * origin.x, height: row.height)
            drawRow(card, isFirst: isFirst, isLast: isLast)
        }
    }

    private func rowRect(_ paragraph: NSRange) -> NSRect {
        let glyphs = layout.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return .zero }
        return layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            .union(layout.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil))
    }

    private func drawRow(_ rect: NSRect, isFirst: Bool, isLast: Bool) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: rect).addClip()
        // The rounded corners of the sides that go on are outside the row.
        let top: CGFloat = isFirst ? 0 : 12, bottom: CGFloat = isLast ? 0 : 12
        let card = NSRect(x: rect.minX, y: rect.minY - top, width: rect.width, height: rect.height + top + bottom)
        NSColor(Theme.card(isDark: paper.isDark)).setFill()
        NSBezierPath(roundedRect: card, xRadius: min(9, card.height / 2), yRadius: min(9, card.height / 2)).fill()
        guard !isLast else { return }
        paper.textColor.withAlphaComponent(0.14).setFill()
        NSRect(x: rect.minX + textIndent + 5, y: rect.maxY - 1, width: rect.width - textIndent - 5, height: 1).fill(using: .sourceOver)
    }
}
