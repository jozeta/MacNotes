import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ResizeHandleTests: XCTestCase {
    private var panel: NotePanel!
    private var textView: NoteTextView!
    private var content: NoteContentView!
    private let start = CGRect(x: 300, y: 300, width: 260, height: 240)

    override func setUp() async throws {
        panel = NotePanel(frame: start)
        textView = NoteTextView(size: start.size)
        content = NoteContentView(textView: textView)
        panel.contentView = content
        panel.setFrame(start, display: false)
        content.layoutSubtreeIfNeeded()
    }

    func testOnlyTheBottomRightCornerIsTheHandle() {
        XCTAssertTrue(content.hitTest(NSPoint(x: 254, y: 6)) === content.resizeHandle)
        XCTAssertFalse(content.hitTest(NSPoint(x: 6, y: 6)) === content.resizeHandle)
        XCTAssertFalse(content.hitTest(NSPoint(x: 254, y: 60)) === content.resizeHandle)
        XCTAssertTrue(content.resizeHandle.acceptsFirstMouse(for: nil))
        XCTAssertFalse(content.resizeHandle.mouseDownCanMoveWindow)
    }

    func testDraggingResizesFromTheTopLeftCorner() {
        content.resizeHandle.beginDrag(at: NSPoint(x: 555, y: 305))
        content.resizeHandle.drag(to: NSPoint(x: 600, y: 290))
        content.resizeHandle.drag(to: NSPoint(x: 655, y: 255))
        XCTAssertEqual(panel.frame, CGRect(x: 300, y: 250, width: 360, height: 290))
    }

    func testANoteCannotBecomeSmallerThanTheMinimum() {
        content.resizeHandle.beginDrag(at: NSPoint(x: 555, y: 305))
        content.resizeHandle.drag(to: NSPoint(x: 0, y: 900))
        XCTAssertEqual(panel.frame.size, FramePlacement.minimumSize)
        XCTAssertEqual(panel.frame.minX, start.minX)
        XCTAssertEqual(panel.frame.maxY, start.maxY)
    }

    func testTheTextKeepsItsSizeAndOnlyGetsMoreRoom() {
        textView.apply(style: .standard, color: .yellow)
        textView.replaceTextFromDisk("# Title\nSome text")
        func fonts() -> [NSFont?] {
            [0, 2, 10].map { textView.textStorage?.attribute(.font, at: $0, effectiveRange: nil) as? NSFont }
        }
        let before = fonts(), strip = content.strip.frame.height
        content.resizeHandle.beginDrag(at: NSPoint(x: 555, y: 305))
        content.resizeHandle.drag(to: NSPoint(x: 655, y: 205))
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(fonts(), before)
        XCTAssertEqual(content.strip.frame.height, strip)
        XCTAssertEqual(textView.frame.width, 360)
        XCTAssertEqual(textView.textContainer!.size.width, 360 - 2 * textView.textContainerInset.width)
    }
}
