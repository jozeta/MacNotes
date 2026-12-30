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

    func testANewNoteIsOnTheDesktopInYellow() {
        XCTAssertEqual(note("a").state, .onScreen)
        XCTAssertEqual(note("a").position, .desktop)
        XCTAssertEqual(note("a").color, .yellow)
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

    /// Compared with reading the whole line, not with the clock: some computers are slow.
    func testTheTitleOfAVeryLongLineIsFast() {
        let line = String(repeating: "**a** ", count: 100_000), clock = ContinuousClock()
        let note = Note(id: "a", text: line, created: .now, modified: .now)
        let whole = clock.measure { _ = Note.plain(line) }
        // The fastest, as the computer may be busy with something else for a moment.
        let title = (1...5).map { _ in clock.measure { _ = note.title } }.min() ?? whole
        XCTAssertTrue(note.title.hasPrefix("a a a"))
        XCTAssertLessThan(note.title.count, 500)
        XCTAssertLessThan(title * 3, whole)
    }

    func testTheTitleOfALongLinkOrBoldLineHasNoSymbols() {
        func title(_ text: String) -> String { Note(id: "a", text: text, created: .now, modified: .now).title }
        XCTAssertEqual(title("[Quarterly report](https://example.com/?token=\(String(repeating: "x", count: 3000)))"), "Quarterly report")
        XCTAssertEqual(title("**\(String(repeating: "x", count: 900))**"), String(repeating: "x", count: 400))
    }
}
