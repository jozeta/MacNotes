import XCTest
@testable import MacNotesCore

/// Text made to freeze the app or to fool another one. It can come from a web page, a file or another app.
@MainActor
final class HostileTextTests: XCTestCase {
    private func note(_ text: String) -> Note { Note(id: "a", text: text, created: .now, modified: .now) }

    private func fastest(_ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (1...3).map { _ in clock.measure(work) }.min() ?? .zero
    }

    /// Four times the text may take about four times as long, not sixteen.
    private func assertLinear(_ message: String, _ work: (Int) -> Void, line: UInt = #line) {
        let small = fastest { work(1) }, large = fastest { work(4) }
        XCTAssertLessThan(large, small * 9, message, line: line)
    }

    func testBlankLinesBeforeTheTitleAreSkippedFast() {
        let blank = note(String(repeating: "\n", count: 20_000) + "Title\nmore")
        XCTAssertEqual(blank.title, "Title")
        XCTAssertEqual(blank.excerpt, "more")
        XCTAssertLessThan(fastest { _ = blank.title }, .milliseconds(500) * slowness)
    }

    func testTheTitleIsNotLookedForInAMillionLines() {
        for line in ["\n", "- \n", " \r\n", "![](Images/a.png)\n"] {
            let short = note(String(repeating: line, count: 20_000)), long = note(String(repeating: line, count: 1_000_000))
            let some = fastest { _ = (short.title, short.excerpt) }, all = fastest { _ = (long.title, long.excerpt) }
            XCTAssertLessThan(all, some * 8 + .milliseconds(20), line.debugDescription)
        }
        XCTAssertEqual(note(String(repeating: "![](Images/a.png)\n", count: 1000)).title, "Image")
    }

    func testRemovingSymbolsFromALongLineIsLinear() {
        XCTAssertEqual(Note.plain("- [ ] **a** *b* `c` ![](Images/a.png)d"), "a b c d")
        let lines = [1, 4].map { String(repeating: "*a*b", count: 60_000 * $0) }
        assertLinear("plain") { _ = Note.plain(lines[$0 / 4]) }
    }

    func testATaskOnALongLineIsCut() throws {
        let task = try XCTUnwrap(note("- [ ] " + String(repeating: "word ", count: 100_000)).openTasks.first)
        XCTAssertTrue(task.text.hasPrefix("word word"))
        XCTAssertLessThan(task.text.count, 20_000)
    }

    /// A quote with an accent on it is one character in Swift, but a browser sees the quote.
    func testNoCharacterEscapesTheEscaping() {
        for mark in ["\u{301}", "\u{200D}", "\u{FE0F}", "\u{20DD}"] {
            let address = "https://a.example/\"\(mark) onmouseover=\"alert(1)"
            let html = RichText.html([RichLine(runs: [RichRun("<\(mark)b>&\(mark)", [], link: address)])])
            let start = "<div><a href=\"https://a.example/&quot;\(mark) onmouseover=&quot;alert(1)\">"
            let expected = start + "&lt;\(mark)b&gt;&amp;\(mark)</a></div>"
            XCTAssertTrue(Data(html.utf8).suffix(expected.utf8.count).elementsEqual(expected.utf8), html)
        }
        let html = RichText.html([RichLine(runs: [RichRun("a & \"b\" <c>", [])])])
        XCTAssertTrue(html.hasSuffix("<div>a &amp; &quot;b&quot; &lt;c&gt;</div>"))
    }

    func testALinkIsWrittenOnceForAllItsParts() {
        let address = "https://a.example/" + String(repeating: "a", count: 1000)
        let html = RichText.html(RichText.lines(markdown: "[**x**y*z*](\(address)) and [b](https://b.example)"))
        XCTAssertEqual(html.components(separatedBy: address).count - 1, 1)
        XCTAssertTrue(html.contains("\"><b>x</b>y<i>z</i></a> and <a href=\"https://b.example\">b</a>"), html)
    }

