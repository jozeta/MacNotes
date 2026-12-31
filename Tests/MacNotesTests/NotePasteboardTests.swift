import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NotePasteboardTests: XCTestCase {
    /// Not the user's own clipboard.
    private var board: NSPasteboard!
    private var window: NSWindow!

    override func setUp() async throws { board = NSPasteboard(name: .init("macnotes-test-\(UUID().uuidString)")) }
    override func tearDown() async throws { board.releaseGlobally() }

    private func editor(_ text: String) -> NoteTextView {
        let view = NoteTextView(size: CGSize(width: 260, height: 240))
        window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.loadImage = { path, _ in path == "Images/a.png" ? NSImage(size: NSSize(width: 520, height: 260)) : nil }
        view.replaceTextFromDisk(text)
        view.setSelectedRange(NSRange(location: view.length, length: 0))
        return view
    }

    private func put(_ values: [NSPasteboard.PasteboardType: String]) {
        board.clearContents()
        for (type, value) in values { board.setString(value, forType: type) }
    }

    // MARK: Text

    func testFormattedTextIsPastedAsMarkdown() {
        put([.string: "a bold word", .html: "a <b>bold</b> word"])
        let view = editor("x ")
        XCTAssertTrue(view.insert(from: board))
        XCTAssertEqual(view.string, "x a **bold** word")
        XCTAssertEqual(view.selectedRange().location, view.length)
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "x ")
    }

    func testTextWithoutFormattingIsPastedAsItIs() {
        put([.string: "let a = b * c * d", .html: "<div style=\"color:red\">let a = b * c * d</div>"])
        XCTAssertEqual(NotePasteboard.text(from: board), "let a = b * c * d")
        put([.string: "**typed**\r\nb"])
        let view = editor("")
        view.insert(from: board)
        XCTAssertEqual(view.string, "**typed**\nb")
    }

    func testRichTextFromATextEditor() throws {
        let lines = RichText.lines(markdown: "a **bold** *slanted* ~~old~~ [site](https://example.com)\n- one\n- two\n1. first\n2. second")
        let text = NotePasteboard.attributed(lines)
        let rtf = try XCTUnwrap(text.rtf(from: NSRange(location: 0, length: text.length), documentAttributes: [:]))
        board.clearContents()
        board.setString(text.string, forType: .string)
        board.setData(rtf, forType: .rtf)
        XCTAssertEqual(NotePasteboard.text(from: board), RichText.markdown(lines))
    }

    func testCopyingGivesMarkdownAndFormattedText() throws {
        let view = editor("# Title\n**b** ==h==")
        view.selectAll(nil)
        view.copySelection(to: board)
        XCTAssertEqual(board.string(forType: .string), "# Title\n**b** ==h==")
        XCTAssertEqual(board.string(forType: .html), "<meta charset=\"utf-8\"><h1>Title</h1><div><b>b</b> <mark>h</mark></div>")
        let rich = try XCTUnwrap(NSAttributedString(rtf: XCTUnwrap(board.data(forType: .rtf)), documentAttributes: nil))
        XCTAssertEqual(rich.string, "Title\nb h")
        XCTAssertEqual(NotePasteboard.text(from: board), "# Title\n**b** ==h==", "unchanged between notes")
    }

    func testATabInAListItemIsNotAMarker() throws {
        let list = NSTextList(markerFormat: .disc, options: 0), style = NSMutableParagraphStyle()
        style.textLists = [list]
        for text in ["Name\tvalue", "\t•\tName\tvalue"] {
            let lines = NotePasteboard.lines(NSAttributedString(string: text, attributes: [.paragraphStyle: style]))
            XCTAssertEqual(RichText.markdown(lines), "- Name\tvalue")
        }
    }

    func testMarkersOfOtherAppsAreRemoved() {
        let style = NSMutableParagraphStyle()
        style.textLists = [NSTextList(markerFormat: .decimal, options: 0)]
        for marker in ["1.", "(1)", "1.1.", "a)", "iv."] {
            let lines = NotePasteboard.lines(NSAttributedString(string: "\t\(marker)\tScope", attributes: [.paragraphStyle: style]))
            XCTAssertEqual(RichText.markdown(lines), "1. Scope", marker)
        }
    }

    func testNumbersGoOnAfterANestedItem() {
        let text = NotePasteboard.attributed(RichText.lines(markdown: "1. a\n  - b\n2. c")).string
        XCTAssertEqual(text, "\t1.\ta\n\t•\tb\n\t2.\tc")
    }

    func testCopyingAndCuttingSeveralParts() {
        let view = editor("one\ntwo\nthree")
        view.setSelectedRanges([NSRange(location: 0, length: 2), NSRange(location: 4, length: 2)].map { NSValue(range: $0) },
                               affinity: .downstream, stillSelecting: false)
        view.clipboard = board
        view.cut(nil)
        XCTAssertEqual(board.string(forType: .string), "on\ntw")
        XCTAssertEqual(view.string, "e\no\nthree")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "one\ntwo\nthree")
    }

    // MARK: Images

    func testPasteIsPossibleWithOnlyAnImage() {
        let view = editor(""), item = NSMenuItem(title: "", action: #selector(NSText.paste(_:)), keyEquivalent: "")
        view.clipboard = board
        board.clearContents()
        XCTAssertFalse(view.validateUserInterfaceItem(item))
        board.setData(Data([1]), forType: .png)
        XCTAssertTrue(view.validateUserInterfaceItem(item))
        XCTAssertTrue(view.validateMenuItem(item))
    }

    func testAnImageIsPastedOnlyWithoutText() {
        board.clearContents()
        board.setData(Data([1, 2, 3]), forType: .png)
        XCTAssertEqual(NotePasteboard.images(from: board), [Data([1, 2, 3])])
        let view = editor("")
        view.saveImage = { _ in "Images/a.png" }
        view.insert(from: board)
        XCTAssertEqual(view.string, "![](Images/a.png)")
        board.setString("text", forType: .string)
        XCTAssertEqual(NotePasteboard.images(from: board), [])
    }

    func testImageFilesArePasted() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "macnotes-\(UUID().uuidString).png")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        try Data([4]).write(to: file)
        board.clearContents()
        board.writeObjects([file as NSURL])
        XCTAssertTrue(NotePasteboard.hasImages(board))
        XCTAssertEqual(NotePasteboard.images(from: board), [Data([4])])
    }

    func testAnImageIsDrawnToFitAndMakesRoom() {
        let view = editor("a\n![](Images/a.png)\nb"), layout = view.layout
        layout.imageWidth = 200
        layout.ensureLayout(for: view.textContainer!)
        XCTAssertEqual(layout.imageRect(at: 2).size, CGSize(width: 200, height: 100))
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: 20, length: 1), actualCharacterRange: nil)
        let last = layout.boundingRect(forGlyphRange: glyphs, in: view.textContainer!)
        XCTAssertGreaterThanOrEqual(last.minY, layout.imageRect(at: 2).maxY)
        XCTAssertEqual(view.accessibilityChildren()?.count, 1)
        XCTAssertGreaterThan(view.textHeight, 130)
        XCTAssertTrue(editor("![](Images/missing.png)").imageElements().isEmpty)
    }

    func testBackspaceDeletesTheWholeImage() {
        let view = editor("a![](Images/a.png)")
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "a")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "a![](Images/a.png)")
        view.setSelectedRange(NSRange(location: 1, length: 0))
        view.deleteForward(nil)
        XCTAssertEqual(view.string, "a")
    }
}
