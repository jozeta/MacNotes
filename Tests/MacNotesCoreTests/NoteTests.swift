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

    func testANewNoteIsOnScreenOnTopWithTheStandardStyle() {
        XCTAssertEqual(note("a").state, .onScreen)
        XCTAssertEqual(note("a").position, .onTop)
        XCTAssertEqual(note("a").style, .standard)
    }
}
