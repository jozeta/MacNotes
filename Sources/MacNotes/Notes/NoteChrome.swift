import AppKit
import MacNotesCore

/// The strip at the top of a note: drags the window, and shows its buttons while they are useful.
final class NoteStrip: NSView {
    let hideButton = NoteStrip.button("xmark", "Hide note")
    let menuButton = NoteStrip.button("ellipsis", "Note menu")
    /// Only for a locked note, and says so.
    let lockButton = NoteStrip.button("lock.fill", "Unlock note")
    private let buttons = NSStackView()
    private let label = NSTextField(labelWithString: "")
    /// Shown while the note is folded, with what its ribbon says.
    var title: String? { didSet { updateLabel() } }
    var ribbon: NoteRibbon? { didSet { if ribbon != oldValue { updateLabel() } } }
    /// Not under the ribbon.
    var hidesOnTheRight = false {
        didSet {
            guard hidesOnTheRight != oldValue else { return }
            // First out of both sides: a view that is moved while it is still in the other would be removed.
            buttons.setViews([], in: .leading)
            buttons.setViews([], in: .trailing)
            buttons.setViews(hidesOnTheRight ? [] : [hideButton], in: .leading)
            buttons.setViews(hidesOnTheRight ? [lockButton, menuButton, hideButton] : [lockButton, menuButton], in: .trailing)
        }
    }
    var onDoubleClick: (() -> Void)?

    init() {
        super.init(frame: .zero)
        buttons.orientation = .horizontal
        buttons.spacing = 4
        buttons.addView(hideButton, in: .leading)
        buttons.addView(lockButton, in: .trailing)
        buttons.addView(menuButton, in: .trailing)
        lockButton.isHidden = true
        buttons.translatesAutoresizingMaskIntoConstraints = false
        addSubview(buttons)
        NSLayoutConstraint.activate([
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            buttons.topAnchor.constraint(equalTo: topAnchor),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor), label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
        ])
        setButtonsVisible(false)
    }

    private func updateLabel() {
        let text = NSMutableAttributedString()
        if let title {
            if let ribbon, let name = ribbon.name {
                let ink: NSColor = NoteColors.textIsDark(on: ribbon.color) ? .black : .white
                // The title needs the room more, to tell notes apart.
                let short = name.count > 12 ? name.prefix(11).trimmingCharacters(in: .whitespaces) + "…" : name
                text.append(NSAttributedString(
                    string: " \(short.uppercased()) ", attributes: [.backgroundColor: NSColor(ribbon.color), .foregroundColor: ink]))
                text.append(NSAttributedString(string: "  "))
            }
            text.append(NSAttributedString(string: title))
            if let alarm = ribbon?.alarm { text.append(NSAttributedString(string: "  ⏰ \(alarm)")) }
        }
        let whole = NSRange(location: 0, length: text.length), paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        text.addAttribute(.font, value: label.font ?? .systemFont(ofSize: 11), range: whole)
        text.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        text.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if value == nil { text.addAttribute(.foregroundColor, value: tint, range: range) }
        }
        label.attributedStringValue = text
        label.isHidden = title == nil
        label.setAccessibilityLabel([title, ribbon?.accessibilityLabel].compactMap(\.self).joined(separator: ", "))
    }

    var labelText: String { label.stringValue }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Faded rather than removed, so that VoiceOver always finds the buttons.
    func setButtonsVisible(_ visible: Bool) { buttons.alphaValue = visible ? 1 : 0 }

    private var tint = NSColor.black

    func setTint(_ color: NSColor) {
        tint = color
        for button in [hideButton, menuButton, lockButton] { button.contentTintColor = color }
        updateLabel()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() } else { window?.performDrag(with: event) }
    }

    /// Everything but the buttons is for dragging. The views in between would swallow the first click on a note in the
    /// background.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private static func button(_ symbol: String, _ label: String) -> NSButton {
        let button = FirstClickButton()
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }
}

