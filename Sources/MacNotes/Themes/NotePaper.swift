import AppKit
import MacNotesCore

/// How the paper of each theme is drawn.
struct NotePaper {
    static let ink = NSColor(srgbRed: 0.106, green: 0.106, blue: 0.106, alpha: 1)

    let theme: ThemeID
    let color: RGB
    /// The Mac is dark, and the theme follows it.
    let isDark: Bool
    /// What the text is on.
    let paper: RGB
    let effects: PaperEffects

    init(theme: ThemeID, color: RGB, isDark: Bool = false, effects: PaperEffects = PaperEffects()) {
        self.effects = effects
        self.theme = theme
        self.color = color
        self.isDark = isDark && theme.followsSystem
        paper = Theme.paper(theme, color: color, isDark: self.isDark)
    }

    /// For titles, boxes and links. Readable on the card of a list too.
    var accentColor: NSColor {
        NSColor(Theme.accent(color, on: theme == .list && isDark ? Theme.card(isDark: true) : paper))
    }
    var tickColor: NSColor { isDark || theme == .slate ? .black : .white }

    /// The colour of text and symbols on this paper.
    var textColor: NSColor { NoteColors.textIsDark(on: paper) ? .black : .white }

    /// The text colour, fainter but still readable.
    func fadedTextColor(_ opacity: Double, contrast: Double = 4.5) -> NSColor {
        textColor.withAlphaComponent(NoteColors.textOpacity(opacity, on: paper, contrast: contrast))
    }

    /// Behind highlighted text: amber that keeps dark or light text readable.
    var highlightColor: NSColor {
        textColor == .black
            ? NSColor(srgbRed: 1, green: 0.7, blue: 0.2, alpha: 0.8) : NSColor(srgbRed: 0.45, green: 0.27, blue: 0, alpha: 0.85)
    }

    /// The outline of the paper. y goes up.
    func outline(in rect: CGRect) -> NSBezierPath {
        if theme != .realistic {
            let radius = radius(in: rect)
            return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        }
        // The lower right corner curls up a little.
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.maxX, y: rect.minY + 9))
        path.curve(
            to: NSPoint(x: rect.maxX - 50, y: rect.minY), controlPoint1: NSPoint(x: rect.maxX - 8, y: rect.minY + 3),
            controlPoint2: NSPoint(x: rect.maxX - 26, y: rect.minY))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY))
        path.close()
        return path
    }

    /// Smaller for a folded note.
    func radius(in rect: CGRect) -> CGFloat {
        let radii: [ThemeID: CGFloat] = [
            .mac: 13, .glass: 20, .window: 11, .widget: 22, .list: 16, .page: 12, .cartoon: 18, .notebook: 4, .slate: 6, .kraft: 1,
        ]
        return min(radii[theme] ?? 0, rect.height / 2, rect.width / 2)
    }

    /// `opacity` is for the themes that let what is behind them shine through.
    func draw(in rect: CGRect, opacity: CGFloat = 1) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let outline = outline(in: rect)
        outline.addClip()
        NSColor(paper).withAlphaComponent(theme.isTranslucent ? opacity : 1).setFill()
        outline.fill()
        switch theme {
        case .mac, .glass, .widget, .list, .page: break
        case .window: drawWindowBar(in: rect)
        case .slate: drawSlate(in: rect)
        case .kraft: drawKraft(in: rect)
        case .realistic:
            // The glued edge at the top, and light falling on the curled corner.
            let top = NSRect(x: rect.minX, y: rect.maxY - rect.height * 0.16, width: rect.width, height: rect.height * 0.16)
            NSGradient(starting: NSColor.black.withAlphaComponent(0.1), ending: .clear)?.draw(in: top, angle: -90)
            NSGradient(colorsAndLocations: (.clear, 0), (.clear, 0.6), (NSColor.white.withAlphaComponent(0.56 * effects.shine), 0.88),
                       (NSColor.black.withAlphaComponent(0.08), 1))?.draw(in: rect, angle: -45)
        case .cartoon:
            Self.ink.setStroke()
            outline.lineWidth = 7 // half of it is clipped away
            outline.stroke()
        case .notebook:
            NSColor(srgbRed: 0.85, green: 0.45, blue: 0.45, alpha: 0.8).setFill()
            NSRect(x: rect.minX + 34, y: rect.minY, width: 1.5, height: rect.height).fill()
            NSColor.black.withAlphaComponent(0.35).setFill()
            for hole in stride(from: rect.maxY - 30, to: rect.minY + 14, by: -45) {
                NSBezierPath(ovalIn: NSRect(x: rect.minX + 12, y: hole - 5, width: 10, height: 10)).fill()
            }
        }
        if hasGloss { drawGloss(in: rect) }
        if theme.followsSystem { drawEdge(outline) }
    }

    // MARK: Shadow

    /// Room around the paper for the largest shadow.
    static let shadowMargin: CGFloat = 40

    /// Draws only outside the paper, so that it does not darken translucent paper.
    func drawShadow(_ strength: ShadowStrength, around rect: CGRect, in bounds: CGRect) {
        guard strength != .none else { return }
        let level = [ShadowStrength.light: 0, .medium: 1, .strong: 2][strength] ?? 1
        let outline = outline(in: rect)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let outside = NSBezierPath(rect: bounds)
        outside.append(outline)
        outside.windingRule = .evenOdd
        outside.addClip()
        if theme == .cartoon {
            let offset: CGFloat = [4, 7, 11][level]
            outline.transform(using: AffineTransform(translationByX: offset, byY: -offset))
            Self.ink.setFill()
            outline.fill()
            return
        }
        softShadow(of: outline, blur: [8, 16, 26][level], drop: [2, 6, 10][level], alpha: [0.25, 0.38, 0.55][level])
        if theme == .realistic {
            // The curled corner is further from the wall, so its shadow falls lower.
            let corner = NSBezierPath()
            corner.move(to: NSPoint(x: rect.maxX - 110, y: rect.minY + 6))
            corner.line(to: NSPoint(x: rect.maxX - 5, y: rect.minY + 6))
            corner.line(to: NSPoint(x: rect.maxX - 9, y: rect.minY - 5))
            corner.close()
            softShadow(of: corner, blur: 9, drop: 5, alpha: [0.35, 0.5, 0.65][level])
        }
    }

    /// Only the shadow: the shape that casts it is drawn far outside the view.
    private func softShadow(of path: NSBezierPath, blur: CGFloat, drop: CGFloat, alpha: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let shadow = NSShadow()
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = NSSize(width: Self.farAway, height: -drop)
        shadow.shadowColor = .black.withAlphaComponent(alpha)
        shadow.set()
        NSColor.black.setFill()
        let caster = NSBezierPath(cgPath: path.cgPath)
        caster.transform(using: AffineTransform(translationByX: -Self.farAway, byY: 0))
        caster.fill()
    }

    private static let farAway: CGFloat = 5000
}

