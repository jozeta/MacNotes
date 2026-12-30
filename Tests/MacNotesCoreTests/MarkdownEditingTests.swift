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
}
