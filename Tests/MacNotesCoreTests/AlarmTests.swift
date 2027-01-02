import XCTest
@testable import MacNotesCore

@MainActor
final class AlarmTests: XCTestCase {
    private func setUp(_ fixture: StoreFixture) throws -> (NoteStore, String) {
        let store = try fixture.loadedStore()
        let id = store.create(text: "a", color: .yellow, position: .desktop).id
        store.setAlarm(fixture.now + 60, for: id)
        return (store, id)
    }

    func testAnAlarmSurvivesARestartAndIsDueInTime() throws {
        let fixture = StoreFixture(self), (first, id) = try setUp(fixture)
        first.flush()
        let store = try fixture.loadedStore()
        XCTAssertEqual(store.notes[0].alarm, fixture.now + 60)
        XCTAssertEqual(store.nextAlarm, fixture.now + 60)
        XCTAssertEqual(store.dueAlarms, [])
        fixture.now += 60
        XCTAssertEqual(store.dueAlarms, [id])
        XCTAssertNil(store.nextAlarm)
        store.setAlarm(nil, for: id)
        XCTAssertEqual(store.dueAlarms, [])
    }

    func testSettingAnAlarmDoesNotCountAsAnEdit() throws {
        let fixture = StoreFixture(self), (store, id) = try setUp(fixture), modified = store.notes[0].modified
        fixture.now += 5
        store.setAlarm(fixture.now + 90, for: id)
        XCTAssertEqual(store.notes[0].modified, modified)
    }

    func testAHiddenNoteKeepsAFutureAlarm() throws {
        let fixture = StoreFixture(self), (store, id) = try setUp(fixture)
        store.hide(id)
        fixture.now += 60
        XCTAssertEqual(store.dueAlarms, [id])
    }

    func testHidingARingingNoteEndsItsAlarm() throws {
        let fixture = StoreFixture(self), (store, id) = try setUp(fixture)
        fixture.now += 61
        store.hide(id)
        XCTAssertNil(store.notes[0].alarm)
    }

    func testTheTrashEndsAnAlarmAndACopyHasNone() throws {
        let fixture = StoreFixture(self), (store, id) = try setUp(fixture)
        XCTAssertNil(store.duplicate(id)?.alarm)
        store.trash(id)
        XCTAssertNil(store.notes.first { $0.id == id }?.alarm)
    }

    func testPresets() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = Date(timeIntervalSince1970: 1_798_643_176) // 30 December 2026, 16:06:16
        func text(_ preset: AlarmPreset) -> String {
            AlarmText.time(preset.date(after: now, calendar: calendar), now: now, calendar: calendar)
        }
        XCTAssertEqual(AlarmPreset.allCases.map(\.title), ["In 15 Minutes", "In 1 Hour", "Tomorrow at 09:00"])
        XCTAssertEqual(AlarmPreset.allCases.map(text), ["16:21", "17:06", "Thu 31 Dec 09:00"])
    }

    // MARK: Repeats

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// In January 2027. The first is a Friday.
    private func january(_ day: Int, _ hour: Int, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
    }

    func testMondayToFridayStartsOnAWeekday() {
        let calendar = calendar("Europe/Stockholm"), friday = january(1, 12, in: calendar)
        func first(_ alarm: Date, _ kind: AlarmRepeat?, now: Date? = nil, snoozed: Date? = nil) -> Date? {
            var note = Note(id: "a", text: "a", created: friday, modified: friday)
            note.setAlarm(alarm, calendar: calendar)
            note.snoozedUntil = snoozed
            note.setRepeat(kind, now: now ?? friday, calendar: calendar)
            XCTAssertEqual(note.alarmRepeat, kind)
            return note.alarm
        }
        let saturday = january(2, 9, in: calendar), monday = january(4, 9, in: calendar)
        XCTAssertEqual(first(saturday, .weekdays), monday)
        XCTAssertEqual(first(january(3, 9, in: calendar), .weekdays), monday)
        XCTAssertEqual(first(monday, .weekdays), monday)
        XCTAssertEqual(first(monday + 30, .weekdays), monday + 30)
        for kind in [.daily, .weekly, nil] as [AlarmRepeat?] { XCTAssertEqual(first(saturday, kind), saturday) }
        XCTAssertEqual(first(saturday, .weekdays, now: saturday + 60), saturday, "it rings, and must go on")
        XCTAssertEqual(first(saturday, .weekdays, now: saturday + 60, snoozed: saturday + 600), saturday)
    }

    func testARepeatKeepsItsTimeInAnotherTimeZone() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let home = calendar("Europe/Stockholm"), west = calendar("America/New_York"), east = calendar("Asia/Tokyo")
        fixture.now = january(1, 12, in: home)
        func moved(_ alarm: Date, _ kind: AlarmRepeat?, to calendar: Calendar, snoozed: Date? = nil) -> Date? {
            let id = store.create(text: "a", color: .yellow, position: .desktop).id
            store.update(id) {
                $0.setAlarm(alarm, calendar: home)
                ($0.alarmRepeat, $0.snoozedUntil) = (kind, snoozed)
            }
            store.keepAlarmsAtTheirTime(calendar: calendar)
            return store.notes.last?.alarm
        }
        let saturday = january(2, 9, in: home)
        XCTAssertEqual(moved(saturday, .daily, to: west), january(2, 9, in: west))
        XCTAssertEqual(moved(january(13, 9, in: home), .weekly, to: east), january(13, 9, in: east), "not before the day that was chosen")
        XCTAssertEqual(moved(saturday + 30, .daily, to: home), saturday + 30, "nothing changes at home")
        XCTAssertEqual(moved(saturday, nil, to: west), saturday, "once is at that moment")
        XCTAssertEqual(moved(fixture.now - 60, .daily, to: west), fixture.now - 60, "it rings")
        XCTAssertEqual(moved(saturday, .daily, to: west, snoozed: fixture.now + 60), saturday)
        // 13:00 on Friday at home is 21:00 in Tokyo, where that time is over.
        XCTAssertEqual(moved(january(1, 13, in: home), .daily, to: east), january(2, 13, in: east))
        XCTAssertEqual(moved(january(1, 13, in: home), .weekdays, to: east), january(4, 13, in: east))
        store.keepAlarmsAtTheirTime(calendar: home)
        XCTAssertEqual(store.notes.last?.alarm, january(4, 13, in: home), "the time is not forgotten")
    }
}
