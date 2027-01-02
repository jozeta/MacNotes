import XCTest
@testable import MacNotesCore

/// Texts mark the selection: "a|b" is a cursor, "a|b|c" a selection of "b".
final class MarkdownEditingTests: XCTestCase {
    private func parse(_ marked: String) -> (text: String, selection: NSRange) {
        let parts = marked.components(separatedBy: "|")
        let start = (parts[0] as NSString).length
        return (parts.joined(), NSRange(location: start, length: parts.count == 3 ? (parts[1] as NSString).length : 0))
    }

    private func apply(_ edit: TextEdit?, to text: String) -> String? {
        guard let edit else { return nil }
        let result = NSMutableString(string: text)
        result.replaceCharacters(in: edit.range, with: edit.replacement)
        if edit.selection.length > 0 { result.insert("|", at: NSMaxRange(edit.selection)) }
        result.insert("|", at: edit.selection.location)
        return result as String
    }

    private func newline(_ marked: String) -> String? {
        let (text, selection) = parse(marked)
        return apply(MarkdownEditing.newline(in: text, selection: selection), to: text)
    }

    private func wrap(_ marked: String, _ symbol: String) -> String? {
        let (text, selection) = parse(marked)
        return apply(MarkdownEditing.toggleWrap(in: text, selection: selection, with: symbol), to: text)
    }

    private func toggle(_ marked: String, at location: Int) -> String? {
        let (text, selection) = parse(marked)
        return apply(MarkdownEditing.toggleCheckbox(in: text, at: location, selection: selection), to: text)
    }

    private func lines(_ marked: String, _ style: LineStyle) -> String? {
        let (text, selection) = parse(marked)
        return apply(MarkdownEditing.toggleLines(in: text, selection: selection, style: style), to: text)
    }

    func testLineStylesReplaceEachOther() {
        for (before, style, after) in [
            ("a|b", LineStyle.heading(1), "# a|b"), ("# a|b", .heading(2), "## a|b"), ("## a|b", .heading(2), "a|b"),
            ("## a|b", .plain, "a|b"), ("- [x] a|b", .bullet, "- a|b"), ("- a|b", .checkbox, "- [ ] a|b"),
            ("- [x] a|b", .checkbox, "a|b"), ("  - a|b", .numbered, "  1. a|b"), ("|", .checkbox, "- [ ] |"),
            ("#| a", .bullet, "- |a"), ("x\na|\ny", .bullet, "x\n- a|\ny"),
        ] { XCTAssertEqual(lines(before, style), after, before) }
    }

    func testLineStylesOnSeveralLines() {
        XCTAssertEqual(lines("|a\n\n# b\nc|\nd", .numbered), "|1. a\n\n2. b\n3. c|\nd")
        XCTAssertEqual(lines("a|a\r\n- [x] b|b", .checkbox), "|- [ ] aa\r\n- [x] bb|", "a tick is kept")
        XCTAssertEqual(lines("|- a\n- b\n|c", .bullet), "|a\nb|\nc")
        XCTAssertEqual(lines("|👩‍👧 å\nb|", .bullet), "|- 👩‍👧 å\n- b|")
    }

    func testLinks() {
        func link(_ marked: String) -> String? {
            let (text, selection) = parse(marked)
            return apply(MarkdownEditing.link(in: text, selection: selection), to: text)
        }
        XCTAssertEqual(link("see |this| now"), "see [this](|https://|) now")
        XCTAssertEqual(link("see |https://example.com| now"), "see [|link|](https://example.com) now")
        XCTAssertEqual(link("a |b"), "a [|link|](https://)b")
    }

    func testToggleCheckboxKeepsTheSelection() {
        XCTAssertEqual(toggle("x|y\n- [ ] a", at: 5), "x|y\n- [x] a")
        XCTAssertEqual(toggle("x|y\n  - [X] a", at: 12), "x|y\n  - [ ] a")
    }

    func testToggleNeedsACheckboxOnThatLine() {
        XCTAssertNil(toggle("a|\n- [ ] b", at: 0))
        XCTAssertNil(toggle("- a|", at: 1))
        XCTAssertNil(toggle("|", at: 0))
        XCTAssertNil(toggle("|", at: 9))
    }

    func testReturnContinuesAList() {
        XCTAssertEqual(newline("- a|"), "- a\n- |")
        XCTAssertEqual(newline("  * a|\nb"), "  * a\n  * |\nb")
        XCTAssertEqual(newline("9. a|"), "9. a\n10. |")
        XCTAssertEqual(newline("- [x] a|"), "- [x] a\n- [ ] |")
    }

    func testReturnInTheMiddleSplitsTheItem() {
        XCTAssertEqual(newline("- a|b"), "- a\n- |b")
        XCTAssertEqual(newline("- a|bc|d"), "- a\n- |d")
    }

    func testReturnOnAnEmptyItemEndsTheList() {
        XCTAssertEqual(newline("- a\n- |"), "- a\n|")
        XCTAssertEqual(newline("- [ ] |\nb"), "|\nb")
        XCTAssertEqual(newline("  1. |"), "|")
    }

    func testReturnElsewhereIsOrdinary() {
        for text in ["a|", "|- a", "-| a", "- [ |] a", "|", "- a\n|"] { XCTAssertNil(newline(text), text) }
    }

    func testWrapAndUnwrap() {
        XCTAssertEqual(wrap("a |word| b", "**"), "a **|word|** b")
        XCTAssertEqual(wrap("a **|word|** b", "**"), "a |word| b")
        XCTAssertEqual(wrap("a |**word**| b", "**"), "a |word| b")
    }

