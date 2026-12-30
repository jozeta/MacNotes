import CoreGraphics

/// Where notes go on screen, in AppKit's coordinates (y goes up). Screens are given as their usable areas.
public enum FramePlacement {
    public static let defaultSize = CGSize(width: 260, height: 240)
    public static let minimumSize = CGSize(width: 160, height: 120)
    /// The strip a note is dragged by. As long as part of it is on a screen, the note can be moved by hand.
    public static let stripHeight: CGFloat = 28
    private static let step: CGFloat = 24

    /// The frame itself if the note can be reached there, otherwise one that is fully on a screen.
    public static func visible(_ frame: CGRect, screens: [CGRect]) -> CGRect {
        guard let first = screens.first else { return frame }
        let strip = CGRect(x: frame.minX, y: frame.maxY - stripHeight, width: frame.width, height: stripHeight)
        let home = screens.max { area($0.intersection(frame)) < area($1.intersection(frame)) } ?? first
        let screen = area(home.intersection(frame)) > 0 ? home : first
        let size = CGSize(
            width: min(max(frame.width, minimumSize.width), screen.width),
            height: min(max(frame.height, minimumSize.height), screen.height))
        let reachable = screens.contains { screen in
            let part = screen.intersection(strip)
            return part.width >= 40 && part.height >= stripHeight / 2
        }
        if reachable, size == frame.size { return frame }
        return CGRect(
            origin: CGPoint(
                x: min(max(frame.minX, screen.minX), screen.maxX - size.width),
                y: min(max(frame.minY, screen.minY), screen.maxY - size.height)),
            size: size)
    }

    /// The centre of the screen, or a step down and to the right of the last new note.
    public static func newNote(on screen: CGRect, after previous: CGRect?) -> CGRect {
        guard let previous, screen.intersects(previous) else {
            return CGRect(
                origin: CGPoint(x: screen.midX - defaultSize.width / 2, y: screen.midY - defaultSize.height / 2), size: defaultSize)
        }
        let next = CGRect(
            origin: CGPoint(x: previous.minX + step, y: previous.maxY - step - defaultSize.height), size: defaultSize)
        if screen.contains(next) { return next }
        return CGRect(origin: CGPoint(x: screen.minX + step, y: screen.maxY - step - defaultSize.height), size: defaultSize)
    }

    // MARK: Folding and tidying

    /// The strip of a note, where it is.
    public static func folded(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.maxY - stripHeight, width: frame.width, height: stripHeight)
    }

    /// The whole note under a strip.
    public static func unfolded(_ strip: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: strip.minX, y: strip.maxY - height, width: strip.width, height: height)
    }

    /// Another height with the top where it is, but on the screen: a tall note moves up, and is never taller than the screen.
    public static func resized(_ frame: CGRect, height: CGFloat, on screen: CGRect) -> CGRect {
        let height = min(max(height, minimumSize.height), screen.height)
        return CGRect(x: frame.minX, y: max(frame.maxY - height, screen.minY), width: frame.width, height: height)
    }

    /// Puts notes in columns from the top left, in the order they are read now. When the screen is full, the next ones
    /// start again, a step further in.
    public static func tidied(_ frames: [CGRect], on screen: CGRect) -> [CGRect] {
        let gap: CGFloat = 16
        var result = frames
        var round: CGFloat = 0
        var left = screen.minX + gap, top = screen.maxY - gap, width: CGFloat = 0
        let order = frames.indices.sorted { (frames[$0].minX, -frames[$0].maxY, $0) < (frames[$1].minX, -frames[$1].maxY, $1) }
        for index in order {
            let size = frames[index].size
            if width > 0, top - size.height < screen.minY + gap {
                left += width + gap
                top = screen.maxY - gap - round * step
                width = 0
            }
            if left + size.width > screen.maxX, left > screen.minX + gap + round * step {
                round += 1
                left = screen.minX + gap + round * step
                top = screen.maxY - gap - round * step
                width = 0
            }
            // As much as possible of a note that is larger than the screen, from its top.
            let bottom = min(max(top - size.height, screen.minY), screen.maxY - size.height)
            result[index].origin = CGPoint(x: max(min(left, screen.maxX - size.width), screen.minX), y: bottom)
            top -= size.height + gap
            width = max(width, size.width)
        }
        return result
    }

    private static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}
