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

    func testCheckboxesAreFoundWhereTheyAreDrawn() {
        let lines = [
            "- [ ] a", "  * [x] b", "\t+ [X] c", "- [ ]", "- [ ]d", "-[ ] e", "\\- [ ] f", "1. [ ] g", "# - [ ] h", "`- [ ] i`",
            "- [y] j", "å 😀 - [ ] k", "- [", "-", "", "- [ ] å 😀 **l**", "- - [ ] m",
        ]
        for separator in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}", "\u{85}"] {
            let text = lines.joined(separator: separator), note = note(text)
            let boxes = MarkdownStyler.spans(in: text).compactMap { span -> (Int, Bool)? in
                if case .checkbox(let done) = span.kind { (span.range.location, done) } else { nil }
            }
            XCTAssertEqual(boxes.count, 5)
            XCTAssertEqual(note.progress?.total, boxes.count)
            XCTAssertEqual(note.progress?.done, boxes.filter(\.1).count)
            XCTAssertEqual(note.openTasks.map(\.location), boxes.filter { !$0.1 }.map(\.0))
            XCTAssertEqual(note.openTasks.map(\.text), ["a", "", "å 😀 l"])
        }
    }

    /// They are read every time a note changes. Compared with styling the text, not with the clock.
    func testAVeryLongNoteIsReadFast() {
        let long = note("Title\n" + String(repeating: "- [x] some **bold** words, and *more* of them\n", count: 20_000))
        let clock = ContinuousClock()
        let styling = clock.measure { _ = MarkdownStyler.spans(in: long.text) }
        func fastest(_ read: () -> Void) -> Duration { (1...5).map { _ in clock.measure(read) }.min() ?? styling }
        XCTAssertLessThan(fastest { _ = long.progress } * 5, styling)
        XCTAssertLessThan(fastest { _ = long.openTasks } * 5, styling)
        XCTAssertLessThan(fastest { _ = long.title } * 50, styling)
    }
}