/// The paper behind a note's text.
final class PaperView: NSView {
    /// macOS draws the blur, and after a change of desktop it comes back late.
    var showsBlur: Bool { !blur.isHidden }
    var paper = NotePaper(theme: .mac, color: .yellow) { didSet { update() } }
    private let blur = NSVisualEffectView()
    private let tint = PaperTintView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.material = .popover
        for view in [blur, tint] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(update), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func update() {
        let isOpaque = !paper.theme.isTranslucent || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        blur.isHidden = isOpaque || !paper.effects.blurs
        // A light material behind dark text and the other way round keeps the text readable on any wallpaper.
        blur.appearance = NSAppearance(named: paper.textColor == .black ? .aqua : .darkAqua)
        tint.paper = paper
        tint.opacity = isOpaque ? 1 : paper.opacity
        tint.needsDisplay = true
        updateMask()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateMask()
    }

    /// Cuts the blur to the outline of the paper.
    private func updateMask() {
        let radius = paper.radius(in: bounds).rounded(.down)
        guard !blur.isHidden, radius > 0, blur.maskImage?.capInsets.top != radius else { return }
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        blur.maskImage = image
    }
}

private final class PaperTintView: NSView {
    var paper = NotePaper(theme: .mac, color: .yellow)
    var opacity: CGFloat = 1

    override func draw(_ dirtyRect: NSRect) { paper.draw(in: bounds, opacity: opacity) }
}

/// The shadow is a window of its own behind the note, so that clicks on it go to whatever is below.
final class ShadowPanel: NSPanel {
    private let shadowView = ShadowView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        animationBehavior = .none
        contentView = shadowView
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }

    /// Its ends go around the edge of the paper, so they are drawn here.
    var ribbon: NoteRibbon? {
        didSet {
            guard ribbon != oldValue else { return }
            shadowView.ribbon = ribbon
            shadowView.needsDisplay = true
        }
    }

    func update(paper: NotePaper, strength: ShadowStrength) {
        shadowView.paper = paper
        shadowView.strength = strength
        shadowView.needsDisplay = true
    }

    func follow(_ frame: CGRect) {
        setFrame(frame.insetBy(dx: -NotePaper.shadowMargin, dy: -NotePaper.shadowMargin), display: true)
    }
}

private final class ShadowView: NSView {
    var paper = NotePaper(theme: .mac, color: .yellow)
    var strength = ShadowStrength.medium
    var ribbon: NoteRibbon?

    override func draw(_ dirtyRect: NSRect) {
        let margin = NotePaper.shadowMargin
        let rect = bounds.insetBy(dx: margin, dy: margin)
        paper.drawShadow(strength, around: rect, in: bounds)
        guard ribbon != nil || paper.theme == .kraft else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        // Only outside the paper, which can be translucent.
        let outside = NSBezierPath(rect: bounds)
        outside.append(paper.outline(in: rect))
        outside.windingRule = .evenOdd
        outside.addClip()
        if paper.theme == .kraft { paper.drawTape(in: rect) }
        guard let ribbon else { return }
        let corner = NSAffineTransform()
        corner.translateX(by: rect.minX, yBy: rect.maxY)
        corner.scaleX(by: 1, yBy: -1)
        corner.concat()
        ribbon.draw()
    }
}
