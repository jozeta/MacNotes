import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// What the themes add around and behind the text.
@MainActor
final class ThemeLookTests: ExtrasTestCase {
    private func color(_ index: Int, _ view: NoteTextView) -> NSColor? {
        view.textStorage?.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
    }

    func testWindowHasTheButtonsOfAWindow() throws {
        preferences.noteStyle.theme = .window
        let note = try note("Plan\nmore"), strip = note.content.strip
        XCTAssertEqual(strip.labelText, "Plan")
        XCTAssertNotNil(strip.foldButton.window)
        strip.foldButton.performClick(nil)
        XCTAssertTrue(saved(note).isFolded)
        XCTAssertEqual(strip.foldButton.toolTip, "Unfold note")
        XCTAssertFalse(strip.fitButton.isEnabled)
        strip.foldButton.performClick(nil)
        XCTAssertFalse(saved(note).isFolded)
        strip.hideButton.performClick(nil)
        XCTAssertEqual(saved(note).state, .hidden)
    }

    func testOtherThemesHaveNoWindowButtonsAlsoAfterAChange() throws {
        let note = try note("Plan\nmore"), strip = note.content.strip
        for theme in [ThemeID.window, .mac, .window, .page] {
            preferences.noteStyle.theme = theme
            controller.changed()
            XCTAssertEqual(strip.foldButton.window != nil, theme == .window, "\(theme)")
            XCTAssertNotNil(strip.hideButton.window, "\(theme)")
            XCTAssertNotNil(strip.menuButton.window, "\(theme)")
        }
    }

    func testProgressIsShownAndSpoken() throws {
        let note = try note("Shop\n- [x] a\n- [ ] b\n- [ ] c"), mark = note.content.strip.progressMark
        XCTAssertTrue(mark.isHidden)
        for (theme, text, spoken) in [(ThemeID.widget, "1 of 3", "1 of 3 done"), (.list, "2", "2 open tasks")] {
            preferences.noteStyle.theme = theme
            controller.changed()
            XCTAssertEqual(mark.progress?.text, text)
            XCTAssertEqual(mark.accessibilityValue() as? String, spoken)
        }
        controller.change(note.id) { $0.isFolded = true }
        XCTAssertTrue(mark.isHidden, "the folded title says it already")
    }

    func testTheFirstLineIsATitleUnlessItIsATaskOrLong() throws {
        for (text, isTitle) in [
            ("Shop\nmilk", true), ("# Shop\nmilk", true), ("- [ ] milk", false), ("- milk", false), ("1. milk", false), ("\nmilk", false),
            (String(repeating: "long ", count: 30), false), ("", false),
        ] {
            let view = NoteTextView(size: CGSize(width: 260, height: 240))
            view.replaceTextFromDisk(text)
            for theme in ThemeID.allCases {
                view.apply(style: NoteStyle(theme: theme), color: .yellow)
                XCTAssertEqual(view.titleRange != nil, isTitle && theme.hasTitleLine, "\(theme) \(text)")
            }
        }
    }

    func testTheTitleFollowsWhatIsWritten() {
        let view = NoteTextView(size: CGSize(width: 260, height: 240))
        view.apply(style: NoteStyle(theme: .slate), color: .yellow)
        view.replaceTextFromDisk("Shop\nmilk")
        XCTAssertEqual(color(0, view), view.paper.accentColor)
        XCTAssertEqual(color(5, view), view.paper.textColor)
        view.insertText("\n", replacementRange: NSRange(location: 2, length: 0))
        XCTAssertEqual(color(0, view), view.paper.accentColor)
        XCTAssertEqual(color(3, view), view.paper.textColor, "no longer in the title")
        view.insertText("", replacementRange: NSRange(location: 2, length: 1))
        XCTAssertEqual(color(3, view), view.paper.accentColor)
    }

    /// The accent is only checked on the paper, and an amber highlight is much darker or lighter.
    func testHighlightedTextKeepsTheColourOfText() {
        for theme in ThemeID.allCases where theme.hasAccents {
            for isDark in [false, true] {
                let view = NoteTextView(size: CGSize(width: 260, height: 240))
                view.apply(style: NoteStyle(theme: theme), color: .yellow, isDark: isDark)
                view.replaceTextFromDisk("a ==marked== b\n==[link](https://example.com)== [link](https://example.com)")
                XCTAssertEqual(color(5, view), view.paper.textColor, "\(theme)")
                XCTAssertEqual(color(19, view), view.paper.textColor, "\(theme)")
                XCTAssertEqual(color(50, view), view.paper.accentColor, "\(theme)")
            }
        }
    }

    func testTheRibbonCoversNoButtonsOfANarrowWindow() throws {
        preferences.noteStyle.theme = .window
        let note = try note("a") { ($0.label, $0.isLocked, $0.alarm) = ("urgent", true, .now + 3600) }, strip = note.content.strip
        for width in [160.0, 200, 215, 400] {
            note.panel.setFrame(CGRect(x: 100, y: 300, width: width, height: 200), display: false)
            note.content.layoutSubtreeIfNeeded()
            let end = try XCTUnwrap(note.content.ribbon).inner - strip.bounds.midY
            for button in [strip.hideButton, strip.menuButton, strip.lockButton] {
                XCTAssertGreaterThanOrEqual(button.convert(button.bounds, to: strip).minX + 4, end, "\(width) \(button.toolTip ?? "")")
            }
            XCTAssertEqual(strip.foldButton.window != nil, width > 210, "\(width)")
        }
    }