/// Reacts to the first click also when another app is in front.
private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shown while a note's alarm rings.
final class RingingBar: NSStackView {
    let dismissButton: NSButton = FirstClickButton(title: "Dismiss", target: nil, action: nil)
    let snoozeButton: NSButton = FirstClickButton(title: "Snooze", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        spacing = 6
        for button in [snoozeButton, dismissButton] { button.controlSize = .small }
        snoozeButton.toolTip = "Ring again in \(NoteStore.snoozeMinutes) minutes"
        addView(snoozeButton, in: .trailing)
        addView(dismissButton, in: .trailing)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.7, green: 0.1, blue: 0.1, alpha: 1).cgColor
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A note's content: paper, strip, text, and a message when saving fails.
final class NoteContentView: NSView {
    let strip = NoteStrip()
    let scrollView = NSScrollView()
    private let paperView = PaperView()
    let ringingBar = RingingBar()
    /// Sets the alarm for the date in the line that is being written.
    let offerButton = NoteContentView.makeOfferButton()
    let resizeHandle = ResizeHandle()
    let ribbonView = RibbonView()
    /// Moves the bar with the buttons down on a narrow note.
    private let ribbonRoom = NSView()
    private var ribbonHeight: NSLayoutConstraint?
    var ribbon: NoteRibbon? { didSet { if ribbon != oldValue { updateRibbon() } } }
    var isRinging = false {
        didSet {
            ringingBar.isHidden = !isRinging
            if isRinging != oldValue { updateRibbon() }
        }
    }
    /// Long text stops here rather than at the edge.
    private var bottomMargin: NSLayoutConstraint?
    private var margin: CGFloat = 0
    /// Only the strip is shown.
    var isFolded = false {
        didSet {
            scrollView.isHidden = isFolded
            resizeHandle.isHidden = isFolded
            bottomMargin?.constant = isFolded ? 0 : margin
            updateRibbon()
            updateOffer()
        }
    }
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    var onHover: (() -> Void)?
    var isHovered = false {
        didSet {
            updateButtons()
            onHover?()
        }
    }
    var isFocused = false { didSet { updateButtons() } }

