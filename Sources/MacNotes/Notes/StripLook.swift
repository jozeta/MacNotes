import AppKit
import MacNotesCore

/// What a theme adds to the strip at the top of a note.
struct StripLook: Equatable {
    /// How far the boxes of a note are ticked.
    struct Progress: Equatable {
        let done, total: Int
        /// Only how many are left, instead of a ring.
        var showsOpenOnly = false

        var text: String { showsOpenOnly ? "\(total - done)" : "\(done) of \(total)" }
        var spoken: String { showsOpenOnly ? "\(total - done) open \(total - done == 1 ? "task" : "tasks")" : "\(done) of \(total) done" }
    }

    /// The buttons of a small Mac window.
    var isWindow = false
    /// In the middle, while the note is not folded.
    var caption: String?
    var progress: Progress?

    init() {}

    init(theme: ThemeID, note: Note) {
        isWindow = theme == .window
        switch theme {
        // A note of one line would say everything twice.
        case .window: caption = note.excerpt.isEmpty ? nil : note.writtenTitle
        case .page: caption = AlarmText.full(note.modified)
        case .widget, .list: progress = note.progress.map { Progress(done: $0.done, total: $0.total, showsOpenOnly: theme == .list) }
        default: break
        }
    }
}

/// The progress of a note in its strip.
final class ProgressMark: NSView {
    var progress: StripLook.Progress? { didSet { if progress != oldValue { update() } } }
    var color = NSColor.black { didSet { needsDisplay = true } }
    private static let ring: CGFloat = 14

    private var text: NSAttributedString {
        let isCount = progress?.showsOpenOnly == true
        let font = NSFont.monospacedDigitSystemFont(ofSize: isCount ? 15 : 11, weight: isCount ? .bold : .semibold)
        return NSAttributedString(string: progress?.text ?? "", attributes: [.font: font, .foregroundColor: color])
    }

    private func update() {
        isHidden = progress == nil
        setAccessibilityElement(progress != nil)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(progress?.spoken)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: text.size().width.rounded(.up) + (progress?.showsOpenOnly == true ? 0 : Self.ring + 5), height: 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let progress else { return }
        let text = text, size = text.size()
        text.draw(at: NSPoint(x: 0, y: (bounds.height - size.height) / 2))
        guard !progress.showsOpenOnly else { return }
        let center = NSPoint(x: bounds.maxX - Self.ring / 2 - 1, y: bounds.midY), radius = Self.ring / 2 - 1.5
        func arc(_ part: Double, _ color: NSColor) {
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * part, clockwise: true)
            path.lineWidth = 3
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()
        }
        arc(0.9999, color.withAlphaComponent(0.2))
        if progress.done > 0 { arc(min(0.9999, Double(progress.done) / Double(progress.total)), color) }
    }
}

/// The round buttons of a window. Grey until the note is used, like those of other windows.
enum WindowButton: CaseIterable {
    case hide, fold, fit

    func image(isActive: Bool, isDark: Bool) -> NSImage {
        let colors: [WindowButton: Int] = [.hide: 0xED6A5E, .fold: 0xF4BF4F, .fit: 0x61C554]
        let color = isActive ? RGB(hex: colors[self] ?? 0) : isDark ? RGB(hex: 0x5A5D61) : RGB(hex: 0xC9C9C6)
        return NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.25, dy: 0.25))
            NSColor(color).setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.2).setStroke()
            circle.lineWidth = 0.5
            circle.stroke()
            guard isActive else { return true }
            NSColor.black.withAlphaComponent(0.6).setStroke()
            symbol.stroke()
            return true
        }
    }

    /// Tells them apart without the colours.
    private var symbol: NSBezierPath {
        let path = NSBezierPath()
        func line(_ one: NSPoint, _ other: NSPoint) {
            path.move(to: one)
            path.line(to: other)
        }
        switch self {
        case .hide:
            line(NSPoint(x: 4, y: 4), NSPoint(x: 8, y: 8))
            line(NSPoint(x: 4, y: 8), NSPoint(x: 8, y: 4))
        case .fold: line(NSPoint(x: 3.2, y: 6), NSPoint(x: 8.8, y: 6))
        case .fit:
            line(NSPoint(x: 6, y: 3.2), NSPoint(x: 6, y: 8.8))
            line(NSPoint(x: 3.2, y: 6), NSPoint(x: 8.8, y: 6))
        }
        path.lineWidth = 1.2
        path.lineCapStyle = .round
        return path
    }
}
