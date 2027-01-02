import XCTest
@testable import MacNotesCore

@MainActor
final class NoteFeaturesTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // MARK: Alarms

    func testRepeats() {
        // 31 December 2026 is a Thursday.
        let alarm = date(31, 9)
        XCTAssertEqual(AlarmRepeat.daily.next(after: alarm + 60, from: alarm, calendar: calendar), date(32, 9))
        XCTAssertEqual(AlarmRepeat.weekly.next(after: alarm, from: alarm, calendar: calendar), date(38, 9))
        XCTAssertEqual(AlarmRepeat.weekdays.next(after: date(32, 10), from: alarm, calendar: calendar), date(35, 9))
        XCTAssertEqual(AlarmRepeat.daily.next(after: date(40, 12), from: alarm, calendar: calendar), date(41, 9), "missed ones are skipped")
    }

    func testWeekdaysAreTheSameInEveryRegion() {
        var calendar = calendar
        calendar.locale = Locale(identifier: "he_IL")
        let thursday = date(31, 9)
        XCTAssertEqual(AlarmRepeat.weekdays.next(after: thursday, from: thursday, calendar: calendar), date(32, 9), "a Friday")
        XCTAssertEqual(AlarmRepeat.weekdays.next(after: date(32, 9), from: thursday, calendar: calendar), date(35, 9))
    }

    func testARepeatKeepsItsTimeAfterTheNightWithoutIt() {
        // 28 March 2027 has no 02:30 in Stockholm.
        func night(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
        }
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        note.setAlarm(night(27, 2, 30), calendar: calendar)
        note.alarmRepeat = .daily
        note.setNextRepeat(after: night(27, 2, 31), calendar: calendar)
        XCTAssertEqual(note.alarm, night(28, 3, 0))
        note.setNextRepeat(after: night(28, 3, 1), calendar: calendar)
        XCTAssertEqual(note.alarm, night(29, 2, 30))
    }

    func testARepeatRingsOnceInTheNightWithTheSameHourTwice() {
        // 25 October 2026 is a Sunday, and has 02:30 twice in Stockholm.
        func night(_ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 2, minute: 30))! }
        let first = night(25), second = first + 3600
        XCTAssertEqual(calendar.component(.hour, from: second), 2)
        XCTAssertEqual(AlarmRepeat.daily.next(after: night(24) + 60, from: night(24), calendar: calendar), first)
        XCTAssertEqual(AlarmRepeat.daily.next(after: first + 60, from: first, calendar: calendar), night(26))
        XCTAssertEqual(AlarmRepeat.weekly.next(after: first + 60, from: first, calendar: calendar), night(32))
        XCTAssertEqual(AlarmRepeat.weekdays.next(after: night(23) + 60, from: night(23), calendar: calendar), night(26))
        XCTAssertEqual(AlarmRepeat.daily.next(after: second + 60, from: second, calendar: calendar), night(26), "set for the second one")
    }

    func testAWeeklyAlarmKeepsItsDayInAnotherTimeZone() {
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        let monday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 1))!
        note.setAlarm(monday, calendar: calendar)
        note.alarmRepeat = .weekly
        var newYork = calendar
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        note.setNextRepeat(after: monday, calendar: newYork)
        XCTAssertEqual(note.alarm.map { newYork.component(.weekday, from: $0) }, 2)
        XCTAssertEqual(note.alarm.map { newYork.component(.hour, from: $0) }, 1)
    }

    func testChangingADailyAlarmToWeeklyKeepsTheDayItIsOn() {
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        note.setAlarm(date(28, 9), calendar: calendar)
        note.alarmRepeat = .daily
        note.setNextRepeat(after: date(30, 10), calendar: calendar)
        XCTAssertEqual(note.alarm, date(31, 9))
        note.alarmRepeat = .weekly
        note.setNextRepeat(after: date(31, 10), calendar: calendar)
        XCTAssertEqual(note.alarm, date(38, 9))
    }

    func testASnoozeDoesNotMoveTheRepeats() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), alarm = fixture.now + 60
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.setAlarm(alarm, for: id)
        store.update(id) { $0.alarmRepeat = .daily }
        fixture.now += 70
        store.snoozeAlarm(id)
        XCTAssertEqual(store.dueAlarms, [])
        XCTAssertEqual(store.nextAlarm, fixture.now + 600)
        store.flush()
        XCTAssertEqual(try fixture.loadedStore().nextAlarm, fixture.now + 600)
        fixture.now += 600
        XCTAssertEqual(store.dueAlarms, [id])
        store.dismissAlarm(id)
        XCTAssertEqual(store.notes[0].alarm, AlarmRepeat.daily.next(after: fixture.now, from: alarm))
        XCTAssertNil(store.notes[0].snoozedUntil)
        XCTAssertEqual(store.notes[0].alarmRepeat, .daily)
        store.setAlarm(nil, for: id)
        XCTAssertNil(store.notes[0].alarmRepeat)
    }

    func testHidingARingingNoteKeepsItsRepeats() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.setAlarm(fixture.now, for: id)
        store.update(id) { $0.alarmRepeat = .weekly }
        store.hide(id)
        XCTAssertEqual(store.dueAlarms, [])
        XCTAssertNotNil(store.nextAlarm)
    }

    // MARK: Saving

    func testNewPropertiesAreSavedAndUnknownOnesDoNoHarm() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let id = first.create(text: "a", color: .yellow, position: .onTop).id
        first.update(id) {
            $0.isFolded = true
            $0.isPinned = true
            $0.isOnTopForApp = true
            $0.app = FollowedApp(bundleID: "com.apple.mail", name: "Mail")
            $0.group = "work"
            $0.label = "urgent"
        }
        first.flush()
        let note = try fixture.loadedStore().notes[0]
        XCTAssertEqual(note, first.notes[0])
        XCTAssertEqual(first.duplicate(id)?.group, "work")
        XCTAssertEqual(first.duplicate(id)?.label, "urgent")
        XCTAssertEqual(first.duplicate(id)?.isOnTopForApp, true)
        let json = try String(contentsOf: fixture.library, encoding: .utf8).replacingOccurrences(of: "\"work\"", with: "\"later\"")
        try Data(json.utf8).write(to: fixture.library)
        let later = try fixture.loadedStore()
        XCTAssertEqual(later.notices, [])
        XCTAssertEqual(later.notes[0].group, "later")
        XCTAssertTrue(later.notes[0].isShown(in: "home", of: ["work", "home"]), "an unknown group counts as none")
        XCTAssertTrue(later.notes[0].isFolded)
    }

    // MARK: Library

    func testPinnedNotesComeFirstAndConditionsNarrowDown() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let ids = ["- [ ] a", "- [x] b", "c"].map { text in
            fixture.now += 1
            return store.create(text: text, color: text == "c" ? RGB(hex: 0x336699) : .yellow, position: .desktop).id
        }
        store.update(ids[0]) { $0.isPinned = true }
        store.setAlarm(fixture.now + 60, for: ids[1])
        store.update(ids[2]) { $0.label = "urgent" }
        func found(_ change: (inout NoteCondition) -> Void) -> [String] {
            var condition = NoteCondition()
            change(&condition)
            return store.notes(in: .all, where: condition).map(\.id)
        }
        XCTAssertEqual(found { _ in }, [ids[0], ids[2], ids[1]])
        XCTAssertEqual(found { $0.color = .yellow }, [ids[0], ids[1]])
        XCTAssertEqual(found { $0.label = "urgent" }, [ids[2]])
        XCTAssertEqual(found { $0.hasAlarm = true }, [ids[1]])
        XCTAssertEqual(found { $0.hasOpenTasks = true }, [ids[0]])
        XCTAssertEqual(store.notes(in: .tasks).map(\.id), [ids[0]])
        store.trash(ids[0])
        XCTAssertEqual(store.notes(in: .tasks), [])
    }

    func testTickingATask() throws {
        let store = try StoreFixture(self).loadedStore()
        let id = store.create(text: "å\n- [ ] **buy** milk\n- [ ] call", color: .yellow, position: .desktop).id
        let tasks = store.notes[0].openTasks
        XCTAssertEqual(tasks.map(\.text), ["buy milk", "call"])
        store.tick(tasks[1], in: id)
        XCTAssertEqual(store.notes[0].text, "å\n- [ ] **buy** milk\n- [x] call")
        store.setText("new\n" + store.notes[0].text, for: id)
        store.tick(tasks[0], in: id)
        XCTAssertFalse(store.notes[0].text.contains("[x] **buy**"), "the text has moved: nothing may be ticked by mistake")
    }

    func testGroups() {
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        XCTAssertTrue(note.isShown(in: "work", of: ["work", "home"]))
        note.group = "home"
        XCTAssertEqual([nil, "home", "work"].map { note.isShown(in: $0, of: ["work", "home"]) }, [true, true, false])
    }

    // MARK: Labels

    func testLabels() {
        XCTAssertEqual(NoteLabel(name: "  ", color: .yellow).title, "Label")
        let many = (0..<20).map { NoteLabel(id: "\($0 % 15)", name: "a", color: .yellow) }
        XCTAssertEqual(NoteLabel.valid(many).map(\.id), (0..<12).map(String.init))
    }

    // MARK: Styling

    func testHighlight() {
        XCTAssertEqual(MarkdownStyler.spans(in: "a ==b== c").map(\.kind), [.highlight, .symbol, .symbol])
        for text in ["a == b == c", "a = b", "=a=", "===a===", "=="] { XCTAssertEqual(MarkdownStyler.spans(in: text), [], text) }
        let edit = MarkdownEditing.toggleWrap(in: "ab", selection: NSRange(location: 0, length: 2), with: "==")
        XCTAssertEqual(edit.replacement, "==ab==")
    }

    // MARK: Placement

    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func testFolding() {
        let frame = CGRect(x: 100, y: 200, width: 260, height: 240), strip = FramePlacement.folded(frame)
        XCTAssertEqual(strip, CGRect(x: 100, y: 412, width: 260, height: 28))
        XCTAssertEqual(FramePlacement.unfolded(strip, height: 240), frame)
    }

    func testResizing() {
        let frame = CGRect(x: 100, y: 200, width: 260, height: 240)
        XCTAssertEqual(FramePlacement.resized(frame, height: 300, on: screen), CGRect(x: 100, y: 140, width: 260, height: 300))
        XCTAssertEqual(FramePlacement.resized(frame, height: 600, on: screen), CGRect(x: 100, y: 0, width: 260, height: 600), "moves up")
        XCTAssertEqual(FramePlacement.resized(frame, height: 5000, on: screen).height, 800)
        XCTAssertEqual(FramePlacement.resized(frame, height: 10, on: screen).height, FramePlacement.minimumSize.height)
    }

    func testTidyingFoldedNotes() {
        let frames = [28, 28, 240].map { CGRect(x: 0, y: 0, width: 260, height: $0) }
        let tidy = FramePlacement.tidied(frames, on: screen)
        XCTAssertEqual(tidy.map(\.size), frames.map(\.size))
        XCTAssertFalse(tidy[0].intersects(tidy[1]) || tidy[1].intersects(tidy[2]) || tidy[0].intersects(tidy[2]))
    }

    func testTidyingKeepsSizesAndDoesNotOverlap() {
        let frames = (0..<9).map { CGRect(x: 40 * $0, y: 30 * $0, width: 200, height: 150 + 10 * $0) }
        let tidy = FramePlacement.tidied(frames, on: screen)
        XCTAssertEqual(tidy.map(\.size), frames.map(\.size))
        for (index, frame) in tidy.enumerated() {
            XCTAssertTrue(screen.contains(frame), "\(frame)")
            for other in tidy[(index + 1)...] { XCTAssertFalse(frame.intersects(other)) }
        }
        XCTAssertEqual(FramePlacement.tidied(tidy, on: screen), tidy, "tidy notes stay where they are")
        let many = FramePlacement.tidied(Array(repeating: CGRect(x: 0, y: 0, width: 300, height: 300), count: 40), on: screen)
        XCTAssertTrue(many.allSatisfy { FramePlacement.visible($0, screens: [screen]) == $0 })
    }
}
