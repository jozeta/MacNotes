import XCTest
@testable import MacNotesCore

@MainActor
final class NoteLinksTests: XCTestCase {
    private func links(_ text: String) -> [String] {
        MarkdownStyler.spans(in: text).compactMap { if case .noteLink(let title) = $0.kind { title } else { nil } }
    }

    func testWhatIsALink() {
        XCTAssertEqual(links("see [[Shopping list]] and [[Räpa 😀]]"), ["Shopping list", "Räpa 😀"])
        XCTAssertEqual(links("**[[a]]**"), ["a"])
        for text in ["[[]]", "[[ ]]", "[[a]", "[a]]", "`[[a]]`", "\\[[a]]", "[[a", "[[a\nb]]", "[[a[b]]"] {
            XCTAssertEqual(links(text), [], text)
        }
        XCTAssertEqual(links("[a](https://a.se) [[b]]"), ["b"])
    }

    func testTheBracketsAreSymbols() {
        let spans = MarkdownStyler.spans(in: "a [[bc]]")
        XCTAssertEqual(spans.filter { $0.kind == .symbol }.map(\.range), [NSRange(location: 2, length: 2), NSRange(location: 6, length: 2)])
        XCTAssertEqual(Note(id: "a", text: "[[bc]] d", created: .now, modified: .now).title, "bc d")
    }

    func testManyOpenBracketsAreFast() {
        let clock = ContinuousClock()
        XCTAssertLessThan(clock.measure { _ = links(String(repeating: "[[a ", count: 50_000)) }, .seconds(5) * slowness)
    }

    private func store(_ texts: [String]) throws -> (NoteStore, [String]) {
        let store = try StoreFixture(self).loadedStore()
        return (store, texts.map { store.create(text: $0, color: .yellow, position: .desktop).id })
    }

    func testFindingNotes() throws {
        let (store, ids) = try store(["# Shopping\nmilk", "see [[shopping]]", "", "Shopping"])
        store.trash(ids[3])
        XCTAssertEqual(store.note(titled: " SHOPPING ")?.id, ids[0])
        XCTAssertNil(store.note(titled: "New note"), "only a placeholder")
        XCTAssertNil(store.note(titled: "milk"))
        XCTAssertEqual(store.notesLinking(to: ids[0]).map(\.id), [ids[1]])
        XCTAssertEqual(store.notesLinking(to: ids[2]).map(\.id), [])
    }

    /// Its title reads the same, but it is not the note that is meant.
    func testANoteThatIsOnlyALinkIsNotFound() throws {
        let (store, ids) = try store(["- [[Shopping]]", "Shopping", "[[1. Food]]"])
        XCTAssertEqual(store.note(titled: "Shopping")?.id, ids[1])
        XCTAssertEqual(store.notesLinking(to: ids[1]).map(\.id), [ids[0]])
        XCTAssertNil(store.note(titled: "1. Food"))
        let food = store.create(text: "1. Food", color: .yellow, position: .desktop)
        XCTAssertEqual(store.note(titled: "1. Food")?.id, food.id, "a link that made a note must find it again")
    }

