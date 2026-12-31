import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// The system needs far more time for twice as many lines, so a file of 10 MB would stop the app at every start.
@MainActor
final class LongNoteTests: ExtrasTestCase {
    private static let kinds = ["\n", "*a*b", "- [ ] a\n", "[[a]]\n", "word ", "`a` ", "a\u{301}\u{316}\u{301}\u{316}"]

    private func assertFast(_ kinds: ArraySlice<String>) throws {
        for kind in kinds {
            let text = String(repeating: kind, count: 9_000_000 / kind.utf8.count)
            let view = NoteTextView(size: CGSize(width: 260, height: 240))
            view.fill(NSSize(width: 260, height: 240))
            let time = ContinuousClock().measure {
                view.replaceTextFromDisk(text)
                _ = (view.textHeight, view.checkboxes, view.shows(text))
            }
            XCTAssertLessThan(time, .seconds(5) * slowness, kind.debugDescription)
            XCTAssertTrue(view.isCut)
            XCTAssertTrue(text.utf16.starts(with: view.string.utf16))
        }
    }

    func testAHugeNoteDoesNotStopTheApp() throws { try assertFast(Self.kinds[..<3]) }
    func testAHugeNoteOfAnotherKindDoesNotStopTheApp() throws { try assertFast(Self.kinds[3...]) }

    func testOrdinaryLongTextIsShownWhole() {
        for text in [String(repeating: "Some ordinary words here.\n", count: 7000), String(repeating: "\n", count: 9_999), "", "a"] {
            let view = NoteTextView(size: CGSize(width: 260, height: 240))
            view.replaceTextFromDisk(text)
            XCTAssertFalse(view.isCut)
            XCTAssertEqual(view.length, text.utf16.count)
        }
    }

    func testTextIsCutBetweenLinesAndNeverInACharacter() {
        let lines = LongText.shown("ab\n" + String(repeating: "Some ordinary words here.\n", count: 20_000))
        XCTAssertEqual(lines?.hasSuffix("here.\n"), true)
        let faces = LongText.shown("a" + String(repeating: "😀", count: 200_000))
        XCTAssertEqual(faces?.last, "😀")
    }

    /// What is shown must never be saved as if it were all of the text.
    func testANoteThatIsNotShownWholeIsNeverChanged() throws {
        let text = "- [ ] first\n" + String(repeating: "word\n", count: 30_000)
        let note = try note(text), view = try editor(note)
        XCTAssertTrue(view.isCut)
        XCTAssertFalse(view.isEditable)
        XCTAssertTrue(note.content.hasProblem, "the user is told")
        view.toggleCheckbox(at: 0)
        view.apply(TextEdit(range: NSRange(location: 0, length: 1), replacement: "x", selection: NSRange(location: 0, length: 0)))
        view.didChangeText()
        view.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        note.toggleLock()
        note.toggleLock()
        XCTAssertFalse(view.isEditable)
        view.finishComposing()
        controller.saveNow()
        XCTAssertTrue(saved(note).text.isWritten(like: text))
        controller.setText("short", for: note.id)
        controller.changed()
        XCTAssertFalse(view.isCut)
        XCTAssertTrue(view.isEditable)
        XCTAssertFalse(note.content.hasProblem)
        XCTAssertEqual(view.string, "short")
    }

    func testCopyingAsMarkdownTakesTheWholeText() throws {
        let text = String(repeating: "word\n", count: 30_000), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try note(text).writeMarkdown(to: board)
        XCTAssertEqual(board.string(forType: .string)?.utf16.count, text.utf16.count)
    }

    func testANoteDoesNotGrowBeyondWhatCanBeShown() throws {
        let note = try note("a"), view = try editor(note)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(String(repeating: "word\n", count: 30_000), forType: .string)
        view.insert(from: board)
        XCTAssertEqual(view.string, "a", "refused as a whole")
        XCTAssertTrue(note.content.hasProblem)
        XCTAssertEqual(saved(note).text, "a")
        view.insertText("b", replacementRange: NSRange(location: 1, length: 0))
        XCTAssertEqual(view.string, "ab")
        XCTAssertEqual(saved(note).text, "ab")
    }

    // MARK: Notes from other apps

    private func send(_ text: String) -> String? {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        var problem = NSString()
        controller.newNoteFromSelection(board, userData: "", error: &problem)
        return problem.length > 0 ? problem as String : nil
    }

