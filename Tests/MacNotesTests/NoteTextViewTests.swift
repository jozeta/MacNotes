import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NoteTextViewTests: XCTestCase {
    /// In a window that is never shown, because undo belongs to the window.
    private var window: NSWindow!

    private func editor(_ text: String, cursor: Int? = nil) -> NoteTextView {
        let view = NoteTextView(size: CGSize(width: 260, height: 240))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 240), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.replaceTextFromDisk(text)
        view.setSelectedRange(NSRange(location: cursor ?? (text as NSString).length, length: 0))
        return view
    }

    private func type(_ text: String, in view: NoteTextView) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func isHidden(_ index: Int, in view: NoteTextView) -> Bool {
        let layout = view.layoutManager!
        layout.ensureLayout(for: view.textContainer!)
        return layout.propertyForGlyph(at: layout.glyphIndexForCharacter(at: index)) == .null || hiddenByNeighbour(index, layout)
    }

    /// A hidden character shares its glyph index with the next one that is shown.
    private func hiddenByNeighbour(_ index: Int, _ layout: NSLayoutManager) -> Bool {
        layout.characterIndexForGlyph(at: layout.glyphIndexForCharacter(at: index)) != index
    }

    private func font(at index: Int, in view: NoteTextView) -> NSFont? {
        view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
    }

    func testTypingStylesTheTextAndHidesSymbolsOnOtherLines() {
        let view = editor("")
        for character in "**b**" { type(String(character), in: view) }
        XCTAssertFalse(isHidden(0, in: view))
        type("\n", in: view)
        type("x", in: view)
        XCTAssertEqual(view.string, "**b**\nx")
        XCTAssertTrue(NSFontManager.shared.traits(of: font(at: 2, in: view)!).contains(.boldFontMask))
        XCTAssertFalse(NSFontManager.shared.traits(of: font(at: 6, in: view)!).contains(.boldFontMask))
        for star in [0, 1, 3, 4] { XCTAssertTrue(isHidden(star, in: view), "\(star)") }
        XCTAssertFalse(isHidden(2, in: view))
        view.setSelectedRange(NSRange(location: 2, length: 0))
        for star in [0, 1, 3, 4] { XCTAssertFalse(isHidden(star, in: view), "\(star)") }
    }

    func testAnUnfocusedNoteHidesAllSymbols() {
        let view = editor("**b**")
        view.showsSymbolsAtCursor = false
        XCTAssertTrue(isHidden(0, in: view))
        view.showsSymbolsAtCursor = true
        XCTAssertFalse(isHidden(0, in: view))
    }

    func testHeadingsAreLarger() {
        let view = editor("# A\nb")
        XCTAssertGreaterThan(font(at: 2, in: view)!.pointSize, font(at: 4, in: view)!.pointSize)
    }

    func testClickingACheckboxTicksItOnceAndUndoRestoresIt() {
        let view = editor("- [ ] a\nb"), box = view.checkboxes[0]
        view.mouseDown(with: click(at: box.rect, in: view))
        XCTAssertEqual(view.string, "- [x] a\nb")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 9, length: 0))
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "- [ ] a\nb")
    }

    private func click(at rect: CGRect, in view: NSView) -> NSEvent {
        NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func testCommandsChangeTheText() {
        var view = editor("- [ ] a")
        view.toggleCheckbox(nil)
        XCTAssertEqual(view.string, "- [x] a")
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "- [x] a\n- [ ] ")

        view = editor("word")
        view.selectAll(nil)
        view.toggleBold(nil)
        XCTAssertEqual(view.string, "**word**")
        view.toggleItalic(nil)
        XCTAssertEqual(view.string, "***word***")
        view.undoManager?.undo()
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "word")

        view = editor("plain")
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "plain\n")
    }

    func testPastingFormattedTextInsertsPlainText() throws {
        let view = editor(""), pasteboard = NSPasteboard(name: NSPasteboard.Name("macnotes-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let rich = NSAttributedString(string: "big", attributes: [.font: NSFont.boldSystemFont(ofSize: 40)])
        pasteboard.clearContents()
        pasteboard.writeObjects([rich])
        XCTAssertTrue(view.readSelection(from: pasteboard))
        XCTAssertEqual(view.string, "big")
        XCTAssertEqual(font(at: 0, in: view)?.pointSize, 14)
    }

    func testChangesAreReportedOnceTheTextIsComposed() {
        let view = editor("**b**\n")
        var reported: [String] = []
        view.onTextChange = { reported.append($0) }
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(reported, [])
        type("é", in: view)
        XCTAssertEqual(reported, ["**b**\né"])
    }

    func testComposingIsNotDisturbedByStyling() {
        let view = editor("**b** ")
        let none = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        var edits = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: view.textStorage, queue: nil) { _ in edits += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        view.setSelectedRange(view.selectedRange())
        XCTAssertEqual(edits, 0)
    }

    func testTypingInALongTextRestylesOnlyItsLine() {
        let line = "- [ ] some **bold** text\n"
        let view = editor(String(repeating: line, count: 8000), cursor: 25 * 4000 + 24)
        var styled = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: view.textStorage, queue: nil) { notification in
            styled = max(styled, (notification.object as? NSTextStorage)?.editedRange.length ?? 0)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        type("x", in: view)
        XCTAssertGreaterThan(styled, 0)
        XCTAssertLessThan(styled, 60)
    }

    func testALinkOpensWithCommandClickIfItIsAllowed() {
        for (link, opens) in [("https://a.se", true), ("file:///etc/passwd", false)] {
            let view = editor("[text](\(link))\n")
            var opened: [URL] = []
            view.openURL = { opened.append($0) }
            view.openLink(at: 2)
            XCTAssertEqual(opened.map(\.absoluteString), opens ? [link] : [])
        }
    }

    func testCheckboxesAreReadAsCheckboxes() throws {
        let view = editor("- [ ] Call\n- [x] Buy")
        let boxes = try XCTUnwrap(view.accessibilityChildren() as? [NSAccessibilityElement])
        XCTAssertEqual(boxes.map { $0.accessibilityRole() }, [.checkBox, .checkBox])
        XCTAssertEqual(boxes.map { $0.accessibilityLabel() }, ["Call", "Buy"])
        XCTAssertEqual(boxes.map { $0.accessibilityValue() as? Int }, [0, 1])
        XCTAssertTrue(boxes[0].accessibilityPerformPress())
        XCTAssertEqual(view.string, "- [x] Call\n- [x] Buy")
    }

    /// The accessibility system does not keep the elements it is given.
    func testCheckboxElementsStayAlive() {
        let view = editor("- [ ] Call")
        weak var element: AnyObject?
        autoreleasepool { element = view.accessibilityChildren()?.first as AnyObject? }
        XCTAssertNotNil(element)
    }

    private func formatMenu(_ view: NoteTextView) throws -> NSMenu {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: view.convert(NSPoint(x: 30, y: 10), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(view.menu(for: event))
        for title in ["Font", "Layout Orientation"] { XCTAssertNil(menu.item(withTitle: title), "a note cannot keep it") }
        XCTAssertGreaterThan(menu.items.count, 3, "the usual items are still there")
        for (one, next) in zip(menu.items, menu.items.dropFirst()) { XCTAssertFalse(one.isSeparatorItem && next.isSeparatorItem) }
        return try XCTUnwrap(menu.item(withTitle: "Format")?.submenu)
    }

    func testTheRightClickMenuFormatsTheSelection() throws {
        for (title, result) in [
            ("Bold", "**Call**"), ("Italic", "*Call*"), ("Strikethrough", "~~Call~~"), ("Code", "`Call`"), ("Large Heading", "# Call"),
            ("Medium Heading", "## Call"), ("Small Heading", "### Call"), ("List", "- Call"), ("Numbered List", "1. Call"),
            ("Checkbox", "- [ ] Call"), ("Link", "[Call](https://)"),
        ] {
            let view = editor("Call")
            let item = try XCTUnwrap(formatMenu(view).item(withTitle: title), title)
            view.setSelectedRange(NSRange(location: 0, length: 4))
            XCTAssertTrue(view.tryToPerform(try XCTUnwrap(item.action), with: item))
            XCTAssertEqual(view.string, result)
            view.undoManager?.undo()
            XCTAssertEqual(view.string, "Call", "undo \(title)")
        }
    }

    /// Bradley Hand, the font of the Realistic theme, has only one weight.
    func testBoldIsVisibleInEveryTheme() throws {
        for theme in ThemeID.allCases {
            // Below the first line, which some themes make bold as a title.
            let view = editor("x\na **b** c")
            view.apply(style: NoteStyle(theme: theme), color: .yellow)
            let storage = try XCTUnwrap(view.textStorage)
            func look(_ index: Int) -> (font: NSFont?, stroke: Double) {
                (storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont,
                 storage.attribute(.strokeWidth, at: index, effectiveRange: nil) as? Double ?? 0)
            }
            XCTAssertTrue(look(2).font != look(6).font || look(6).stroke < 0, "\(theme)")
            XCTAssertEqual(look(2).stroke, 0)
        }
    }

    func testATextFromDiskCannotBeUndone() {
        let view = editor("a")
        type("b", in: view)
        view.replaceTextFromDisk("**new**")
        XCTAssertEqual(view.undoManager?.canUndo, false)
        XCTAssertEqual(view.string, "**new**")
    }
}