    func testLinksFollowAChangedTitle() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let ids = ["Shopping", "see [[shopping]] and `[[Shopping]]` 😀 [[Shopping]]", "[[Other]]"]
            .map { store.create(text: $0, color: .yellow, position: .desktop).id }
        let modified = store.notes[1].modified
        fixture.now += 60
        store.setText("Food", for: ids[0])
        store.titleChanged(of: ids[0], from: "Shopping")
        XCTAssertEqual(store.notes[1].text, "see [[Food]] and `[[Shopping]]` 😀 [[Food]]")
        XCTAssertEqual(store.notes[1].modified, modified, "it stays where it is in the library")
        XCTAssertEqual(store.notes[2].text, "[[Other]]")
        store.flush()
        XCTAssertFalse(store.hasUnsavedChanges)
    }

    func testLinksStayWhenTheyWouldBeWrong() throws {
        let (store, ids) = try store(["Shopping", "[[Shopping]]", "Shopping"])
        store.setText("Food", for: ids[0])
        store.titleChanged(of: ids[0], from: "Shopping")
        XCTAssertEqual(store.notes[1].text, "[[Shopping]]", "another note has that title")
        store.trash(ids[2])
        for text in ["", "a ] b"] {
            store.setText(text, for: ids[0])
            store.titleChanged(of: ids[0], from: "Shopping")
            XCTAssertEqual(store.notes[1].text, "[[Shopping]]")
        }
    }

    func testANoteThatLinksToItselfFollowsToo() throws {
        let (store, ids) = try store(["Food\nsee [[Shopping]]"])
        store.titleChanged(of: ids[0], from: "Shopping")
        XCTAssertEqual(store.notes[0].text, "Food\nsee [[Food]]")
    }

    /// A link in a title is a part of that title, which changes with it.
    func testLinksFollowATitleThatHoldsALink() throws {
        let (store, ids) = try store(
            ["Shopping", "Plan for [[Shopping]]\nx", "see [[Plan for Shopping]]", "[[Shopping]]", "[[shopping]] now"])
        store.setText("Food", for: ids[0])
        store.titleChanged(of: ids[0], from: "Shopping")
        XCTAssertEqual(store.notes.map(\.text), ["Food", "Plan for [[Food]]\nx", "see [[Plan for Food]]", "[[Food]]", "[[Food]] now"])
        XCTAssertEqual(store.notesLinking(to: ids[1]).map(\.id), [ids[2]])
    }

    func testTitlesThatLinkToEachOtherDoNotChangeForEver() throws {
        let (store, ids) = try store(["One", "Two [[One]]", "Three [[Two One]]", "see [[Three Two One]]"])
        store.setText("Zero [[Three Two One]]", for: ids[0])
        store.titleChanged(of: ids[0], from: "One")
        XCTAssertEqual(store.notes[1].text, "Two [[Zero Three Two One]]")
        XCTAssertEqual(store.notes[2].text, "Three [[Two Zero Three Two One]]")
        XCTAssertEqual(store.notes[3].text, "see [[Three Two Zero Three Two One]]")
        XCTAssertEqual(store.notes[0].text, "Zero [[Three Two Zero Three Two One]]", "changed once more, and then left")
    }

    /// Each title needs a look at all notes.
    func testOnlySoManyTitlesInAChainAreFollowed() throws {
        let titles = (0..<50).map { String(repeating: "x ", count: $0) + "end" }
        let (store, ids) = try store(titles.indices.map { $0 == 0 ? "end" : "x [[\(titles[$0 - 1])]]" })
        store.setText("stop", for: ids[0])
        store.titleChanged(of: ids[0], from: "end")
        XCTAssertEqual(store.notes[10].text, "x [[" + String(repeating: "x ", count: 9) + "stop]]")
        XCTAssertEqual(store.notes[11].text, "x [[" + titles[10] + "]]")
    }

    func testLinksWithSymbolsInTheTitleAreFound() throws {
        let (store, ids) = try store(["My **big** plan", "see [[My **big** plan]]"])
        XCTAssertEqual(store.notesLinking(to: ids[0]).map(\.id), [ids[1]])
        store.setText("My plan", for: ids[0])
        store.titleChanged(of: ids[0], from: "My big plan")
        XCTAssertEqual(store.notes[1].text, "see [[My plan]]")
    }

    func testOnlyTheWholeFirstLineIsPlainlyATitle() {
        func isTitle(_ text: String) -> Bool {
            Note(id: "a", text: text, created: .now, modified: .now).plainlyHasTitle("Café")
        }
        XCTAssertTrue(isTitle("\n  # CAFE\u{301}\nmore"))
        XCTAssertTrue(isTitle("**café**"))
        XCTAssertFalse(isTitle("Café au lait"))
        XCTAssertFalse(isTitle("more\nCafé"))
        XCTAssertFalse(isTitle(""))
        XCTAssertFalse(isTitle("Café" + String(repeating: " ", count: 2500) + "other"))
        XCTAssertTrue(isTitle("Café\n" + String(repeating: " ", count: 2500) + "other"))
    }

    func testLinksWithManySpacesOrAccentsAreFound() throws {
        let marks = "s" + String(repeating: "\u{301}", count: 390), spaces = String(repeating: " ", count: 90)
        let (store, ids) = try store(["Plan", "[[Plan\(spaces)]]", marks, "[[\(marks)]]"])
        XCTAssertEqual(store.notesLinking(to: ids[0]).map(\.id), [ids[1]])
        XCTAssertEqual(store.note(titled: marks)?.id, ids[2])
        XCTAssertEqual(store.notesLinking(to: ids[2]).map(\.id), [ids[3]])
    }

    func testLookingForPlainTitlesIsQuickForAnyText() {
        let marks = String(repeating: "\u{301}\u{316}", count: 499)
        let notes = ["A" + marks, String(repeating: "A" + marks.unicodeScalars.prefix(50).map(String.init).joined(), count: 9)]
            .map { Note(id: "a", text: $0, created: .now, modified: .now) }
        for note in notes {
            let time = ContinuousClock().measure { for _ in 0..<2000 { _ = note.plainlyHasTitle("A plan") } }
            XCTAssertLessThan(time, .seconds(1) * slowness)
        }
    }

    func testAccentsOnBothSidesOfASymbolAreReadTheSameWay() throws {
        let marks = String(repeating: "\u{301}", count: 40), title = "s\(marks)`\(marks)`"
        let (store, ids) = try store([title])
        XCTAssertEqual(store.note(titled: title)?.id, ids[0])
    }
}
