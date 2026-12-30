import AppKit
import MacNotesCore

/// What a note's ribbon shows: its label, its alarm, or both.
struct NoteRibbon: Equatable {
    var name: String?
    var alarm: String?
    var color: RGB
    var isRinging: Bool

    /// nil if there is nothing to show.
    init?(label: NoteLabel?, alarm: String?, isRinging: Bool) {
        guard label != nil || alarm != nil else { return nil }
        name = label?.title
        self.alarm = alarm
        self.isRinging = isRinging
        color = isRinging ? NoteLabel.ringingColor : label?.color ?? NoteLabel.alarmColor
    }

    /// An alarm on another day has no room for its time on one line.
    var lines: [String] {
        // Only the time, because the bar with the buttons needs the room of a second line.
        if isRinging, let time = alarm?.split(separator: " ").last { return ["⏰ \(time)"] }
        if let name { return [name.uppercased()] + (alarm.map { ["⏰ \($0)"] } ?? []) }
        guard let alarm, let space = alarm.lastIndex(of: " ") else { return ["⏰ \(alarm ?? "")"] }
        return ["⏰ \(alarm[..<space])", String(alarm[alarm.index(after: space)...])]
    }

    var accessibilityLabel: String {
        [name.map { "Label: \($0)" }, alarm.map { "Alarm at \($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    // MARK: Shape. All measures are from the note's top left corner, and y goes down.

    /// How far it goes around the edge of the paper.
    static let overhang: CGFloat = 5
    /// Where the upper edge meets the sides of the note.
    private static let outer: CGFloat = 48
    /// Where the lower edge meets them. A name and a time need two lines.
    var inner: CGFloat { lines.count > 1 ? 94 : 78 }

    /// The front, and the ends that curl behind the paper.
    private var front: NSBezierPath {
        let over = Self.overhang, outer = Self.outer, bend = over * 2.2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: inner, y: 0))
        path.curve(to: NSPoint(x: inner + over * 1.3, y: -over), controlPoint1: NSPoint(x: inner + over * 0.5, y: -over * 0.6),
                   controlPoint2: NSPoint(x: inner + over * 0.8, y: -over))
        path.line(to: NSPoint(x: outer + over + bend, y: -over))
        path.curve(to: NSPoint(x: outer - bend * 0.7, y: bend * 0.7), controlPoint1: NSPoint(x: outer + over * 1.4, y: -over),
                   controlPoint2: NSPoint(x: outer + over * 0.4, y: -over * 0.4))
        path.line(to: NSPoint(x: bend * 0.7, y: outer - bend * 0.7))
        path.curve(to: NSPoint(x: -over, y: outer + over + bend), controlPoint1: NSPoint(x: -over * 0.4, y: outer + over * 0.4),
                   controlPoint2: NSPoint(x: -over, y: outer + over * 1.4))
        path.line(to: NSPoint(x: -over, y: inner + over * 1.3))
        path.curve(to: NSPoint(x: 0, y: inner), controlPoint1: NSPoint(x: -over, y: inner + over * 0.8),
                   controlPoint2: NSPoint(x: -over * 0.6, y: inner + over * 0.5))
        path.close()
        return path
    }

    private var curl: NSBezierPath {
        let over = Self.overhang, path = NSBezierPath()
        for flip in [false, true] {
            func point(_ along: CGFloat, _ out: CGFloat) -> NSPoint {
                let place = NSPoint(x: inner + along * over, y: -out * over)
                return flip ? NSPoint(x: place.y, y: place.x) : place
            }
            path.move(to: point(0, 0))
            path.curve(to: point(1.3, 1), controlPoint1: point(0.5, 0.6), controlPoint2: point(0.8, 1))
            path.curve(to: point(3.3, 0), controlPoint1: point(2.3, 1), controlPoint2: point(3.1, 0.7))
            path.close()
        }
        return path
    }

    /// In a flipped view whose origin is the note's corner. Called twice: by the note, and by its shadow for what is outside.
    func draw() {
        let base = NSColor(color)
        func mixed(_ amount: CGFloat, _ other: NSColor) -> NSColor { base.blended(withFraction: amount, of: other) ?? base }
        mixed(0.5, .black).setFill()
        curl.fill()

        let front = front
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 2, height: -3)
        shadow.shadowColor = .black.withAlphaComponent(0.4)
        shadow.set()
        base.setFill()
        front.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Satin: light falls on the upper edge, and on the bends.
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        front.addClip()
        let start = NSPoint(x: Self.outer / 2, y: Self.outer / 2), end = NSPoint(x: inner / 2, y: inner / 2)
        NSGradient(colors: [mixed(0.1, .white), base, mixed(0.14, .black)])?
            .draw(from: start, to: end, options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        let shine = NSGradient(colorsAndLocations: (.black.withAlphaComponent(0.3), 0), (.white.withAlphaComponent(0.28), 0.3),
                               (.white.withAlphaComponent(0), 1))
        let over = Self.overhang, length = over * 4.5
        shine?.draw(in: NSRect(x: -over, y: 0, width: length, height: inner + 3 * over), angle: 0)
        shine?.draw(in: NSRect(x: 0, y: -over, width: inner + 3 * over, height: length), angle: 90)
    }

    // MARK: Text

    func drawText() {
        let ink: NSColor = NoteColors.textIsDark(on: color) ? .black : .white
        let centre = (Self.outer + inner) / 4
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let turn = NSAffineTransform()
        turn.translateX(by: centre, yBy: centre)
        turn.rotate(byDegrees: -45)
        turn.concat()
        let lines = lines
        for (index, line) in lines.enumerated() {
            let middle = lines.count == 1 ? 0 : index == 0 ? CGFloat(-6) : 6
            // The upper line is the shorter one, because the ribbon runs across a corner.
            let room = (Self.outer + inner) / 2 * 2.squareRoot() + 2 * middle - 14
            let text = Self.fitted(line, size: index == 0 || name == nil ? 10 : 9, room: room, ink: ink), size = text.size()
            text.draw(at: NSPoint(x: -size.width / 2, y: middle - size.height / 2))
        }
    }

    /// Smaller letters first, and then fewer.
    private static func fitted(_ text: String, size: CGFloat, room: CGFloat, ink: NSColor) -> NSAttributedString {
        func styled(_ text: String, _ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold), .foregroundColor: ink, .kern: size * 0.05,
            ])
        }
        for step in stride(from: size, through: 7.5, by: -0.5) where styled(text, step).size().width <= room { return styled(text, step) }
        var short = text
        while !short.isEmpty, styled(short + "…", 7.5).size().width > room { short.removeLast() }
        return styled(short.trimmingCharacters(in: .whitespaces) + "…", 7.5)
    }

    func contains(_ point: NSPoint) -> Bool { (Self.outer...inner).contains(point.x + point.y) && point.x >= 0 && point.y >= 0 }
}

/// The part of the ribbon that is on the paper. A click opens the labels, a drag moves the note.
final class RibbonView: NSView {
    var ribbon: NoteRibbon? {
        didSet {
            guard ribbon != oldValue else { return }
            isHidden = ribbon == nil
            setAccessibilityLabel(ribbon?.accessibilityLabel)
            needsDisplay = true
        }
    }
    var onClick: (() -> Void)?

    /// Room for the largest ribbon and its shadow.
    static let size: CGFloat = 110

    init() {
        super.init(frame: .zero)
        isHidden = true
        toolTip = "Choose a label or an alarm"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        ribbon?.draw()
        ribbon?.drawText()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let place = convert(point, from: superview)
        return !isHidden && ribbon?.contains(place) == true ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { return onClick?() ?? () }
            let start = event.locationInWindow, now = next.locationInWindow
            if hypot(now.x - start.x, now.y - start.y) > 3 { return window?.performDrag(with: event) ?? () }
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}
