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

    /// The alarm of a note that Waiting gave one in 15 minutes: after its box is ticked, and after that is cleared again.
    private func alarms(
        at time: Double = 60, before: (inout Note) -> Void = { _ in }, between: (inout Note) -> Void = { _ in }
    ) -> [Date?] {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        before(&note)
        var alarms: [Date?] = []
        for text in ["- [x] a", "- [ ] a"] {
            let old = note.text
            note.text = text
            note.textChanged(from: old, labels: labels + [waiting], defaults: defaults, now: now + time)
            alarms.append(note.alarm)
            if alarms.count == 1 { between(&note) }
        }
        XCTAssertEqual(note.label, "waiting")
        return alarms
    }

    func testTickingAndClearingLeaveTheAlarmAlone() {
        let alarm = now + 900
        XCTAssertEqual(alarms(), [alarm, alarm])
        XCTAssertEqual(alarms(at: 90000), [alarm, alarm], "it rings on until it is dismissed")
        done.alarm = .in1Hour
        XCTAssertEqual(alarms(), [alarm, alarm], "the alarm it has goes first")
    }

    func testAnAlarmThatWasEndedDoesNotComeBack() {
        XCTAssertEqual(alarms(before: { $0.setAlarm(nil) }), [nil, nil])
        XCTAssertEqual(alarms(between: { $0.setAlarm(nil) }), [now + 900, nil])
        XCTAssertEqual(alarms(before: { $0.alarmRepeat = .daily }, between: { $0.setAlarm(nil) }), [now + 900, nil])
        done.alarm = .in1Hour
        XCTAssertEqual(alarms(before: { $0.setAlarm(nil) }), [now + 3660, nil], "the one of Done goes with it")
    }

    func testTheAlarmStaysWhenTheOldLabelWasDeletedSince() {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        for text in ["- [x] a", "- [ ] a"] { write(text, in: &note) }
        XCTAssertNil(note.label)
        XCTAssertEqual(note.alarm, now + 900)
    }

    func testAFinishedNoteKeepsItsLabelWhenItsAlarmRings() {
        urgent.trigger = .alarmRings
        var note = note("- [ ] a")
        write("- [x] a", in: &note)
        note.alarmRang(labels: labels, defaults: defaults, now: now)
        XCTAssertEqual(note.label, "done")
        write("- [ ] a", in: &note)
        XCTAssertNil(note.label, "as before the box was ticked")
        note.setLabel(done, defaults: defaults, now: now)
        note.alarmRang(labels: labels, defaults: defaults, now: now)
        XCTAssertEqual(note.label, "urgent", "chosen by hand")
    }

    func testANoteBehindItsAppStaysThere() {
        done.traits = NoteTraits(position: .onTop)
        for isBehind in [true, false] {
            var note = note("- [ ] a")
            note.follow(FollowedApp(bundleID: "com.apple.Safari", name: "Safari"))
            if isBehind { (note.position, note.isOnTopForApp) = (.desktop, false) }
            let before = note.position
            write("- [x] a", in: &note)
            XCTAssertEqual(note.position, .onTop)
            note.app = FollowedApp(bundleID: "com.apple.Safari", name: "Safari in another language")
            write("- [ ] a", in: &note)
            XCTAssertEqual(note.position, before)
            XCTAssertEqual(note.isOnTopForApp, !isBehind)
        }
    }

    func testANoteThatFollowsAnotherAppSinceIsNotPutBehindIt() {
        done.traits = NoteTraits(position: .onTop)
        var note = note("- [ ] a")
        note.follow(FollowedApp(bundleID: "com.apple.Safari", name: "Safari"))
        (note.position, note.isOnTopForApp) = (.desktop, false)
        write("- [x] a", in: &note)
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        write("- [ ] a", in: &note)
        XCTAssertEqual(note.position, .onTop)
        XCTAssertTrue(note.isOnTopForApp)
    }

    func testABoxClearedInAnotherAppMakesTheNoteUnfinished() {
        urgent.trigger = .alarmRings
        var note = note("- [ ] a")
        note.color = RGB(hex: 0x0000FF)
        write("- [x] a", in: &note)
        note.text = "- [ ] a" // read at start
        note.alarmRang(labels: labels, defaults: defaults, now: now)
        XCTAssertEqual(note.label, "urgent")
        XCTAssertEqual(note.color, RGB(hex: 0x0000FF), "chosen by hand")
    }

    func testARingingAlarmIsKeptWhenABoxWasClearedInAnotherApp() {
        urgent.trigger = .alarmRings
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        done.alarm = .in1Hour
        for before in [nil, waiting] {
            var note = note("- [ ] a")
            note.setLabel(before, defaults: defaults, now: now)
            write("- [x] a", in: &note)
            let alarm = note.alarm
            XCTAssertNotNil(alarm)
            note.text = "- [ ] a" // read at start
            note.alarmRang(labels: labels + [waiting], defaults: defaults, now: now + 3600)
            XCTAssertEqual(note.label, "urgent")
            XCTAssertEqual(note.alarm, alarm)
        }
    }

    func testTheAlarmOfTheFinishedLabelGoesWithItAlsoAfterItRang() {
        urgent.trigger = .alarmRings
        done.alarm = .in1Hour
        var note = note("- [ ] a")
        write("- [x] a", in: &note)
        note.alarmRang(labels: labels, defaults: defaults, now: now + 3600)
        XCTAssertEqual(note.label, "done")
        XCTAssertNotNil(note.alarm)
        write("- [ ] a", in: &note)
        XCTAssertNil(note.alarm)
    }

    func testTheAlarmStillBelongsToTheOldLabel() {
        var waiting = NoteLabel(id: "waiting", name: "Waiting", color: .yellow)
        waiting.alarm = .in15Minutes
        var note = note("- [ ] a")
        note.setLabel(waiting, defaults: defaults, now: now)
        write("- [x] a", in: &note)
        note.text = "- [ ] a"
        note.textChanged(from: "- [x] a", labels: labels + [waiting], defaults: defaults, now: now)
        note.setLabel(nil, replacing: waiting, defaults: defaults, now: now)
        XCTAssertNil(note.alarm)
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
