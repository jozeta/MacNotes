import AppKit
import MacNotesCore

/// The text of a note: plain Markdown, styled while you type.
final class NoteTextView: NSTextView {
    /// Text always has 5 points at its sides. At the top, the strip with the buttons already gives some room, and at the
    /// bottom the note adds the rest.
    static func inset(for padding: NotePadding) -> NSSize {
        NSSize(width: padding.points - 5, height: max(0, padding.points - 14))
    }

    var onTextChange: ((String) -> Void)?
    /// Something was refused, because the note would become too long.
    var onTooLong: (() -> Void)?
    /// If only its beginning is shown.
    private(set) var wholeText: String?
    /// The cursor may be on another line, or the line has another text.
    var onLineChange: (() -> Void)?
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var openNote: (String) -> Void = { _ in }
    /// An image that belongs to the note, by its path.
    var loadImage: (_ path: String, _ canBeSharp: (CGFloat) -> Bool) -> NSImage? = { _, _ in nil }
    /// Whether images were loaded for so long that other things come first. Then `loadWaitingImages` is called later.
    var imagesMustWait: (_ path: String, _ canBeSharp: (CGFloat) -> Bool) -> Bool = { _, _ in false }
    /// Keeps an image with the notes, and returns its path. nil if that failed, which the user has been told.
    var saveImage: (Data) -> String? = { _ in nil }
    /// Off while the note is not in use, so that it looks clean.
    var showsSymbolsAtCursor = true { didSet { if showsSymbolsAtCursor != oldValue { restyleCursorLines() } } }

    let layout = MarkdownLayout()
    private(set) var style = NoteStyle.standard
    private(set) var paper = NotePaper(theme: .mac, color: .yellow)
    /// The lines whose symbols are shown.
    private var shownLines = NSRange(location: 0, length: 0)
    /// While text is styled. nil until there is an image.
    private var imageBudget: ImageBudget?
    /// Kept here, because the accessibility system does not hold on to them.
    private var drawnElements: [NSAccessibilityElement] = []
    var clipboard = NSPasteboard.general
    /// Changed text that has not been styled yet.
    private var changedText: NSRange?

    init(size: CGSize) {
        let storage = NSTextStorage()
        let container = NoteTextContainer(size: NSSize(width: size.width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        super.init(frame: NSRect(origin: .zero, size: size), textContainer: container)
        storage.delegate = self
        autoresizingMask = [.width]
        isVerticallyResizable = true
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textContainerInset = Self.inset(for: style.padding)
        isRichText = false
        importsGraphics = false
        usesFontPanel = false
        allowsUndo = true
        drawsBackground = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        setAccessibilityLabel("Note text")
        updateDragTypeRegistration()
        apply(style: style, color: .yellow)
    }

    @available(*, unavailable)
    override init(frame: NSRect, textContainer: NSTextContainer?) { fatalError("not used") }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Text and style from outside

    func apply(style: NoteStyle, color: RGB, isDark: Bool = false) {
        self.style = style
        paper = NotePaper(theme: style.theme, color: color, isDark: isDark, effects: style.effects)
        textContainerInset = Self.inset(for: style.padding)
        layout.roundCheckboxes = style.theme == .mac || style.theme.followsSystem || style.theme == .slate
        layout.accent = style.theme.hasAccents ? (paper.accentColor, paper.tickColor) : nil
        layout.fixedLineHeight = style.theme == .notebook ? lineHeight : nil
        insertionPointColor = textColorForStyle
        typingAttributes = baseAttributes
        restyle(NSRange(location: 0, length: length))
        if isHorizontallyResizable == style.wrapsText { updateWordWrap() }
        if minSize.width > 0 { fill(minSize) }
    }

    /// For how clear or shiny the paper is, which does not change the text.
    func apply(effects: PaperEffects) {
        style.effects = effects
        paper = NotePaper(theme: paper.theme, color: paper.color, isDark: paper.isDark, effects: effects)
    }

    func replaceTextFromDisk(_ text: String) {
        let cursor = selectedRange().location
        let beginning = LongText.shown(text)
        wholeText = beginning == nil ? nil : text
        textStorage?.setAttributedString(NSAttributedString(string: beginning ?? text, attributes: baseAttributes))
        undoManager?.removeAllActions()
        changedText = nil
        setSelectedRange(NSRange(location: min(cursor, length), length: 0))
        shownLines = cursorLines
        restyle(NSRange(location: 0, length: length))
        keepCursorOutOfImages()
        if minSize.width > 0 { fill(minSize) }
    }

    var length: Int { textStorage?.length ?? 0 }

    // MARK: Styling

    /// The chosen font, or the theme's. One that is not installed gives the system font.
    static func font(for style: NoteStyle) -> NSFont {
        var system = NSFont.systemFont(ofSize: style.fontSize)
        if style.theme == .widget, let rounded = system.fontDescriptor.withDesign(.rounded) {
            system = NSFont(descriptor: rounded, size: style.fontSize) ?? system
        }
        guard let name = style.fontName ?? Theme.defaultFontName(style.theme) else { return system }
        return NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: style.fontSize)
            ?? NSFont(name: name, size: style.fontSize) ?? system
    }

    /// The distance between the ruled lines of a notebook.
    var lineHeight: CGFloat { (style.fontSize * 1.7).rounded() }

    private var textColorForStyle: NSColor { paper.textColor }
    private var baseFont: NSFont { Self.font(for: style) }
    var baseAttributes: [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: textColorForStyle]
        attributes[.paragraphStyle] = paragraphStyle
        return attributes
    }

