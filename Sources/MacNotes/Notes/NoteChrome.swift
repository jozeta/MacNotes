import AppKit
import MacNotesCore

/// The strip at the top of a note: drags the window, and shows its buttons while they are useful.
final class NoteStrip: NSView {
    let hideButton = NoteStrip.button("xmark", "Hide note")
    let menuButton = NoteStrip.button("ellipsis", "Note menu")
    private let buttons = NSStackView()
    private let label = NSTextField(labelWithString: "")
    private var alarm: String?
    /// Shown while the note is folded.
    var title: String? { didSet { updateLabel() } }
    var onDoubleClick: (() -> Void)?

    init() {
        super.init(frame: .zero)
        buttons.orientation = .horizontal
        buttons.spacing = 4
        buttons.addView(hideButton, in: .leading)
        buttons.addView(menuButton, in: .trailing)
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

    /// Shown all the time, so that you can see which notes will ring.
    func setAlarm(_ time: String?) {
        alarm = time
        updateLabel()
    }

    private func updateLabel() {
        label.stringValue = [alarm.map { "⏰ \($0)" }, title].compactMap(\.self).joined(separator: "  ")
        label.isHidden = label.stringValue.isEmpty
        label.setAccessibilityLabel([title, alarm.map { "Alarm at \($0)" }].compactMap(\.self).joined(separator: ", "))
    }

    var labelText: String { label.stringValue }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Faded rather than removed, so that VoiceOver always finds the buttons.
    func setButtonsVisible(_ visible: Bool) { buttons.alphaValue = visible ? 1 : 0 }

    func setTint(_ color: NSColor) {
        for button in [hideButton, menuButton] { button.contentTintColor = color }
        label.textColor = color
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
        let label = NSTextField(labelWithString: "Alarm")
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        spacing = 6
        // On a narrow note the buttons matter more.
        label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        label.lineBreakMode = .byClipping
        for button in [snoozeButton, dismissButton] { button.controlSize = .small }
        snoozeButton.toolTip = "Ring again in \(NoteStore.snoozeMinutes) minutes"
        addView(label, in: .leading)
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
    let resizeHandle = ResizeHandle()
    /// Long text stops here rather than at the edge.
    private var bottomMargin: NSLayoutConstraint?
    private var margin: CGFloat = 0
    /// Only the strip is shown.
    var isFolded = false {
        didSet {
            scrollView.isHidden = isFolded
            resizeHandle.isHidden = isFolded
            bottomMargin?.constant = isFolded ? 0 : margin
        }
    }
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    private var isHovered = false { didSet { updateButtons() } }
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

        problemLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        problemLabel.textColor = .white
        problemLabel.drawsBackground = true
        problemLabel.backgroundColor = NSColor(srgbRed: 0.7, green: 0.1, blue: 0.1, alpha: 1)
        problemLabel.isHidden = true
        problemLabel.maximumNumberOfLines = 3

        let stack = NSStackView(views: [strip, ringingBar, scrollView, problemLabel])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resizeHandle)
        let bottomMargin = bottomAnchor.constraint(equalTo: stack.bottomAnchor)
        self.bottomMargin = bottomMargin
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), bottomMargin,
            strip.heightAnchor.constraint(equalToConstant: FramePlacement.stripHeight),
            strip.widthAnchor.constraint(equalTo: stack.widthAnchor),
            ringingBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            problemLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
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

    func apply(_ paper: NotePaper, padding: NotePadding) {
        margin = padding.points - NoteTextView.inset(for: padding).height
        bottomMargin?.constant = isFolded ? 0 : margin
        paperView.paper = paper
        strip.setTint(paper.fadedTextColor(0.7, contrast: 3))
        resizeHandle.tint = paper.fadedTextColor(0.5, contrast: 3)
    }

    /// A click in the margin is meant for the text.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self || hit?.isDescendant(of: paperView) == true ? scrollView.documentView : hit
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

    func show(problem: String?) {
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private func updateButtons() {
        strip.setButtonsVisible(isHovered || isFocused)
        // Faded, because a hidden view would not get the mouse.
        resizeHandle.alphaValue = isHovered || isFocused ? 1 : 0
    }
}
