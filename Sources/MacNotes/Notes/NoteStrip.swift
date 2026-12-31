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
    var hidesOnTheRight = false { didSet { if hidesOnTheRight != oldValue { arrangeButtons() } } }
    /// What the theme adds.
    var look = StripLook() {
        didSet {
            guard look != oldValue else { return }
            if look.isWindow != oldValue.isWindow { arrangeButtons() }
            updateLabel()
        }
    }
    let foldButton = NoteStrip.button("minus", "Fold note")
    let fitButton = NoteStrip.button("plus", "Fit note to text")
    let progressMark = ProgressMark()
    private var labelStart: NSLayoutConstraint?
    private var labelEnd: NSLayoutConstraint?
    private var progressEnd: NSLayoutConstraint?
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
        // In the middle, unless a long title needs the room beside it.
        let middle = label.centerXAnchor.constraint(equalTo: centerXAnchor)
        middle.priority = .defaultLow - 1
        NSLayoutConstraint.activate([middle, label.centerYAnchor.constraint(equalTo: centerYAnchor)])
        labelEnd = trailingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 34)
        // On a very narrow note there is no room for it. It must not make the window wider.
        labelEnd?.priority = .defaultLow + 1
        labelStart = label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32)
        progressMark.translatesAutoresizingMaskIntoConstraints = false
        progressMark.isHidden = true
        addSubview(progressMark)
        progressMark.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1).isActive = true
        progressEnd = trailingAnchor.constraint(equalTo: progressMark.trailingAnchor, constant: 34)
        for constraint in [labelStart, labelEnd, progressEnd] { constraint?.isActive = true }
        setButtonsVisible(false)
    }

    /// Beside a ribbon there is no room for all buttons on a narrow note. Folding and fitting are also in the menu.
    private var showsAllButtons: Bool { look.isWindow && (!hidesOnTheRight || bounds.width >= 210) }

    override func setFrameSize(_ size: NSSize) {
        let before = showsAllButtons
        super.setFrameSize(size)
        if showsAllButtons != before { arrangeButtons() }
    }

    private func arrangeButtons() {
        let closing = showsAllButtons ? [hideButton, foldButton, fitButton] : [hideButton]
        // First out of both sides: a view that is moved while it is still in the other would be removed.
        buttons.setViews([], in: .leading)
        buttons.setViews([], in: .trailing)
        buttons.setViews(hidesOnTheRight ? [] : closing, in: .leading)
        buttons.setViews([lockButton, menuButton] + (hidesOnTheRight ? closing : []), in: .trailing)
        buttons.spacing = look.isWindow ? 0 : 4
        if !look.isWindow { hideButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Hide note") }
        setButtonsVisible(areButtonsVisible)
        updateLabel()
    }

    private func updateLabel() {
        let folding = title == nil ? "Fold note" : "Unfold note"
        foldButton.toolTip = folding
        foldButton.setAccessibilityLabel(folding)
        fitButton.isEnabled = title == nil
        progressMark.progress = title == nil ? look.progress : nil
        // Beside the buttons, or the ribbon on the left.
        let closing: CGFloat = showsAllButtons ? 74 : 28
        let end = 34 + (hidesOnTheRight ? closing : 0) + (lockButton.isHidden ? 0 : 28)
        labelStart?.constant = hidesOnTheRight ? 80 : closing + 6
        for constraint in [labelEnd, progressEnd] { constraint?.constant = end }
        let text = NSMutableAttributedString()
        if title == nil, let caption = look.caption { text.append(NSAttributedString(string: caption)) }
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
        label.isHidden = title == nil && look.caption == nil
        label.setAccessibilityLabel(
            title == nil ? look.caption : [title, ribbon?.accessibilityLabel].compactMap(\.self).joined(separator: ", "))
    }

    var labelText: String { label.stringValue }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Faded rather than removed, so that VoiceOver always finds the buttons.
    func setButtonsVisible(_ visible: Bool) {
        areButtonsVisible = visible
        // A window always shows its round buttons.
        buttons.alphaValue = visible || look.isWindow ? 1 : 0
        for button in [menuButton, lockButton] { button.alphaValue = visible || !look.isWindow ? 1 : 0 }
        guard look.isWindow else { return }
        for (button, kind) in [(hideButton, WindowButton.hide), (foldButton, .fold), (fitButton, .fit)] {
            button.image = kind.image(isActive: visible, isDark: isDark)
        }
    }

    private var areButtonsVisible = false
    private var isDark = false
    private var tint = NSColor.black

    func setTint(_ color: NSColor, accent: NSColor? = nil, isDark: Bool = false) {
        tint = color
        self.isDark = isDark
        for button in [hideButton, menuButton, lockButton] { button.contentTintColor = accent ?? color }
        progressMark.color = accent ?? color
        setButtonsVisible(areButtonsVisible)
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
final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
