import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// The space around the text, and what the mouse hits.
@MainActor
final class NoteLayoutTests: XCTestCase {
    private var panel: NotePanel!
    private var textView: NoteTextView!
    private var content: NoteContentView!

    override func setUp() async throws {
        panel = NotePanel(frame: CGRect(x: 300, y: 300, width: 400, height: 240))
        textView = NoteTextView(size: FramePlacement.defaultSize)
        content = NoteContentView(textView: textView)
        panel.contentView = content
        content.layoutSubtreeIfNeeded()
    }

    private func resize(_ width: CGFloat, _ height: CGFloat) {
        panel.setFrame(CGRect(x: 300, y: 300, width: width, height: height), display: true)
        content.layoutSubtreeIfNeeded()
    }

    /// Where the text is, in the note's coordinates.
    private func textRect() -> CGRect {
        let layout = textView.layoutManager!, container = textView.textContainer!
        layout.ensureLayout(for: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs), in: container)
        return textView.convert(rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y), to: content)
    }

    func testTheTextKeepsItsMarginsWhenTheNoteGetsNarrower() {
        for theme in ThemeID.allCases {
            textView.apply(style: NoteStyle(theme: theme, fontSize: 21), color: .yellow)
            textView.replaceTextFromDisk(String(repeating: "yes the menubar icon is visible ", count: 3))
            for width in [400.0, 300, 220, 160, 350] {
                resize(width, 240)
                XCTAssertEqual(textView.frame.width, width, "\(theme)")
                XCTAssertGreaterThanOrEqual(textRect().minX, NotePadding.medium.points)
                XCTAssertLessThanOrEqual(textRect().maxX, width - NotePadding.medium.points)
                textView.scrollRangeToVisible(NSRange(location: textView.string.utf16.count, length: 0))
                XCTAssertEqual(content.scrollView.contentView.bounds.minX, 0)
            }
        }
    }

    func testPaddingMovesTheTextAwayFromEveryEdge() {
        textView.replaceTextFromDisk(String(repeating: "yes the menubar icon is visible ", count: 60))
        for theme in ThemeID.allCases {
            var tops: [CGFloat] = []
            for padding in NotePadding.allCases + [.medium] {
                let style = NoteStyle(theme: theme, padding: padding)
                textView.apply(style: style, color: .yellow)
                content.apply(NotePaper(theme: theme, color: .yellow), padding: padding)
                for width in [160.0, 400] {
                    resize(width, 240)
                    XCTAssertEqual(textView.frame.width, width)
                    XCTAssertGreaterThanOrEqual(textRect().minX, padding.points)
                    XCTAssertLessThanOrEqual(textRect().maxX, width - padding.points)
                    let visible = content.scrollView.convert(content.scrollView.bounds, to: content)
                    XCTAssertGreaterThanOrEqual(visible.minY + textView.textContainerInset.height, padding.points)
                }
                tops.append(240 - textRect().maxY)
            }
            XCTAssertEqual(tops.dropLast(), tops.dropLast().sorted()[...], "more padding, more room at the top")
        }
    }

    func testANoteOpensWithItsTextAsWideAsTheNote() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-layout-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = AppController(folder: folder)
        controller.preferences.noteStyle = NoteStyle(theme: .realistic, fontSize: 21)
        defer { UserDefaults.standard.removeObject(forKey: "noteStyle") }
        try controller.store.load()
        for width in [258.0, 160, 420] {
            let frame = CGRect(x: 60, y: 60, width: width, height: 243)
            let id = controller.store.create(
                text: "yes the menubar icon is visible", color: .yellow, position: .desktop, frame: frame).id
            controller.changed()
            let note = try XCTUnwrap(controller.windows[id]?.window?.contentView as? NoteContentView)
            note.window?.displayIfNeeded()
            let text = try XCTUnwrap(note.scrollView.documentView)
            XCTAssertEqual(text.frame.width, width)
            controller.store.trash(id)
            controller.changed()
        }
    }

    func testLongTextStopsAboveTheBottomEdge() {
        textView.replaceTextFromDisk(String(repeating: "line\n", count: 60))
        content.layoutSubtreeIfNeeded()
        XCTAssertGreaterThanOrEqual(content.scrollView.convert(content.scrollView.bounds, to: content).minY, 12)
    }

    func testAClickInTheMarginGoesToTheText() {
        XCTAssertTrue(content.hitTest(NSPoint(x: 100, y: 3)) === textView)
        XCTAssertTrue(content.hitTest(NSPoint(x: 100, y: 100)) === textView)
    }

    /// The first click on a note in the background has to drag it, wherever in the strip it is.
    func testTheWholeStripDragsWithTheFirstClick() {
        content.strip.setAlarm("17:30")
        content.layoutSubtreeIfNeeded()
        for place in stride(from: 40.0, through: 360, by: 10) {
            let hit = content.hitTest(NSPoint(x: place, y: 240 - 12))
            XCTAssertTrue(hit === content.strip, "\(place): \(String(describing: hit))")
            XCTAssertEqual(hit?.acceptsFirstMouse(for: nil), true)
        }
        XCTAssertTrue(content.hitTest(NSPoint(x: 18, y: 240 - 14)) === content.strip.hideButton)
        XCTAssertTrue(content.hitTest(NSPoint(x: 400 - 18, y: 240 - 14)) === content.strip.menuButton)
    }
}