    init(textView: NSTextView) {
        super.init(frame: .zero)
        paperView.autoresizingMask = [.width, .height]
        addSubview(paperView)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = textView

        styleProblemLabel()

        let stack = NSStackView(views: [strip, ribbonRoom, ringingBar, scrollView, offerButton, problemLabel])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resizeHandle)
        ribbonView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ribbonView)
        ribbonRoom.isHidden = true
        let ribbonHeight = ribbonRoom.heightAnchor.constraint(equalToConstant: 0)
        self.ribbonHeight = ribbonHeight
        let bottomMargin = bottomAnchor.constraint(equalTo: stack.bottomAnchor)
        self.bottomMargin = bottomMargin
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), bottomMargin,
            strip.heightAnchor.constraint(equalToConstant: FramePlacement.stripHeight),
            strip.widthAnchor.constraint(equalTo: stack.widthAnchor),
            ribbonHeight,
            ribbonRoom.widthAnchor.constraint(equalTo: stack.widthAnchor),
            ribbonView.leadingAnchor.constraint(equalTo: leadingAnchor), ribbonView.topAnchor.constraint(equalTo: topAnchor),
            ribbonView.widthAnchor.constraint(equalToConstant: RibbonView.size),
            ribbonView.heightAnchor.constraint(equalToConstant: RibbonView.size),
            ringingBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            problemLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            offerButton.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -2 * ResizeHandle.size),
            resizeHandle.trailingAnchor.constraint(equalTo: trailingAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: ResizeHandle.size),
            resizeHandle.heightAnchor.constraint(equalToConstant: ResizeHandle.size),
        ])
        problemLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        updateButtons()
        apply(NotePaper(theme: .mac, color: .yellow), padding: .medium)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private func styleProblemLabel() {
        problemLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        problemLabel.textColor = .white
        problemLabel.drawsBackground = true
        problemLabel.backgroundColor = NSColor(srgbRed: 0.7, green: 0.1, blue: 0.1, alpha: 1)
        problemLabel.isHidden = true
        problemLabel.maximumNumberOfLines = 3
    }

    private static func makeOfferButton() -> NSButton {
        let button = FirstClickButton(title: "", target: nil, action: nil)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "alarm", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.isHidden = true
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    func apply(_ paper: NotePaper, padding: NotePadding) {
        margin = padding.points - NoteTextView.inset(for: padding).height
        bottomMargin?.constant = isFolded ? 0 : margin
        paperView.paper = paper
        updateRibbon()
        strip.setTint(paper.fadedTextColor(0.7, contrast: 3))
        offerButton.contentTintColor = paper.fadedTextColor(0.8, contrast: 4.5)
        resizeHandle.tint = paper.fadedTextColor(0.5, contrast: 3)
    }

    private func updateRibbon() {
        ribbonView.ribbon = isFolded ? nil : ribbon
        strip.ribbon = ribbon
        strip.hidesOnTheRight = ribbonView.ribbon != nil
        let textView = scrollView.documentView as? NoteTextView, bar = ringingBar.fittingSize
        ribbonRoom.isHidden = true
        guard let ribbon = ribbonView.ribbon else { return textView?.leaveCorner(0) ?? () }
        var top = FramePlacement.stripHeight
        if isRinging {
            // On a narrow note the ribbon would cover the buttons.
            let room = max(0, ribbon.inner - (bounds.width - bar.width) - ringingBar.edgeInsets.top - top)
            ribbonRoom.isHidden = room == 0
            ribbonHeight?.constant = room
            top += room + bar.height
        }
        // The shadow of the ribbon needs a little room too.
        textView?.leaveCorner(ribbon.inner + 6 - top)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if isRinging { updateRibbon() }
        updateOffer()
    }

    /// A click in the margin is meant for the text.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self || hit === ribbonRoom || hit?.isDescendant(of: paperView) == true ? scrollView.documentView : hit
    }

    /// The text fills the note, so that a click anywhere puts the cursor in it.
    override func layout() {
        super.layout()
        guard let textView = scrollView.documentView as? NoteTextView else { return }
        textView.fill(scrollView.contentSize)
    }

    /// The height at which all text is visible, and nothing more.
    var fittingHeight: CGFloat {
        layoutSubtreeIfNeeded()
        return bounds.height - scrollView.frame.height + ((scrollView.documentView as? NoteTextView)?.textHeight ?? 0)
    }

    /// The height at which the first line is visible. Less for one that is itself very high, such as a picture.
    var heightForFirstLine: CGFloat {
        layoutSubtreeIfNeeded()
        let line = (scrollView.documentView as? NoteTextView)?.firstLineEnd ?? 0
        return min(bounds.height - scrollView.frame.height + line, FramePlacement.defaultSize.height)
    }

    var hasProblem: Bool { !problemLabel.isHidden }

    func show(problem: String?) {
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil
    }

    var offer: DateOffer? { didSet { if offer != oldValue { updateOffer() } } }

    private func updateOffer() {
        offerButton.isHidden = offer == nil || isFolded
        guard let offer, !isFolded else { return }
        let time = AlarmText.time(offer.date)
        offerButton.title = "Set Alarm: \(time)"
        offerButton.setAccessibilityLabel(offerButton.title)
        // The time is what matters on a narrow note.
        if offerButton.fittingSize.width > bounds.width - 2 * ResizeHandle.size { offerButton.title = time }
        offerButton.toolTip = "Set an alarm for “\(offer.words)”"
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private func updateButtons() {
        strip.setButtonsVisible(isHovered || isFocused)
        // Faded, because a hidden view would not get the mouse.
        resizeHandle.alphaValue = isHovered || isFocused ? 1 : 0
    }
}
