import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Several parts of the text selected at once, such as a column selected with ⌥.
@MainActor
final class SeveralPartsTests: XCTestCase {
    private var window: NSWindow!

    private func editor(_ text: String, _ parts: [NSRange]) -> NoteTextView {
        let view = NoteTextView(size: CGSize(width: 260, height: 240))
        window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.replaceTextFromDisk(text)
        select(parts, in: view)
        return view
    }

    private func select(_ parts: [NSRange], in view: NoteTextView) {
        view.setSelectedRanges(parts.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
    }

    private func part(_ location: Int, _ length: Int) -> NSRange { NSRange(location: location, length: length) }

    private func choose(_ style: LineStyle, in view: NoteTextView) {
        let item = NSMenuItem()
        item.representedObject = style
        view.toggleLineStyle(item)
    }

    func testStylesChangeEveryPartInOneStep() {
        let view = editor("abc\nabc", [part(0, 1), part(4, 1)])
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "**a**bc\n**a**bc")
        XCTAssertEqual(view.selectedRanges, [part(2, 1), part(10, 1)].map { NSValue(range: $0) })
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "abc\nabc")
        XCTAssertEqual(view.undoManager?.canUndo, false)
        view.undoManager?.redo()
        XCTAssertEqual(view.string, "**a**bc\n**a**bc")
    }

    func testAStyleIsTakenAwayOnlyIfAllPartsHaveIt() {
        let view = editor("**a**bc\nabc", [part(2, 1), part(8, 1)])
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "**a**bc\n**a**bc")
        select([part(2, 1), part(10, 1)], in: view)
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "abc\nabc")
    }

    /// The first part becomes shorter, although it gets the style.
    func testAPartThatHasTheStyleHereAndThereGetsItTooWithoutExtraSymbols() {
        let view = editor("**a** b **c**\nd", [part(0, 13), part(14, 1)])
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "**a b c**\n**d**")
    }

    func testPartsWithoutTextAndPartsThatShareASymbolAreLeftAlone() {
        let view = editor("a c\nb d", [part(0, 1), part(1, 1), part(4, 1)])
        view.toggleItalic(nil)
        XCTAssertEqual(view.string, "*a* c\n*b* d")
        let shared = editor("*a*b*", [part(1, 1), part(3, 1)])
        shared.toggleItalic(nil)
        XCTAssertEqual(shared.string, "ab*")
    }

    func testAColumnIsOneList() {
        let view = editor("one\ntwo\nthree\nfour", [part(1, 1), part(5, 1), part(9, 1)])
        choose(.numbered, in: view)
        XCTAssertEqual(view.string, "1. one\n2. two\n3. three\nfour")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "one\ntwo\nthree\nfour")
    }

    func testLinesBetweenThePartsStayAsTheyAre() {
        let view = editor("# one\ntwo\nthree", [part(2, 1), part(4, 1), part(10, 2)])
        choose(.heading(1), in: view)
        XCTAssertEqual(view.string, "# one\ntwo\n# three")
        select([part(2, 1), part(13, 1)], in: view)
        choose(.heading(1), in: view)
        XCTAssertEqual(view.string, "one\ntwo\nthree")
    }

    func testPlainTextReplacesAllParts() {
        let board = NSPasteboard(name: .init("macnotes-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("x\r\ny", forType: .string)
        let view = editor("abc\nabc", [part(0, 1), part(4, 1)])
        view.clipboard = board
        view.pasteAsPlainText(nil)
        XCTAssertEqual(view.string, "x\nybc\nbc", "as the system pastes")
        XCTAssertEqual(view.selectedRange(), part(3, 0))
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "abc\nabc")
    }

    func testNothingIsChangedInALockedNoteOrBeyondTheLimit() {
        let view = editor("abc\nabc", [part(0, 1), part(4, 1)])
        view.setLocked(true)
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "abc\nabc")

        let long = String(repeating: "a", count: 249_996), full = editor(long, [part(0, 1), part(2, 1)])
        var refused = 0
        full.onTooLong = { refused += 1 }
        full.toggleBold(nil)
        XCTAssertEqual(refused, 1)
        XCTAssertEqual(full.length, 249_996)
    }

    func testALongColumnDoesNotStopTheApp() {
        let count = 5000
        let view = editor(String(repeating: "abcd\n", count: count), (0..<count).map { part($0 * 5, 1) })
        let clock = ContinuousClock()
        XCTAssertLessThan(clock.measure { view.toggleBold(nil) }, .seconds(4 * slowness))
        XCTAssertEqual(view.string, String(repeating: "**a**bcd\n", count: count))
        XCTAssertEqual(view.selectedRanges.count, count)
    }

    func testPartsThatHadTheStyleStaySelected() {
        let view = editor("**a**bc\nabc", [part(2, 1), part(8, 1)])
        view.toggleBold(nil)
        XCTAssertEqual(view.selectedRanges, [part(2, 1), part(10, 1)].map { NSValue(range: $0) })
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "abc\nabc")

        let lines = editor("one\ntwo\n# three", [part(0, 3), part(10, 5)])
        choose(.heading(1), in: lines)
        XCTAssertEqual(lines.string, "# one\ntwo\n# three")
        XCTAssertEqual(lines.selectedRanges.count, 2)
        choose(.heading(1), in: lines)
        XCTAssertEqual(lines.string, "one\ntwo\nthree")
    }

    func testAColumnInOneLongLineDoesNotStopTheApp() {
        let count = 800, line = String(repeating: "abcd **efg** ", count: 4000)
        let view = editor(line, (0..<count).map { part($0 * 65, 1) })
        let clock = ContinuousClock()
        XCTAssertLessThan(clock.measure { view.toggleItalic(nil) }, .seconds(4 * slowness))
        XCTAssertTrue(view.string.hasPrefix("*a*bcd **efg** abcd"))
    }
}