    func testNotesFollowADarkMac() throws {
        preferences.noteStyle.theme = .page
        let note = try note("a"), view = try editor(note)
        note.panel.appearance = NSAppearance(named: .darkAqua)
        note.applyStyle()
        XCTAssertEqual(view.paper.textColor, .white)
        note.panel.appearance = NSAppearance(named: .aqua)
        note.applyStyle()
        XCTAssertEqual(view.paper.textColor, .black)
    }

    // MARK: Effects

    private func paper(
        _ theme: ThemeID, _ effects: PaperEffects = PaperEffects(), color: RGB = .yellow, isDark: Bool = false
    ) -> NotePaper {
        NotePaper(theme: theme, color: color, isDark: isDark, effects: effects)
    }

    func testPaperLooksAsBeforeUntilTheEffectsAreChanged() {
        XCTAssertEqual(paper(.glass).opacity, 0.5)
        XCTAssertEqual(paper(.mac).opacity, 0.85)
        XCTAssertEqual(paper(.page).opacity, 1)
        XCTAssertFalse(paper(.glass).hasGloss)
    }

    func testPaperLetsMoreOrLessThrough() {
        for theme in [ThemeID.mac, .glass] {
            for blurs in [true, false] {
                let steps = stride(from: 0, through: 1, by: 0.1).map {
                    paper(theme, PaperEffects(seeThrough: $0, blurs: blurs)).opacity
                }
                XCTAssertEqual(steps[0], 1)
                for (more, less) in zip(steps, steps.dropFirst()) { XCTAssertGreaterThan(more, less, "\(theme) \(blurs)") }
            }
        }
        XCTAssertEqual(paper(.kraft, PaperEffects(seeThrough: 1)).opacity, 1)
    }

    /// Nothing evens out what is behind the paper then.
    func testTextIsReadableWithoutBlurOnAnyWallpaper() {
        for theme in [ThemeID.mac, .glass] {
            for color in NoteColors.presets.map(\.rgb) + [0x007AFF, 0x777777, 0x204080, 0xFF0000, 0x000000].map(RGB.init(hex:)) {
                for isDark in [false, true] {
                    let paper = paper(theme, PaperEffects(seeThrough: 1, blurs: false), color: color, isDark: isDark)
                    let text = RGB(hex: paper.textColor == .black ? 0x000000 : 0xFFFFFF)
                    for behind in [RGB(hex: 0x000000), RGB(hex: 0xFFFFFF)] {
                        let seen = Theme.mix(paper.paper, paper.opacity, behind), place = "\(theme) \(color) \(isDark) \(behind)"
                        XCTAssertGreaterThanOrEqual(NoteColors.contrast(text, seen), 4.5, place)
                        // Ticked items and symbols.
                        let faded = Theme.mix(text, paper.fadedTextColor(0.5).alphaComponent, seen)
                        XCTAssertGreaterThanOrEqual(NoteColors.contrast(faded, seen), 4.49, place)
                    }
                }
            }
        }
    }

    /// The blur is drawn by macOS, and comes back late after a change of desktop.
    func testBlurCanBeTurnedOff() {
        let view = PaperView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        view.paper = paper(.glass)
        XCTAssertEqual(view.showsBlur, !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        view.paper = paper(.glass, PaperEffects(blurs: false))
        XCTAssertFalse(view.showsBlur)
    }

    func testShineChangesOnlyPaperThatShines() throws {
        func picture(_ theme: ThemeID, _ shine: Double) throws -> Data {
            let image = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 120, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            paper(theme, PaperEffects(shine: shine)).draw(in: CGRect(x: 0, y: 0, width: 120, height: 120))
            return try XCTUnwrap(image.tiffRepresentation)
        }
        for theme in ThemeID.allCases {
            let pictures = try Set([0, 0.5, 1].map { try picture(theme, $0) })
            XCTAssertEqual(pictures.count, theme.shines ? 3 : 1, "\(theme)")
        }
    }

    /// The light on the curled corner falls on the text.
    func testShineKeepsWhiteTextReadable() {
        let dark = RGB(hex: 0x204080)
        XCTAssertEqual(paper(.realistic, PaperEffects(shine: 1), color: dark).cornerLight, 0.28)
        XCTAssertEqual(paper(.realistic, PaperEffects(shine: 0), color: dark).cornerLight, 0)
        XCTAssertGreaterThan(paper(.realistic, PaperEffects(shine: 1)).cornerLight, 0.5)
    }

    /// A slider changes them many times a second, also of very long notes.
    func testTheSlidersDoNotStyleTheTextAgain() throws {
        preferences.noteStyle.theme = .glass
        let note = try note("a"), view = try editor(note)
        view.textStorage?.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(location: 0, length: 1))
        preferences.noteStyle.effects.seeThrough = 0.9
        preferences.noteStyle.effects.shine = 0.9
        controller.changed()
        XCTAssertEqual(color(0, view), .red)
        XCTAssertEqual(view.style, preferences.noteStyle)
        preferences.noteStyle.effects.blurs = false
        controller.changed()
        XCTAssertEqual(color(0, view), view.paper.textColor, "faded text depends on the blur")
    }

    func testAnOpenNoteFollowsTheEffects() throws {
        preferences.noteStyle.theme = .glass
        let note = try note("a")
        preferences.noteStyle.effects.seeThrough = 1
        controller.changed()
        XCTAssertEqual(try editor(note).paper.effects.seeThrough, 1)
    }
}
