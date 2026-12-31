import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NoteStyleTests: XCTestCase {
    func testEachThemeHasItsFont() {
        for theme in ThemeID.allCases {
            let font = NoteTextView.font(for: NoteStyle(theme: theme, fontSize: 17))
            XCTAssertEqual(font.pointSize, 17)
            if let name = Theme.defaultFontName(theme) {
                XCTAssertEqual(font.familyName, name)
            } else if theme == .widget {
                XCTAssertTrue(font.fontName.contains("Rounded"), font.fontName)
            } else {
                XCTAssertEqual(font, .systemFont(ofSize: 17))
            }
        }
    }

    func testAChosenFontWinsAndAMissingOneGivesTheSystemFont() {
        XCTAssertEqual(NoteTextView.font(for: NoteStyle(theme: .cartoon, fontName: "Menlo")).familyName, "Menlo")
        XCTAssertEqual(NoteTextView.font(for: NoteStyle(theme: .cartoon, fontName: "No Such Font", fontSize: 20)), .systemFont(ofSize: 20))
    }

    func testNotebookTextSitsOnEvenLines() {
        let view = NoteTextView(size: CGSize(width: 400, height: 400))
        view.apply(style: NoteStyle(theme: .notebook), color: .yellow)
        view.replaceTextFromDisk("# Title\n- [ ] a\n**b** and `code`\n\nend")
        let layout = view.layoutManager!
        layout.ensureLayout(for: view.textContainer!)
        var tops: [CGFloat] = []
        layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { rect, _, _, _, _ in
            tops.append(rect.minY)
        }
        XCTAssertEqual(tops, (0..<5).map { CGFloat($0) * view.lineHeight })
    }

    func testWordWrapCanBeTurnedOffAndOnAgain() {
        let view = NoteTextView(size: CGSize(width: 260, height: 200)), content = NoteContentView(textView: view)
        content.frame = CGRect(x: 0, y: 0, width: 260, height: 240)
        view.replaceTextFromDisk(String(repeating: "word ", count: 60) + "\nend")
        func lines() -> Int {
            content.layoutSubtreeIfNeeded()
            let layout = view.layoutManager!
            layout.ensureLayout(for: view.textContainer!)
            var count = 0
            let glyphs = NSRange(location: 0, length: layout.numberOfGlyphs)
            layout.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in count += 1 }
            return count
        }
        XCTAssertGreaterThan(lines(), 5)
        XCTAssertEqual(view.frame.width, 260)

        view.apply(style: NoteStyle(wrapsText: false), color: .yellow)
        XCTAssertEqual(lines(), 2)
        XCTAssertGreaterThan(view.frame.width, 1000)
        XCTAssertTrue(content.scrollView.hasHorizontalScroller)

        content.scrollView.contentView.scroll(to: NSPoint(x: 400, y: 0))
        view.apply(style: .standard, color: .yellow)
        XCTAssertGreaterThan(lines(), 5)
        XCTAssertEqual(view.frame.width, 260)
        XCTAssertEqual(content.scrollView.contentView.bounds.minX, 0)
        XCTAssertFalse(content.scrollView.hasHorizontalScroller)
    }

    func testWithoutWordWrapTheTextStillFillsTheNote() {
        let view = NoteTextView(size: CGSize(width: 260, height: 200)), content = NoteContentView(textView: view)
        view.apply(style: NoteStyle(wrapsText: false), color: .yellow)
        view.replaceTextFromDisk("a")
        for width in [260.0, 400, 200] {
            content.frame = CGRect(x: 0, y: 0, width: width, height: 240)
            content.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.frame.size, content.scrollView.contentSize)
        }
    }
}
