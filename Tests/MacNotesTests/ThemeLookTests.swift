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
}
