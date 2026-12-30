import XCTest
@testable import MacNotesCore

@MainActor
final class AlarmTests: XCTestCase {
    private func setUp(_ fixture: StoreFixture) throws -> (NoteStore, String) {
        let store = try fixture.loadedStore()
        let id = store.create(text: "a", style: .standard, position: .desktop).id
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
}
