import AppKit
import MacNotesCore

/// The bottom right corner of a note: drag it to change the size of the note. The text keeps its size.
final class ResizeHandle: NSView {
    static let size: CGFloat = 22

    var tint = NSColor.black { didSet { needsDisplay = true } }
    var onDoubleClick: (() -> Void)?
    private var start: (mouse: NSPoint, frame: CGRect)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // The mouse is followed on the screen, because the window's own coordinates move while it is resized.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() } else { beginDrag(at: NSEvent.mouseLocation) }
    }

    override func mouseDragged(with event: NSEvent) { drag(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { start = nil }

    func beginDrag(at mouse: NSPoint) { start = window.map { (mouse, $0.frame) } }

    /// The top left corner stays where it is.
    func drag(to mouse: NSPoint) {
        guard let window, let start else { return }
        var frame = start.frame
        frame.size.width = max(window.minSize.width, start.frame.width + mouse.x - start.mouse.x)
        frame.size.height = max(window.minSize.height, start.frame.height - mouse.y + start.mouse.y)
        frame.origin.y = start.frame.maxY - frame.height
        window.setFrame(frame, display: true)
    }

    override func resetCursorRects() {
        if #available(macOS 15, *) {
            addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all))
        } else {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let lines = NSBezierPath()
        for length in [5.0, 9.0] {
            lines.move(to: NSPoint(x: bounds.maxX - 9 - length, y: 9))
            lines.line(to: NSPoint(x: bounds.maxX - 9, y: 9 + length))
        }
        lines.lineWidth = 1.5
        lines.lineCapStyle = .round
        tint.setStroke()
        lines.stroke()
    }
}
