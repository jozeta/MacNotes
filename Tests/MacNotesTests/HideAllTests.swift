import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class HideAllTests: XCTestCase {
    private var controller: AppController!
    private var ids: [String] = []

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-hideall-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder, defaults: ownDefaults())
        controller.alarmSound = nil
        try controller.store.load()
        ids = ["a", "b"].map(create)
        controller.changed()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private func create(_ text: String) -> String {
        controller.store.create(text: text, color: .yellow, position: .desktop, frame: CGRect(x: 50, y: 50, width: 160, height: 120)).id
    }

    private func visible() -> [String] {
        controller.windows.filter { $0.value.window?.isVisible == true }.map(\.key).sorted()
    }

    private func shadows() -> [Bool] { controller.windows.values.compactMap { ($0.window as? NotePanel)?.shadowPanel.isVisible } }

    func testHideAllKeepsTheNotesOnScreenInTheLibraryAndShowAllBringsThemBack() {
        XCTAssertEqual(visible(), ids.sorted())
        controller.toggleAllNotes(nil)
        XCTAssertEqual(visible(), [])
        XCTAssertEqual(shadows(), [false, false])
        XCTAssertTrue(controller.allNotesAreHidden)
        XCTAssertEqual(controller.store.notes(in: .onScreen).count, 2)
        controller.changed()
        XCTAssertEqual(visible(), [], "a change must not show them")
        controller.toggleAllNotes(nil)
        XCTAssertEqual(visible(), ids.sorted())
        XCTAssertEqual(shadows(), [true, true])
        XCTAssertFalse(controller.allNotesAreHidden)
    }

    func testANoteCreatedMeanwhileIsShownAlone() {
        controller.toggleAllNotes(nil)
        let new = create("c")
        controller.changed()
        XCTAssertEqual(visible(), [new])
        controller.toggleAllNotes(nil)
        XCTAssertEqual(visible().count, 3)
    }

    func testAnAlarmBringsBackOnlyItsNote() {
        controller.toggleAllNotes(nil)
        controller.store.setAlarm(.now - 1, for: ids[0])
        controller.changed()
        XCTAssertEqual(visible(), [ids[0]])
    }

    func testNothingIsHiddenOnceTheHiddenNotesAreGone() {
        controller.toggleAllNotes(nil)
        ids.forEach(controller.store.trash)
        controller.changed()
        XCTAssertFalse(controller.allNotesAreHidden)
    }

    func testARingingNoteStaysHiddenUntilItRingsAgain() {
        controller.store.setAlarm(.now - 1, for: ids[0])
        controller.changed()
        controller.toggleAllNotes(nil)
        controller.changed()
        XCTAssertEqual(visible(), [], "a change must not show it")
        controller.store.snoozeAlarm(ids[0])
        controller.changed()
        controller.store.update(ids[0]) { $0.snoozedUntil = .now - 1 }
        controller.changed()
        XCTAssertEqual(visible(), [ids[0]])
    }

    func testAnAlarmThatRepeatsRingsTheNextTimeAfterHideAll() async throws {
        controller.store.update(ids[0]) {
            $0.setAlarm(.now - 1)
            $0.setRepeat(.daily, now: .now)
        }
        controller.changed()
        XCTAssertNotNil(controller.soundTimer)
        controller.toggleAllNotes(nil)
        XCTAssertNil(controller.soundTimer, "its button is hidden too")
        controller.changed()
        XCTAssertEqual(visible(), [])
        XCTAssertEqual(controller.store.dueAlarms, [ids[0]], "it still rings when all notes are shown again")
        let next = try XCTUnwrap(controller.ringing[ids[0]])
        XCTAssertEqual(next.timeIntervalSinceNow, 86400, accuracy: 3700)
        // As if that time comes now.
        controller.ringing[ids[0]] = .now + 0.3
        controller.setAlarmTimer(after: .now)
        for _ in 0..<50 where visible().isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(visible(), [ids[0]])
        XCTAssertGreaterThan(controller.ringing[ids[0]] ?? .distantPast, .now + 60)
    }
}
