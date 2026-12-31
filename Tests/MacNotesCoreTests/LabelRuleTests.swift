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

    func testClearingABoxPutsBackWhatWasChosenByHand() {
        done.traits = NoteTraits(position: .onTop, color: RGB(hex: 0x00FF00), group: "archive")
        var note = note("- [ ] a")
        note.color = RGB(hex: 0x0000FF)
        note.group = "work"
        note.position = .normal
        write("- [x] a", in: &note)
        XCTAssertEqual(note.group, "archive")
        note.isPinned = true
        var changed = note
        write("- [ ] a", in: &note)
        XCTAssertEqual(note.color, RGB(hex: 0x0000FF))
        XCTAssertEqual([note.group, note.position.rawValue], ["work", "normal"])
        XCTAssertTrue(note.isPinned, "changed since")
        changed.color = RGB(hex: 0xFF0000)
        write("- [ ] a", in: &changed)
        XCTAssertEqual(changed.color, RGB(hex: 0xFF0000), "changed since")
    }

    func testClearingABoxStartsNoNewAlarm() {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        let all = labels + [waiting]
        for isDismissed in [true, false] {
            var note = note("- [ ] a")
            note.setLabel(waiting, defaults: defaults, now: now)
            let alarm = note.alarm
            if isDismissed { note.setAlarm(nil) }
            for text in ["- [x] a", "- [ ] a"] {
                let old = note.text
                note.text = text
                note.textChanged(from: old, labels: all, defaults: defaults, now: now + 60)
            }
            XCTAssertEqual(note.label, "waiting")
            XCTAssertEqual(note.alarm, isDismissed ? nil : alarm)
        }
    }

    func testAnAlarmWhoseTimeHasComeIsNotLost() {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        let alarm = note.alarm
        for text in ["- [x] a", "- [ ] a"] {
            let old = note.text
            note.text = text
            note.textChanged(from: old, labels: labels + [waiting], defaults: defaults, now: now + 1000)
        }
        XCTAssertEqual(note.alarm, alarm, "nobody has dismissed it")
    }

    /// A note that Waiting gave an alarm, ticked after `first` seconds and cleared after `second`.
    private func alarm(first: Double, second: Double, meanwhile: (inout Note) -> Void = { _ in }) -> Date? {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        if first > 900 { note.snoozedUntil = now + first + 600 }
        for (text, time) in [("- [x] a", first), ("- [ ] a", second)] {
            let old = note.text
            note.text = text
            note.textChanged(from: old, labels: labels + [waiting], defaults: defaults, now: now + time)
            if time == first { meanwhile(&note) }
        }
        return note.alarm
    }

    func testAnAlarmComesBackOnlyWhenItIsStillWanted() {
        XCTAssertEqual(alarm(first: 300, second: 600), now + 900)
        XCTAssertNil(alarm(first: 300, second: 86400), "it would ring at once, long after its time")
        XCTAssertNil(alarm(first: 1000, second: 1010) { $0.setNextRepeat(after: now + 1005) }, "it was dismissed")
        XCTAssertEqual(alarm(first: 600, second: 1020), now + 900, "two minutes late, and it has never rung")
        XCTAssertEqual(alarm(first: 300, second: 400) {
            $0.setAlarm(now + 350)
            $0.setNextRepeat(after: now + 360)
        }, now + 900, "another alarm was dismissed")
    }

    func testAnAlarmComesBackAlsoWhenTheOtherLabelHadOneAndWasDeleted() {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        done.alarm = .in1Hour
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        note.text = "- [x] a"
        note.textChanged(from: "- [ ] a", labels: [done, waiting], defaults: defaults, now: now + 60)
        XCTAssertEqual(note.alarm, now + 3660)
        note.labelWasDeleted(done, defaults: defaults)
        note.text = "- [ ] a"
        note.textChanged(from: "- [x] a", labels: [waiting], defaults: defaults, now: now + 120)
        XCTAssertEqual(note.label, "waiting")
        XCTAssertEqual(note.alarm, now + 900)
    }

    func testTheOldLabelComesBackWholeAlsoWhenTheOtherWasDeleted() {
        urgent.traits = NoteTraits(color: RGB(hex: 0xFF0000), isPinned: true)
        var note = note("- [ ] a")
        note.setLabel(urgent, defaults: defaults, now: now)
        write("- [x] a", in: &note)
        note.labelWasDeleted(done, defaults: defaults)
        XCTAssertEqual(note.color, .yellow)
        note.text = "- [ ] a"
        note.textChanged(from: "- [x] a", labels: [urgent], defaults: defaults, now: now)
        XCTAssertEqual(note.label, "urgent")
        XCTAssertEqual(note.color, RGB(hex: 0xFF0000))
        XCTAssertTrue(note.isPinned)
    }

    func testALabelThatWasDeletedSinceDoesNotComeBack() {
        urgent.traits = NoteTraits(isPinned: true)
        var note = note("- [ ] a")
        note.setLabel(urgent, defaults: defaults, now: now)
        write("- [x] a", in: &note)
        note.text = "- [ ] a"
        note.textChanged(from: "- [x] a", labels: [done], defaults: defaults, now: now)
        XCTAssertNil(note.label)
        XCTAssertFalse(note.isPinned)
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
