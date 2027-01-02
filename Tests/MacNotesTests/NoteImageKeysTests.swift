import AppKit
import XCTest
@testable import MacNotes

/// An image is one character for the user, and its Markdown is out of sight: nothing may get into it, or delete a part of it.
@MainActor
final class NoteImageKeysTests: XCTestCase {
    private var window: NSWindow!
    private let image = "![](Images/2027-01-02-0a1b2c3d.png)"
    private var end: Int { 2 + (image as NSString).length }

    /// "a", a new line, the image and " b" unless `after` says otherwise.
    private func editor(cursor: Int, after: String = " b") -> NoteTextView {
        let view = NoteTextView(size: CGSize(width: 260, height: 240))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 240), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.loadImage = { _, _ in NSImage(size: NSSize(width: 100, height: 50), flipped: false) { _ in true } }
        view.replaceTextFromDisk("a\n" + image + after)
        view.setSelectedRange(NSRange(location: cursor, length: 0))
        return view
    }

    func testDeletingAWordDeletesTheWholeImage() {
        let back = [#selector(NSResponder.deleteWordBackward(_:)), #selector(NSResponder.deleteBackwardByDecomposingPreviousCharacter(_:))]
        for (command, cursor) in back.map({ ($0, end) }) + [(#selector(NSResponder.deleteWordForward(_:)), 2)] {
            let view = editor(cursor: cursor)
            view.doCommand(by: command)
            XCTAssertEqual(view.string, "a\n b", "\(command)")
            view.undoManager?.undo()
            XCTAssertEqual(view.string, "a\n" + image + " b", "\(command)")
        }
        let view = editor(cursor: end + 1)
        view.deleteWordBackward(nil)
        XCTAssertEqual(view.string, "a\nb", "with the space, as after a word")
    }

    func testDeletingAWordBesideAnImageLeavesItAlone() {
        let view = editor(cursor: end + 2)
        view.deleteWordBackward(nil)
        XCTAssertEqual(view.string, "a\n" + image + " ")
        XCTAssertEqual(view.selectedRange(), NSRange(location: end + 1, length: 0))
    }

    func testALockedNoteKeepsItsImage() {
        let view = editor(cursor: end)
        view.setLocked(true)
        view.deleteWordBackward(nil)
        XCTAssertEqual(view.string, "a\n" + image + " b")
    }

    func testMovingByWordsGoesOverTheImage() {
        let view = editor(cursor: end + 1)
        view.moveWordLeft(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
        view.moveWordRight(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: end, length: 0))
        view.moveWordLeft(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0), "also from just behind it")
    }

    func testSelectingByWordsTakesTheWholeImageOrNothing() {
        let view = editor(cursor: end)
        for _ in 0..<2 {
            view.moveWordLeftAndModifySelection(nil)
            XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: end - 2))
            view.moveWordRightAndModifySelection(nil)
            XCTAssertEqual(view.selectedRange(), NSRange(location: end, length: 0), "the image is let go again")
        }
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.moveWordRightAndModifySelection(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: end - 2))
        view.moveWordLeftAndModifySelection(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
        view.setSelectedRange(NSRange(location: 6, length: 3))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: end - 2))
        view.setSelectedRanges([NSRange(location: 4, length: 2), NSRange(location: 8, length: 2)].map { NSValue(range: $0) },
                               affinity: .downstream, stillSelecting: false)
        XCTAssertEqual(view.selectedRanges, [NSValue(range: NSRange(location: 2, length: end - 2))])
    }

    func testTheMouseStaysOutsideTheImage() {
        let view = editor(cursor: 0, after: "\nb")
        view.layout.ensureLayout(for: view.textContainer!)
        let rect = view.layout.imageRect(at: 2).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        for (place, index) in [(0.1, 2), (0.6, end), (0.95, end)] {
            XCTAssertEqual(view.characterIndexForInsertion(at: NSPoint(x: rect.minX + rect.width * place, y: rect.midY)), index)
        }
        for (proposed, expected) in [(NSRange(location: 3, length: 0), NSRange(location: end, length: 0)),
                                     (NSRange(location: 0, length: 3), NSRange(location: 0, length: end))] {
            XCTAssertEqual(view.selectionRange(forProposedRange: proposed, granularity: .selectByCharacter), expected)
        }
    }

    func testTheCursorIsOutsideAnImageThatWasJustWritten() {
        let view = editor(cursor: 0)
        view.replaceTextFromDisk("![](Images/a.pn)")
        view.setSelectedRange(NSRange(location: 15, length: 0))
        view.insertText("g", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, "![](Images/a.png)")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 17, length: 0))
        view.setSelectedRange(NSRange(location: 17, length: 0))
        view.replaceTextFromDisk("a\n" + image)
        XCTAssertEqual(view.selectedRange(), NSRange(location: end, length: 0))
    }

    func testComposingBesideAnImageIsNotDisturbed() {
        let view = editor(cursor: end), anywhere = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0), replacementRange: anywhere)
        XCTAssertEqual(view.markedRange(), NSRange(location: end, length: 1))
        view.insertText("か", replacementRange: anywhere)
        XCTAssertEqual(view.string, "a\n" + image + "か b")
        XCTAssertEqual(view.selectedRange(), NSRange(location: end + 1, length: 0))
    }
}
