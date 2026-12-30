import XCTest
@testable import MacNotesCore

final class NoteTests: XCTestCase {
    private func note(_ text: String) -> Note {
        Note(id: "a", text: text, created: .distantPast, modified: .distantPast)
    }

    func testTitleProgressAndExcerptOfAToDoList() {
        let list = note("# Saturday\n- [x] Coffee\n- [ ] Garage")
        XCTAssertEqual(list.title, "Saturday")
        XCTAssertEqual(list.progress?.done, 1)
        XCTAssertEqual(list.progress?.total, 2)
        XCTAssertEqual(list.excerpt, "Coffee Garage")
    }

    func testTitleSkipsBlankLines() {
        XCTAssertEqual(note("\n  \nCall the garage").title, "Call the garage")
    }

    func testEmptyNoteHasAPlaceholderTitle() {
        XCTAssertEqual(note("").title, "New note")
        XCTAssertEqual(note(" \n\t").title, "New note")
    }

    func testNoProgressWithoutCheckboxes() {
        XCTAssertNil(note("- a\n- b").progress)
    }

    func testANewNoteIsOnTheDesktopWithTheStandardStyle() {
        XCTAssertEqual(note("a").state, .onScreen)
        XCTAssertEqual(note("a").position, .desktop)
        XCTAssertEqual(note("a").style, .standard)
    }
}

extension NoteTests {
    func testTitleAndExcerptLeaveOutInlineSymbols() {
        let styled = Note(
            id: "a", text: "**Call** the `garage`, [map](https://a.se)\n1. ~~Buy~~ *milk*", created: .distantPast, modified: .distantPast)
        XCTAssertEqual(styled.title, "Call the garage, map")
        XCTAssertEqual(styled.excerpt, "Buy milk")
    }

    func testTitleKeepsSymbolsThatAreNotMarkdown() {
        let plain = Note(id: "a", text: "2 * 3 * 4 snake_case_name", created: .distantPast, modified: .distantPast)
        XCTAssertEqual(plain.title, "2 * 3 * 4 snake_case_name")
    }
}
