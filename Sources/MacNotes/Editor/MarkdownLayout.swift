import AppKit

extension NSAttributedString.Key {
    /// A Markdown symbol that is not shown at the moment.
    static let hiddenSymbol = NSAttributedString.Key("MacNotes.hiddenSymbol")
    /// On the whole "- [ ]", whether it is ticked.
    static let checkbox = NSAttributedString.Key("MacNotes.checkbox")
    /// On the "-" of a list item.
    static let bullet = NSAttributedString.Key("MacNotes.bullet")
    /// The address of a link, as written.
    static let noteLink = NSAttributedString.Key("MacNotes.noteLink")
    /// The title of the note that a link leads to.
    static let linkedTitle = NSAttributedString.Key("MacNotes.linkedTitle")
    /// On the whole "![](Images/…)", an `InlineImage`.
    static let noteImage = NSAttributedString.Key("MacNotes.noteImage")
    /// The same for an image that is loaded a little later, a `WaitingImage`.
    static let waitingImage = NSAttributedString.Key("MacNotes.waitingImage")
}

/// One for each place, so that two equal images side by side stay two.
final class InlineImage: NSObject {
    let image: NSImage
    let label: String

    init(image: NSImage, label: String) {
        self.image = image
        self.label = label
    }
}

/// Leaves out hidden symbols and draws checkboxes and bullets, without changing the text itself.
final class MarkdownLayout: NSLayoutManager, NSLayoutManagerDelegate {
    var roundCheckboxes = true
    /// Ticked boxes are filled, in the colour of the note. nil for the colour of the text.
    var accent: (box: NSColor, tick: NSColor)?
    /// Every line gets exactly this height, whatever its fonts, to stay on the ruled lines of a notebook.
    var fixedLineHeight: CGFloat?
    /// How far lines go around a slope across the top left corner. An image beside it gets less room.
    var cornerReach: CGFloat = 0
    /// Images are made smaller to fit. Also when lines do not wrap, and the container is endless.
    var imageWidth: CGFloat = 200 {
        didSet {
            guard imageWidth != oldValue, let storage = textStorage else { return }
            storage.enumerateAttribute(.noteImage, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if value != nil { invalidateLayout(forCharacterRange: range, actualCharacterRange: nil) }
            }
        }
    }

