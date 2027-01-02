import AppKit
import MacNotesCore

/// What the newer themes add to their paper. y goes up.
extension NotePaper {
    /// How much the paper covers of what is behind it.
    var opacity: CGFloat {
        guard theme.isTranslucent else { return 1 }
        let least = leastOpacity
        let middle = theme == .mac ? 0.85 : effects.blurs ? 0.5 : 0.8
        // Also when the least is more than that, so that the slider always changes something.
        let usual = max(middle, least + (1 - least) * 0.3), part = effects.seeThrough * 2
        return part <= 1 ? 1 - (1 - usual) * part : usual - (usual - least) * (part - 1)
    }

    /// Without blur nothing evens out what is behind the text, which may be as dark or light as the text itself.
    private var leastOpacity: Double {
        guard !effects.blurs else { return 0.15 }
        var opacity = 0.7
        while opacity < 1, NoteColors.contrast(textOnPaper, Theme.mix(paper, opacity, textOnPaper)) < 4.6 {
            opacity = min(opacity + 0.02, 1)
        }
        return opacity
    }

    private var textOnPaper: RGB { RGB(hex: NoteColors.textIsDark(on: paper) ? 0x000000 : 0xFFFFFF) }

    /// The hardest to read on. The same for all positions of the slider, so that the text need not be styled again.
    var worstPaper: RGB {
        theme.isTranslucent && !effects.blurs ? Theme.mix(paper, leastOpacity, textOnPaper) : paper
    }

    /// On the curled corner of Realistic. Not more than usual behind white text.
    var cornerLight: CGFloat { min(0.56 * effects.shine, textColor == .white ? 0.28 : 1) }

    /// Light on the upper part. Not on a light note with white text, which it would make hard to read.
    var hasGloss: Bool {
        effects.shine > 0.5 && (theme == .slate || theme == .glass && (isDark || textColor == .black))
    }

    func drawGloss(in rect: CGRect) {
        let isOnDark = textColor == .white, strength = effects.shine * 2 - 1
        // On dark paper only behind the buttons, because it would take contrast from the text.
        let height = isOnDark ? min(FramePlacement.stripHeight, rect.height) : rect.height * 0.45
        let top = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
        NSGradient(starting: .white.withAlphaComponent((isOnDark ? 0.1 : 0.6) * strength), ending: .white.withAlphaComponent(0))?
            .draw(in: top, angle: -90)
    }

    func drawWindowBar(in rect: CGRect) {
        let bar = CGRect(x: rect.minX, y: rect.maxY - FramePlacement.stripHeight, width: rect.width, height: FramePlacement.stripHeight)
        (isDark ? NSColor.white.withAlphaComponent(0.07) : .black.withAlphaComponent(0.05)).setFill()
        bar.fill(using: .sourceOver)
        NSColor.black.withAlphaComponent(isDark ? 0.4 : 0.13).setFill()
        CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: 0.5).fill(using: .sourceOver)
    }

    func drawSlate(in rect: CGRect) {
        NSGradient(starting: NSColor(RGB(hex: 0x34383D)), ending: NSColor(RGB(hex: 0x25282C)))?.draw(in: rect, angle: -80)
        NSColor.white.withAlphaComponent(0.24 * effects.shine).setFill()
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
        let glass = min((isDark ? 0.6 : 1.4) * effects.shine, 1), opacity = isGlass ? glass : isDark ? 0.17 : 0.09
        (isWhite ? NSColor.white : .black).withAlphaComponent(opacity).setStroke()
        outline.lineWidth = theme == .glass ? 2 : 1 // half of it is clipped away
        outline.stroke()
    }
}