    func testTheServiceTakesNoEndlessText() {
        XCTAssertNil(send("a"))
        XCTAssertNotNil(send(String(repeating: "a", count: 250_001)))
        XCTAssertEqual(controller.store.notes.map(\.text), ["a"])
    }

    func testTheServiceCannotFillTheScreen() {
        var limit = ServiceLimit()
        for second in 0..<10 { XCTAssertNil(limit.refusal(at: Double(second))) }
        XCTAssertNotNil(limit.refusal(at: 10))
        XCTAssertNotNil(limit.refusal(at: 59))
        XCTAssertNil(limit.refusal(at: 60.5))
        XCTAssertNotNil(limit.refusal(at: 60.6))
    }

    func testShortcutsTakeNoEndlessText() async throws {
        let long = String(repeating: "a", count: 250_001), id = try note("a").id
        for action in [{ _ = try await NoteActions.newNote(long, in: self.controller) }, {
            try await NoteActions.add(long, to: id, in: self.controller)
        }] as [() async throws -> Void] {
            do {
                try await action()
                XCTFail("not refused")
            } catch NoteActions.Problem.tooLong {}
        }
        XCTAssertEqual(controller.store.notes.map(\.text), ["a"])
    }

    func testWindowsLineEndingsCountOnce() {
        XCTAssertNil(LongText.shown(String(repeating: "ab\r\n", count: 9_999)))
        let cut = LongText.shown(String(repeating: "ab\r\n", count: 12_000))
        XCTAssertEqual(cut?.utf16.count, 40_000)
        XCTAssertEqual(LongText.shown(String(repeating: "\r\n", count: 12_000))?.utf16.count, 20_000)
    }

    /// Otherwise the note could not be changed any more.
    func testNothingInTheAppMakesANoteTooLongToChange() async throws {
        let full = String(repeating: "word\n", count: 9_990), id = try note(full).id
        do {
            try await NoteActions.add(String(repeating: "more\n", count: 20), to: id, in: controller)
            XCTFail("not refused")
        } catch NoteActions.Problem.tooLong {}
        XCTAssertEqual(controller.store.notes.first?.text, full)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(String(repeating: "word\n", count: 10_001), forType: .string)
        XCTAssertThrowsError(try AppController.text(from: board))
    }

    func testComposedCharactersCannotPassTheLimit() throws {
        let view = NoteTextView(size: CGSize(width: 260, height: 240)), none = NSRange(location: NSNotFound, length: 0)
        view.replaceTextFromDisk(String(repeating: "a", count: 249_999))
        view.setSelectedRange(NSRange(location: view.length, length: 0))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        view.setMarkedText("かんじの", selectedRange: NSRange(location: 4, length: 0), replacementRange: none)
        view.insertText("かんじの", replacementRange: none)
        XCTAssertLessThanOrEqual(view.length, 250_000)
    }

    func testAFoldedLongNoteShowsOnlyItsStrip() throws {
        let note = try note(String(repeating: "word\n", count: 30_000)) { $0.isFolded = true }
        XCTAssertTrue(note.content.isFolded)
        XCTAssertFalse(note.content.hasProblem)
        controller.change(note.id) { $0.isFolded = false }
        XCTAssertTrue(note.content.hasProblem)
    }

    func testALongLineAfterATitleIsShown() {
        XCTAssertEqual(LongText.shown("Title\n" + String(repeating: "a", count: 300_000))?.utf16.count, 250_000)
        let lines = String(repeating: "a", count: 249_000) + "\n" + String(repeating: "b", count: 9000)
        XCTAssertEqual(LongText.shown(lines)?.utf16.count, 249_001)
    }

    func testARefusedPasteIsExplainedForAWhile() async throws {
        let note = try note("a") { $0.isTransparent = true }, view = try editor(note)
        note.reducesTransparency = { false }
        note.refusalTime = .milliseconds(300)
        view.insertText(String(repeating: "a", count: 250_001), replacementRange: NSRange(location: 0, length: 0))
        XCTAssertTrue(note.content.hasProblem)
        controller.saveNow()
        controller.changed()
        XCTAssertTrue(note.content.hasProblem, "saving does not take it away")
        XCTAssertEqual(note.panel.alphaValue, 1)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertFalse(note.content.hasProblem)
        XCTAssertLessThan(note.panel.alphaValue, 1, "it lets through again")
        XCTAssertEqual(view.string, "a")
    }
}