    func testWrapWithoutASelection() {
        XCTAssertEqual(wrap("a |", "**"), "a **|**")
        XCTAssertEqual(wrap("a **|**", "**"), "a |")
    }

    func testItalicAndBoldAreKeptApart() {
        XCTAssertEqual(wrap("**|word|**", "*"), "***|word|***")
        XCTAssertEqual(wrap("***|word|***", "*"), "**|word|**")
        XCTAssertEqual(wrap("*|word|*", "**"), "***|word|***")
    }

    func testSpacesStayOutsideTheSymbols() {
        XCTAssertEqual(wrap("a| word |b", "**"), "a **|word|** b")
    }

    func testSeveralLinesAreWrappedOneByOne() {
        XCTAssertEqual(wrap("|- a\n\n- [ ] b|", "**"), "- **|a**\n\n- [ ] **b|**")
        XCTAssertEqual(wrap("|- **a**\n- **b**|", "**"), "- |a\n- b|")
    }

    func testItalicAndBoldOnASelectionWithItsSymbols() {
        XCTAssertEqual(wrap("|**word**|", "*"), "*|**word**|*")
        XCTAssertEqual(wrap("|***word***|", "*"), "|**word**|")
        XCTAssertEqual(wrap("|***word***|", "**"), "|*word*|")
        XCTAssertEqual(wrap("|*word*|", "**"), "**|*word*|**")
        XCTAssertEqual(wrap("**|*word*|**", "*"), "*|*word*|*")
        XCTAssertEqual(wrap("|**word**|", "**"), "|word|")
    }

    /// The same command again takes the style away from all of it.
    func testAStyleThatOnlyAPartHasGoesAroundAllOfIt() {
        for (before, symbol, after, again) in [
            ("|**a**\nb|", "**", "|**a**\n**b|**", "|a\nb|"),
            ("|a\n**b**|", "**", "**|a**\n**b**|", "|a\nb|"),
            ("|Hello **world** you|", "**", "**|Hello world you|**", "|Hello world you|"),
            ("Hello **wo|rld** you|", "**", "Hello **|world you|**", "Hello |world you|"),
            ("|a *b* c|", "*", "*|a b c|*", "|a b c|"),
            ("|a _b_ c|", "*", "*|a b c|*", "|a b c|"),
            ("|*a* b *c*|", "*", "*|a b c|*", "|a b c|"),
            ("|**a** b **c**|", "**", "**|a b c|**", "|a b c|"),
            ("|~~a~~\nb|", "~~", "|~~a~~\n~~b|~~", "|a\nb|"),
            ("|a `b` c|", "`", "`|a b c|`", "|a b c|"),
            ("|==a== b|", "==", "==|a b|==", "|a b|"),
            ("**a**|b|", "**", "**|ab|**", "|ab|"),
            ("|*a* b|", "**", "**|*a* b|**", "|*a* b|"),
            ("|**a** b|", "*", "*|**a** b|*", "|**a** b|"),
            ("|- **a**\n- [ ] b 😀\n\nc|", "**", "- |**a**\n- [ ] **b 😀**\n\n**c|**", "- |a\n- [ ] b 😀\n\nc|"),
        ] {
            XCTAssertEqual(wrap(before, symbol), after, before)
            XCTAssertEqual(wrap(after, symbol), again, after)
        }
    }

    func testAStyleIsTakenFromAllThatTheSelectionTouches() {
        XCTAssertEqual(wrap("**one |two| three**", "**"), "one |two| three")
        XCTAssertEqual(wrap("**|one** and **two|**", "**"), "**|one and two|**")
        XCTAssertEqual(wrap("|**a** *b*|", "*"), "*|**a** b|*")
        XCTAssertEqual(wrap("|__a__|", "**"), "|a|")
        XCTAssertEqual(wrap("|***a* b**|", "**"), "|*a* b|")
        XCTAssertEqual(wrap("|***a* b**|", "*"), "*|**a b**|*")
        XCTAssertEqual(wrap("[|**a**|](https://e.org)", "**"), "[|a|](https://e.org)")
    }

    func testSymbolsThatAreNoStyleStay() {
        XCTAssertEqual(wrap("|2 * 3|", "**"), "**|2 * 3|**")
        XCTAssertEqual(wrap("|a*b|", "*"), "*|a*b|*")
        XCTAssertEqual(wrap("*|a*b|*", "*"), "|a*b|")
    }

    func testStylingALongTextIsQuick() {
        let start = Date()
        for text in [String(repeating: "- **a** b\n", count: 20_000), String(repeating: "**a** b ", count: 20_000)] {
            _ = MarkdownEditing.toggleWrap(in: text, selection: NSRange(location: 0, length: text.utf16.count), with: "**")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3 * Double(slowness))
    }

    func testALinkStaysOnItsLine() {
        func link(_ marked: String) -> String? {
            let (text, selection) = parse(marked)
            return apply(MarkdownEditing.link(in: text, selection: selection), to: text)
        }
        XCTAssertEqual(link("|https://e.org/a_(b)|"), "[|link|](https://e.org/a_(b))")
        XCTAssertEqual(link("|https://e.org/a(b|"), "[|link|](https://e.org/a%28b)")
        XCTAssertEqual(link("|- Milk shop\n|next"), "- [Milk shop](|https://|)\nnext")
        XCTAssertEqual(link("|one\ntwo|"), "[one](|https://|)\ntwo")
        XCTAssertEqual(link("a|  |b"), "a[|link|](https://)  b")
    }

    func testAHeadingHasNoIndentation() {
        XCTAssertEqual(lines("  - Mi|lk", .heading(1)), "# Mi|lk")
        XCTAssertEqual(lines("|  a\n\t- b|", .heading(2)), "|## a\n## b|")
    }
}