    override init() {
        super.init()
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard let storage = textStorage else { return 0 }
        var newGlyphs = Array(UnsafeBufferPointer(start: glyphs, count: glyphRange.length))
        var newProperties = Array(UnsafeBufferPointer(start: properties, count: glyphRange.length))
        var isChanged = false
        for index in 0..<glyphRange.length {
            let character = characterIndexes[index]
            if storage.attribute(.hiddenSymbol, at: character, effectiveRange: nil) != nil {
                newProperties[index] = .null
            } else if storage.attribute(.checkbox, at: character, effectiveRange: nil) != nil {
                // The first character makes room for the box, the rest is left out.
                newProperties[index] = isCheckboxStart(character) ? .controlCharacter : .null
            } else if storage.attribute(.noteImage, at: character, effectiveRange: nil) != nil {
                newProperties[index] = isImageStart(character) ? .controlCharacter : .null
            } else if storage.attribute(.bullet, at: character, effectiveRange: nil) != nil, let bullet = Self.bulletGlyph(in: font) {
                newGlyphs[index] = bullet
            } else {
                continue
            }
            isChanged = true
        }
        guard isChanged else { return 0 }
        layoutManager.setGlyphs(
            newGlyphs, properties: newProperties, characterIndexes: characterIndexes, font: font, forGlyphRange: glyphRange)
        return glyphRange.length
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt index: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        let isDrawn = [.checkbox, .noteImage].contains { textStorage?.attribute($0, at: index, effectiveRange: nil) != nil }
        return isDrawn ? .whitespace : action
    }

    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyphIndex: Int, for textContainer: NSTextContainer,
        proposedLineFragment: NSRect, glyphPosition: NSPoint, characterIndex: Int
    ) -> NSRect {
        if let image = image(at: characterIndex) {
            return NSRect(origin: CGPoint(x: glyphPosition.x, y: 0), size: size(of: image, at: proposedLineFragment.minY))
        }
        return NSRect(x: glyphPosition.x, y: 0, width: boxSize(at: characterIndex) + 2, height: proposedLineFragment.height)
    }

    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange
    ) -> Bool {
        var tallest: CGFloat = 0
        let characters = characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let top = lineFragmentRect.pointee.minY
        textStorage?.enumerateAttribute(.noteImage, in: characters) { value, _, _ in
            if let image = value as? InlineImage { tallest = max(tallest, size(of: image, at: top).height + 2 * Self.imageMargin) }
        }
        if tallest > lineFragmentRect.pointee.height {
            // Whole lines, to stay on the ruled lines of a notebook.
            let height = fixedLineHeight.map { (tallest / $0).rounded(.up) * $0 } ?? tallest.rounded(.up)
            lineFragmentRect.pointee.size.height = height
            lineFragmentUsedRect.pointee.size.height = height
            baselineOffset.pointee = height - Self.imageMargin
            return true
        }
        guard let height = fixedLineHeight else { return false }
        lineFragmentRect.pointee.size.height = height
        lineFragmentUsedRect.pointee.size.height = height
        baselineOffset.pointee = (height * 0.8).rounded()
        return true
    }

    /// Where the box is drawn, in the text container's coordinates.
    func checkboxRect(at index: Int) -> CGRect {
        let glyph = glyphIndexForCharacter(at: index)
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let size = boxSize(at: index)
        return CGRect(x: line.minX + location(forGlyphAt: glyph).x, y: (line.midY - size / 2).rounded(), width: size, height: size)
    }

    private static let imageMargin: CGFloat = 4

    func image(at index: Int) -> InlineImage? {
        textStorage?.attribute(.noteImage, at: index, effectiveRange: nil) as? InlineImage
    }

    private func isImageStart(_ index: Int) -> Bool { index == 0 || image(at: index - 1) !== image(at: index) }

    private func size(of inline: InlineImage, at top: CGFloat) -> CGSize {
        let room = imageWidth - max(0, cornerReach - max(0, top))
        let size = inline.image.size, scale = min(1, max(room, 20) / max(size.width, 1))
        return CGSize(width: (size.width * scale).rounded(), height: max(1, (size.height * scale).rounded()))
    }

    /// Where an image is drawn, in the text container's coordinates.
    func imageRect(at index: Int) -> CGRect {
        guard let image = image(at: index) else { return .zero }
        let glyph = glyphIndexForCharacter(at: index)
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let origin = CGPoint(x: line.minX + location(forGlyphAt: glyph).x, y: line.minY + Self.imageMargin)
        return CGRect(origin: origin, size: size(of: image, at: line.minY))
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.checkbox, in: characters) { value, range, _ in
            guard let isTicked = value as? Bool, isCheckboxStart(range.location) else { return }
            let color = storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor ?? .black
            drawCheckbox(in: checkboxRect(at: range.location).offsetBy(dx: origin.x, dy: origin.y), isTicked: isTicked, color: color)
        }
        storage.enumerateAttribute(.noteImage, in: characters) { value, range, _ in
            guard let inline = value as? InlineImage, isImageStart(range.location) else { return }
            inline.image.draw(
                in: imageRect(at: range.location).offsetBy(dx: origin.x, dy: origin.y), from: .zero, operation: .sourceOver,
                fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private func drawCheckbox(in rect: CGRect, isTicked: Bool, color: NSColor) {
        let line = max(1.25, rect.width / 11)
        let box = rect.insetBy(dx: line, dy: line)
        let radius = roundCheckboxes ? box.width / 2 : box.width / 5
        let shape = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
        shape.lineWidth = line
        (accent?.box ?? color).setStroke()
        shape.stroke()
        guard isTicked else { return }
        if let accent {
            accent.box.setFill()
            shape.fill()
            accent.tick.setStroke()
        }
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: box.minX + box.width * 0.25, y: box.minY + box.height * 0.53))
        tick.line(to: NSPoint(x: box.minX + box.width * 0.43, y: box.minY + box.height * 0.72))
        tick.line(to: NSPoint(x: box.minX + box.width * 0.76, y: box.minY + box.height * 0.3))
        tick.lineWidth = line * 1.2
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        tick.stroke()
    }

    private func isCheckboxStart(_ index: Int) -> Bool {
        index == 0 || textStorage?.attribute(.checkbox, at: index - 1, effectiveRange: nil) == nil
    }

    private func boxSize(at index: Int) -> CGFloat {
        let font = textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
        return ((font?.pointSize ?? 14) * 1.05).rounded()
    }

    private static func bulletGlyph(in font: NSFont) -> CGGlyph? {
        var character: UniChar = 0x2022
        var glyph = CGGlyph()
        return CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) ? glyph : nil
    }
}
