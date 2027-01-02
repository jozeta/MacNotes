import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Before the notes are read, such as while the app says that they could not be read, and when alarms follow each other.
@MainActor
final class StartTests: XCTestCase {
    private var controller: AppController!

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-start-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder, defaults: ownDefaults())
        controller.alarmSound = nil
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    func testNothingInTheMenuWorksBeforeTheNotesAreRead() throws {
        let items = MainMenu.make().items.flatMap { $0.submenu?.items ?? [] }.filter { item in
            item.action.map(controller.responds) == true
        }
        XCTAssertGreaterThan(items.count, 5)
        XCTAssertEqual(items.filter(controller.validateMenuItem).map(\.title), [])
        try controller.store.load()
        XCTAssertEqual(items.filter { !controller.validateMenuItem($0) }.map(\.title), [])
    }

    func testNoNoteIsMadeBeforeTheNotesAreRead() throws {
        let pasteboard = NSPasteboard(name: .init("macnotes-start-test"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("a", forType: .string)
        controller.newNote(nil)
        controller.newNote(from: pasteboard)
        XCTAssertTrue(controller.store.notes.isEmpty)
        try controller.store.load()
        controller.newNote(from: pasteboard)
        XCTAssertEqual(controller.store.notes.map(\.text), ["a"])
    }

    func testTheSoundOfASecondAlarmIsNotCutShort() throws {
        try controller.store.load()
        func ring() throws -> Date {
            let id = controller.store.create(
                text: "a", color: .yellow, position: .desktop, frame: CGRect(x: 50, y: 50, width: 260, height: 240)).id
            controller.store.setAlarm(.now - 1, for: id)
            controller.changed()
            return try XCTUnwrap(controller.soundTimer?.fireDate)
        }
        let first = try ring(), firstTimer = try XCTUnwrap(controller.soundTimer)
        XCTAssertEqual(first.timeIntervalSinceNow, 10, accuracy: 2)
        XCTAssertTrue(CFRunLoopContainsTimer(CFRunLoopGetMain(), firstTimer, .commonModes), "also while a menu is open")
        controller.changed()
        XCTAssertEqual(controller.soundTimer?.fireDate, first, "only a new alarm rings for longer")
        XCTAssertGreaterThan(try ring(), first)
        XCTAssertFalse(firstTimer.isValid)
        controller.store.notes.map(\.id).forEach(controller.store.dismissAlarm)
        controller.changed()
        XCTAssertNil(controller.soundTimer)
    }

    func testRepeatsFollowTheTimeZoneOfTheMac() throws {
        try controller.store.load()
        let zone = NSTimeZone.default
        defer { NSTimeZone.default = zone }
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "Europe/Stockholm"))
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop).id
        let time = DateComponents(hour: 9, minute: 0)
        let alarm = try XCTUnwrap(Calendar.current.nextDate(after: .now, matching: time, matchingPolicy: .nextTime))
        controller.store.update(id) {
            $0.setAlarm(alarm)
            $0.alarmRepeat = .daily
        }
        controller.followTimeZone()
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
        let moved = try XCTUnwrap(controller.store.notes.first?.alarm)
        XCTAssertEqual(Calendar.current.dateComponents([.hour, .minute], from: moved), time)
    }
}
