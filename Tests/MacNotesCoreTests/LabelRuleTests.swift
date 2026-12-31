import XCTest
@testable import MacNotesCore

/// Labels that a note gets by itself.
final class LabelRuleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_643_176)
    private let defaults = NoteTraits(position: .desktop, color: .yellow)
    private var urgent = NoteLabel(id: "urgent", name: "Urgent", color: .yellow)
    private var done = NoteLabel(id: "done", name: "Done", color: .yellow)
    private var labels: [NoteLabel] { [urgent, done] }

    override func setUp() {
        done.trigger = .allTicked
        done.traits = NoteTraits(color: RGB(hex: 0x00FF00))
        urgent.trigger = .alarmRings
    }

    private func note(_ text: String) -> Note { Note(id: "a", text: text, created: now, modified: now) }

    private func write(_ text: String, in note: inout Note) {
        let old = note.text
        note.text = text
        note.textChanged(from: old, labels: labels, defaults: defaults, now: now)
    }

    func testTickingTheLastBoxGivesTheLabelAndOpeningItGivesTheOldOneBack() {
        var note = note("- [x] a\n- [ ] b")
        note.setLabel(urgent, defaults: defaults, now: now)
        write("- [x] a\n- [x] b", in: &note)
        XCTAssertEqual(note.label, "done")
        XCTAssertEqual(note.color, RGB(hex: 0x00FF00))
        write("- [x] a\n- [x] b\nmore", in: &note)
        XCTAssertEqual(note.label, "done")
        write("- [ ] a\n- [x] b\nmore", in: &note)
        XCTAssertEqual(note.label, "urgent")
        XCTAssertEqual(note.color, .yellow)
    }

    func testANoteWithoutALabelBeforeHasNoneAgain() {
        var note = note("- [ ] a")
        write("- [x] a", in: &note)
        write("- [ ] a", in: &note)
        XCTAssertNil(note.label)
    }

    func testALabelChosenByHandStays() {
        var note = note("- [ ] a")
        write("- [x] a", in: &note)
        note.setLabel(urgent, replacing: done, defaults: defaults, now: now)
        write("- [ ] a", in: &note)
        XCTAssertEqual(note.label, "urgent")
        note.setLabel(done, defaults: defaults, now: now)
        write("- [x] a", in: &note)
        write("- [ ] a", in: &note)
        XCTAssertEqual(note.label, "done", "it had it before")
    }

    func testTextWithoutBoxesOrWithoutARuleChangesNothing() {
        var note = note("a")
        write("b", in: &note)
        XCTAssertNil(note.label)
        done.trigger = nil
        write("- [x] a", in: &note)
        XCTAssertNil(note.label)
    }

    func testARingingAlarmGivesItsLabelAndKeepsRinging() {
        var note = note("a")
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        note.setLabel(waiting, defaults: defaults, now: now)
        let alarm = note.alarm
        note.alarmRang(labels: labels + [waiting], defaults: defaults, now: now + 900)
        XCTAssertEqual(note.label, "urgent")
        XCTAssertEqual(note.alarm, alarm, "the alarm of the old label must not stop")
    }

    func testTheRuleIsSavedAndOlderLabelsHaveNone() throws {
        let data = try JSONEncoder().encode(done)
        XCTAssertEqual(try JSONDecoder().decode(NoteLabel.self, from: data).trigger, .allTicked)
        let old = Data("{\"id\":\"a\",\"name\":\"A\",\"color\":{\"red\":1,\"green\":1,\"blue\":1},\"trigger\":\"later\"}".utf8)
        XCTAssertNil(try JSONDecoder().decode(NoteLabel.self, from: old).trigger)
    }
}
