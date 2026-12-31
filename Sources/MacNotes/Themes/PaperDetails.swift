import AppKit
import MacNotesCore

/// What the newer themes add to their paper. y goes up.
extension NotePaper {
    func drawWindowBar(in rect: CGRect) {
        let bar = CGRect(x: rect.minX, y: rect.maxY - FramePlacement.stripHeight, width: rect.width, height: FramePlacement.stripHeight)
        (isDark ? NSColor.white.withAlphaComponent(0.07) : .black.withAlphaComponent(0.05)).setFill()
        bar.fill(using: .sourceOver)
        NSColor.black.withAlphaComponent(isDark ? 0.4 : 0.13).setFill()
        CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: 0.5).fill(using: .sourceOver)
    }

    func drawSlate(in rect: CGRect) {
        NSGradient(starting: NSColor(RGB(hex: 0x34383D)), ending: NSColor(RGB(hex: 0x25282C)))?.draw(in: rect, angle: -80)
        NSColor.white.withAlphaComponent(0.12).setFill()
        CGRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1).fill(using: .sourceOver)
    }

    /// Light packing paper with a hint of its fibres, held by tape in the note's colour.
    func drawKraft(in rect: CGRect) {
        NSGradient(starting: NSColor(RGB(hex: 0xF3E6D1)), ending: NSColor(RGB(hex: 0xEBD9BD)))?.draw(in: rect, angle: -70)
        NSColor(srgbRed: 0.45, green: 0.3, blue: 0.12, alpha: 0.05).setFill()
        for line in stride(from: rect.minY, to: rect.maxY, by: 4) {
            CGRect(x: rect.minX, y: line, width: rect.width, height: 1).fill(using: .sourceOver)
        }
        drawTape(in: rect)
    }

    /// Goes over the top edge: the paper draws the part inside, and the window with the shadow the part outside.
    func drawTape(in rect: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let place = NSAffineTransform()
        place.translateX(by: rect.midX, yBy: rect.maxY + 3)
        place.rotate(byDegrees: 2)
        place.concat()
        let width = min(96, rect.width * 0.44), tape = CGRect(x: -width / 2, y: -13, width: width, height: 26)
        NSBezierPath(rect: tape).addClip()
        NSColor(Theme.mix(Theme.strong(color), 0.8, RGB(hex: 0xFFFFFF))).withAlphaComponent(0.9).setFill()
        tape.fill(using: .sourceOver)
        NSColor.white.withAlphaComponent(0.28).setFill()
        for start in stride(from: tape.minX - 26, to: tape.maxX, by: 14) {
            let stripe = NSBezierPath()
            stripe.move(to: NSPoint(x: start, y: tape.minY))
            stripe.line(to: NSPoint(x: start + 6, y: tape.minY))
            stripe.line(to: NSPoint(x: start + 18, y: tape.maxY))
            stripe.line(to: NSPoint(x: start + 12, y: tape.maxY))
            stripe.fill()
        }
    }

    /// A thin edge, so that a white or dark note stands out from what is behind it.
    func drawEdge(_ outline: NSBezierPath) {
        let isGlass = theme == .glass, isWhite = isDark || isGlass
        let opacity = isDark ? (isGlass ? 0.3 : 0.17) : isGlass ? 0.7 : 0.09
        (isWhite ? NSColor.white : .black).withAlphaComponent(opacity).setStroke()
        outline.lineWidth = theme == .glass ? 2 : 1 // half of it is clipped away
        outline.stroke()
    }
}