    /// Comparing such text by its meaning sorts all marks on a letter.
    func testTextIsComparedAsItIsWritten() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let marks = "a" + String(repeating: "\u{301}\u{316}", count: 200_000)
        let id = store.create(text: marks, color: .yellow, position: .desktop).id
        store.flush()
        // As the text view gives it.
        let same = NSString(string: marks) as String
        XCTAssertLessThan(fastest { store.setText(same, for: id) }, .milliseconds(500) * slowness)
        XCTAssertFalse(store.hasUnsavedChanges)
        store.setText("e\u{301}", for: id)
        store.flush()
        store.setText("\u{e9}", for: id)
        XCTAssertTrue(store.hasUnsavedChanges, "the letters look the same, but the file is another one")
    }

    func testLinksInAHugeNoteDoNotStopTheApp() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "Groceries\nmilk", color: .yellow, position: .desktop).id
        let near = store.create(text: "see [[groceries]]", color: .yellow, position: .desktop).id
        store.create(text: "List\n" + String(repeating: "[[a]]", count: 1_900_000), color: .yellow, position: .desktop)
        let many = store.create(text: "Many\n" + String(repeating: "[[Groceries]]", count: 12_000), color: .yellow, position: .desktop).id
        var linking: [String] = []
        XCTAssertLessThan(ContinuousClock().measure { linking = store.notesLinking(to: id).map(\.id) }, .seconds(3) * slowness)
        XCTAssertEqual(linking, [near, many])
        store.setText("Shopping list\nmilk", for: id)
        XCTAssertLessThan(ContinuousClock().measure { store.titleChanged(of: id, from: "Groceries") }, .seconds(3) * slowness)
        XCTAssertEqual(store.notes.first { $0.id == near }?.text, "see [[Shopping list]]")
        XCTAssertEqual(store.notes.first { $0.id == many }?.text, "Many\n" + String(repeating: "[[Shopping list]]", count: 12_000))
    }

    func testANewTitleDoesNotMakeANoteTooLargeToSave() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "A", color: .yellow, position: .desktop).id
        let text = "Many\n" + String(repeating: "[[A]]", count: 12_000)
        let many = store.create(text: text, color: .yellow, position: .desktop).id
        let title = String(repeating: "long ", count: 60).trimmingCharacters(in: .whitespaces)
        store.setText(title, for: id)
        store.titleChanged(of: id, from: "A")
        XCTAssertEqual(store.notes.first { $0.id == many }?.text.utf8.count, text.utf8.count)
    }

    /// Notes of other apps come last, and those without the title cost nothing.
    func testManyNotesDoNotKeepLinksFromFollowing() throws {
        let fixture = StoreFixture(self)
        for number in 0..<30 { try fixture.write(String(repeating: "[[Groceries]] ", count: 7000), "new-\(number)") }
        let store = try fixture.loadedStore()
        for _ in 0..<12 { store.create(text: String(repeating: "word [[other]] ", count: 60_000), color: .yellow, position: .desktop) }
        let id = store.create(text: "Shopping", color: .yellow, position: .desktop).id
        let long = String(repeating: "word ", count: 30_000)
        let own = store.create(text: long + "[[Groceries]]", color: .yellow, position: .desktop).id
        XCTAssertLessThan(ContinuousClock().measure { store.titleChanged(of: id, from: "Groceries") }, .seconds(4) * slowness)
        XCTAssertEqual(store.notes.first { $0.id == own }?.text.hasSuffix("[[Shopping]]"), true)
    }

    /// None of these is a link, so they can only be read through.
    func testTextThatAlmostHoldsLinksDoesNotStopTheApp() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "My plan", color: .yellow, position: .desktop).id
        for text in ["[[" + String(repeating: "*", count: 6000), "[[a" + String(repeating: "\u{301}\u{316}", count: 12_000)] {
            store.create(text: text, color: .yellow, position: .desktop)
        }
        let near = store.create(text: "[[*\n[[[[ MY PLAN ]]", color: .yellow, position: .desktop).id
        var linking: [String] = []
        XCTAssertLessThan(fastest { linking = store.notesLinking(to: id).map(\.id) }, .milliseconds(80) * slowness)
        XCTAssertEqual(linking, [near])
    }

    func testTitlesOfManyFilesAreReadInTime() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        first.create(text: "own", color: .yellow, position: .desktop)
        first.flush()
        for number in 0..<1500 { try fixture.write(String(repeating: "[[a]] *b* ", count: 1000), "0-\(number)") }
        let store = try fixture.loadedStore()
        let id = store.create(text: "Shopping", color: .yellow, position: .desktop).id
        var found: String?
        XCTAssertLessThan(ContinuousClock().measure { found = store.note(titled: "shopping")?.id }, .seconds(2) * slowness)
        XCTAssertEqual(found, id)
    }

    func testSearchingInEndlessAccentsDoesNotStopTheApp() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        store.create(text: "Räpa e" + String(repeating: "\u{301}\u{316}", count: 20_000) + " plan", color: .yellow, position: .desktop)
        XCTAssertLessThan(fastest { _ = store.notes(in: .all, matching: "nothing") }, .milliseconds(100) * slowness)
        XCTAssertEqual(store.notes(in: .all, matching: "rapa e plan").count, 1)
    }

    /// The symbols are only looked at where a word of the search is, and not for ever.
    func testSearchingBetweenSymbolsDoesNotStopTheApp() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        for text in ["*a* b ", "a\n", "a *b*\n", "**a **b ***c ", "[a](x "] {
            store.create(text: String(repeating: text, count: 1_000_000 / text.utf8.count), color: .yellow, position: .desktop)
        }
        for number in 0..<1000 {
            store.create(text: String(repeating: "\(number) some **bold** words\n", count: 50), color: .yellow, position: .desktop)
        }
        for query in ["a nothing", "bold nothing", "nothing at all", "nothing"] {
            let time = fastest { XCTAssertEqual(store.notes(in: .all, matching: query).count, 0) }
            XCTAssertLessThan(time, .seconds(2) * slowness, query)
        }
    }

    /// Otherwise a click on the link would make a second note.
    func testANoteBehindManyLongFilesIsStillFound() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        first.create(text: "own", color: .yellow, position: .desktop)
        first.flush()
        for number in 0..<250 { try fixture.write(String(repeating: "word ", count: 2000), "0-\(number)") }
        for number in 0..<20 { try fixture.write(String(repeating: " ", count: 200_000), "0-blank-\(number)") }
        try fixture.write("\n\n## Shopping\nmilk", "z")
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.note(titled: "shopping")?.id, "z")
        XCTAssertNil(store.note(titled: "milk"))
    }

    func testAllThatIsReadForATitleCounts() {
        let blank = Note(id: "a", text: String(repeating: " ", count: 200_000), created: .now, modified: .now)
        XCTAssertGreaterThanOrEqual(blank.readTitle().length, 100_000)
        let long = Note(id: "a", text: String(repeating: "a", count: 50_000) + "\nb", created: .now, modified: .now)
        XCTAssertGreaterThanOrEqual(long.readTitle().length, 50_000)
        XCTAssertLessThan(Note(id: "a", text: "title\nmore text", created: .now, modified: .now).readTitle().length, 10)
    }

    func testMarksThatAreNotAccentsAreLimitedToo() {
        XCTAssertEqual(("e" + String(repeating: "\u{302E}", count: 90)).withoutEndlessMarks.unicodeScalars.count, 51)
        let word = "ไม่เป็นไร שָׁלוֹם é"
        XCTAssertEqual(Array(word.withoutEndlessMarks.unicodeScalars), Array(word.unicodeScalars))
    }

    /// A title has at most 400 letters, but one letter can have any number of accents.
    func testTitlesWithEndlessAccentsAreComparedInTime() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        first.create(text: "own", color: .yellow, position: .desktop)
        first.flush()
        let marks = String(repeating: "\u{301}\u{316}", count: 24_000)
        for number in 0..<20 { try fixture.write("s" + marks, "0-\(number)") }
        let store = try fixture.loadedStore()
        let id = store.create(text: "Shopping", color: .yellow, position: .desktop).id
        store.create(text: "[[s" + marks + "]]", color: .yellow, position: .desktop)
        XCTAssertLessThan(fastest { _ = store.notesLinking(to: id) }, .milliseconds(700) * slowness)
    }

    func testSymbolsThatEndFarAwayAreReadInTime() {
        let units = [("", "***a ***b*** ", "c*"), ("", "___a ___b___ ", "c_"), ("___a", "b_ ___a__a_", ""), ("", "b_[___b_", "")]
        for (start, unit, end) in units {
            let texts = [1: 600, 4: 2400].mapValues { start + String(repeating: unit, count: $0) + end }
            assertLinear(unit) { _ = MarkdownStyler.spans(in: texts[$0] ?? "") }
        }
        // Every start looks past the same long run.
        let run = String(repeating: "*", count: 100_000) + " c*", starts = String(repeating: "***a ***b*** ", count: 300)
        let alone = fastest { _ = MarkdownStyler.spans(in: run) }, all = fastest { _ = MarkdownStyler.spans(in: starts + run) }
        XCTAssertLessThan(all, alone * 40)
    }
}