    private var cursorLines: NSRange { showsSymbolsAtCursor ? lines(selectedRange()) : NSRange(location: 0, length: 0) }

    private func lines(_ range: NSRange) -> NSRange {
        let start = min(range.location, length)
        return (string as NSString).lineRange(for: NSRange(location: start, length: min(range.length, length - start)))
    }

    /// Shows the symbols where the cursor is now, and hides them where it was.
    private func restyleCursorLines() {
        let old = lines(shownLines)
        let new = cursorLines
        guard shownLines != new else { return }
        shownLines = new
        restyle(old)
        restyle(new)
    }

    func restyle(_ range: NSRange) {
        guard let storage = textStorage else { return }
        let range = lines(range)
        guard range.length > 0 else { return }
        imageBudget = nil
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: range)
        for span in MarkdownStyler.spans(in: string, range: range) { add(span, to: storage) }
        if range.location == 0 { styleTitle(in: storage) }
        keepMarkedTextReadable(in: storage, range)
        storage.endEditing()
        needsDisplay = true
    }

    // One line per kind of span: long, but not complex.
    // swiftlint:disable:next cyclomatic_complexity
    private func add(_ span: MarkdownSpan, to storage: NSTextStorage) {
        let range = span.range
        let color = textColorForStyle
        switch span.kind {
        case .heading(let level):
            let scale = headingScale(level)
            changeFont(in: range, of: storage) { .bold($0.withSize(self.baseFont.pointSize * scale)) }
        case .bold:
            changeFont(in: range, of: storage) { font in
                let bold = NSFont.bold(font)
                // Some handwriting fonts have one weight: draw the letters thicker.
                if bold == font { storage.addAttribute(.strokeWidth, value: -4, range: range) }
                return bold
            }
        case .italic:
            changeFont(in: range, of: storage) { font in
                let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                // Handwriting fonts have no italic: slant them.
                if italic == font { storage.addAttribute(.obliqueness, value: 0.2, range: range) }
                return italic
            }
        case .strikethrough: storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        case .highlight: storage.addAttribute(.backgroundColor, value: paper.highlightColor, range: range)
        case .image(let path):
            var budget = imageBudget ?? ImageBudget(in: storage, from: range.location)
            addImage(path, range, to: storage, &budget)
            imageBudget = budget
        case .code:
            storage.addAttributes(
                [.font: NSFont.monospacedSystemFont(ofSize: baseFont.pointSize * 0.92, weight: .regular),
                 .backgroundColor: color.withAlphaComponent(0.08)], range: range)
        case .link(let address):
            storage.addAttributes([.noteLink: address, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
            if style.theme.hasAccents { storage.addAttribute(.foregroundColor, value: paper.accentColor, range: range) }
        case .noteLink(let title):
            storage.addAttributes([.linkedTitle: title, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
            if style.theme.hasAccents { storage.addAttribute(.foregroundColor, value: paper.accentColor, range: range) }
        case .symbol:
            let isShown = NSLocationInRange(range.location, shownLines)
            storage.addAttributes(isShown ? [.foregroundColor: paper.fadedTextColor(0.5)] : [.hiddenSymbol: true], range: range)
        case .bullet: storage.addAttribute(.bullet, value: true, range: range)
        case .number: break
        case .checkbox(let isTicked): storage.addAttribute(.checkbox, value: isTicked, range: range)
        case .doneItem:
            storage.addAttributes(
                [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: paper.fadedTextColor(0.65)], range: range)
        }
    }

    private func changeFont(in range: NSRange, of storage: NSTextStorage, _ change: (NSFont) -> NSFont) {
        storage.enumerateAttribute(.font, in: range) { value, part, _ in
            if let font = value as? NSFont { storage.addAttribute(.font, value: change(font), range: part) }
        }
    }

    // MARK: Following the user

    override func didChangeText() {
        super.didChangeText()
        // Half-composed characters are left alone: styling them would interrupt the input method.
        guard !hasMarkedText() else { return }
        let changed = changedText
        changedText = nil
        shownLines = NSUnionRange(lines(shownLines), cursorLines)
        if let changed {
            // One further, because a new line break also changes the line after it.
            restyle(NSRange(location: changed.location, length: min(changed.length + 1, length - min(changed.location, length))))
        }
        restyleCursorLines()
        keepCursorOutOfImages()
        typingAttributes = baseAttributes
        if !isCut { onTextChange?(string) }
        onLineChange?()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        // Changed text may still be marked as an image that is no longer there.
        let isStyled = changedText == nil && !hasMarkedText()
        let outside = isStyled ? outsideImages(ranges.map(\.rangeValue), from: selectedRange()).map { NSValue(range: $0) } : ranges
        super.setSelectedRanges(outside, affinity: affinity, stillSelecting: stillSelecting)
        guard !stillSelecting, changedText == nil, !hasMarkedText() else { return }
        restyleCursorLines()
        typingAttributes = baseAttributes
        onLineChange?()
    }

    // MARK: Checkboxes and links

    /// Ticking a box or opening a link works with the first click, also when another app is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let box = checkboxes.first(where: { $0.rect.insetBy(dx: -4, dy: -3).contains(point) }) {
            toggleCheckbox(at: box.index)
        } else if event.modifierFlags.contains(.command), openLink(at: characterIndexForInsertion(at: point)) {
            return
        } else {
            super.mouseDown(with: event)
        }
    }

    /// The usual menu, with formatting. Fonts and text direction cannot be kept in a plain text file.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event)?.copy() as? NSMenu else { return nil }
        for item in menu.items where Self.isForRichText(item) { menu.removeItem(item) }
        for (one, next) in zip(menu.items, menu.items.dropFirst()) where one.isSeparatorItem && next.isSeparatorItem {
            menu.removeItem(one)
        }
        let format = NSMenuItem(title: "Format", action: nil, keyEquivalent: "")
        format.submenu = FormatMenu.make()
        menu.insertItem(format, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    /// The boxes are drawn, so VoiceOver has to be told about them.
    override func accessibilityChildren() -> [Any]? {
        drawnElements = imageElements() + checkboxes.map { box in
            let line = lines(NSRange(location: box.index, length: 0))
            let start = min(box.index + 6, NSMaxRange(line))
            let element = CheckboxElement()
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(
                (string as NSString).substring(with: NSRange(location: start, length: NSMaxRange(line) - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            element.setAccessibilityValue(box.isTicked ? 1 : 0)
            element.setAccessibilityFrameInParentSpace(box.rect)
            element.onPress = { [weak self] in self?.toggleCheckbox(at: box.index) }
            return element
        }
        return drawnElements
    }
}

// MARK: Boxes

extension NoteTextView {
    struct Checkbox {
        let index: Int
        let isTicked: Bool
        /// In this view's coordinates.
        let rect: CGRect
    }

    var checkboxes: [Checkbox] {
        guard let storage = textStorage, let container = textContainer else { return [] }
        layout.ensureLayout(for: container)
        let origin = textContainerOrigin
        var boxes: [Checkbox] = []
        storage.enumerateAttribute(.checkbox, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let isTicked = value as? Bool else { return }
            let rect = layout.checkboxRect(at: range.location).offsetBy(dx: origin.x, dy: origin.y)
            boxes.append(Checkbox(index: range.location, isTicked: isTicked, rect: rect))
        }
        return boxes
    }
}

// MARK: Size

extension NoteTextView {
    private func updateWordWrap() {
        guard let textContainer else { return }
        let wraps = style.wrapsText
        isHorizontallyResizable = !wraps
        autoresizingMask = wraps ? [.width] : []
        textContainer.widthTracksTextView = wraps
        enclosingScrollView?.hasHorizontalScroller = !wraps
        if wraps {
            setFrameSize(NSSize(width: enclosingScrollView?.contentSize.width ?? minSize.width, height: frame.height))
            textContainer.size.width = frame.width - 2 * textContainerInset.width
            scroll(.zero)
        } else {
            textContainer.size.width = .greatestFiniteMagnitude
        }
        sizeToFit()
    }

    /// Makes the view at least this large, and exactly this wide if the text wraps. It grows by itself, but does not
    /// become narrower by itself.
    func fill(_ size: NSSize) {
        minSize = size
        layout.imageWidth = size.width - 2 * textContainerInset.width - 10 - rowMargins
        if style.wrapsText, frame.width != size.width { setFrameSize(NSSize(width: size.width, height: frame.height)) }
        sizeToFit()
        guard !style.wrapsText, let textContainer else { return }
        layout.ensureLayout(for: textContainer)
        let used = layout.usedRect(for: textContainer).width + 2 * textContainerInset.width
        setFrameSize(NSSize(width: max(size.width, used.rounded(.up)), height: frame.height))
    }
}

extension NoteTextView: NSTextStorageDelegate {
    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        // Grow what is waiting to be styled so that it covers both changes, wherever the new one moved the old one.
        if let old = changedText {
            let start = max(0, min(old.location, old.location + delta, editedRange.location))
            let end = max(NSMaxRange(old), NSMaxRange(old) + delta, NSMaxRange(editedRange))
            changedText = NSRange(location: start, length: end - start)
        } else {
            changedText = editedRange
        }
        if editedRange.location < shownLines.location {
            shownLines.location = max(0, shownLines.location + delta)
        } else if editedRange.location <= NSMaxRange(shownLines) {
            shownLines.length = max(0, shownLines.length + delta)
        }
    }
}

private final class CheckboxElement: NSAccessibilityElement {
    var onPress: (() -> Void)?

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

extension NSFont {
    static func bold(_ font: NSFont) -> NSFont { NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
}
