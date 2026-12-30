import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ScreenReturnTests: ScreenTestCase {
    /// Notes were left with other displays, or by a version that did not save which.
    func testNotesReturnToADisplayTheyWereOpenedOn() throws {
        for displays in [[CGRect(x: 0, y: 0, width: 1000, height: 700)], nil] {
            start(builtIn, external)
            let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: home).id
            controller.store.update(id) { $0.displays = displays }
            controller.changed()
            let window = try XCTUnwrap(controller.windows[id]?.window)
            connect(builtIn)
            controller.screensChanged()
            XCTAssertNotEqual(window.frame, home)
            connect(builtIn, external)
            controller.screensChanged()
            XCTAssertEqual(window.frame, home)
        }
    }

    func testAnOlderNoteStaysWhereMacOSPutsItWhenTheMainDisplayChanges() throws {
        start(CGRect(x: 0, y: 0, width: 1900, height: 1000), CGRect(x: -1400, y: 0, width: 1400, height: 800))
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: chosen).id
        controller.changed()
        let window = try XCTUnwrap(controller.windows[id]?.window), moved = CGRect(x: 700, y: 400, width: 260, height: 240)
        connect(builtIn)
        window.setFrame(moved, display: false)
        controller.screensChanged()
        XCTAssertEqual(window.frame, moved)
    }

    func testADisplayThatIsGoneForAMomentDoesNotMoveNotes() throws {
        start(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.screensChanged()
        settle()
        XCTAssertEqual(window.frame, home)
        XCTAssertEqual(stored(id), home)
    }

    func testTheWaitStartsAgainWithEveryNewsOfAChange() {
        start(builtIn)
        let id = note(at: chosen)
        connect(builtIn, external)
        controller.screensChanged()
        let first = waiting
        waiting = []
        // The same displays, but the usable areas are still changing.
        controller.places.screens = { [CGRect(x: 0, y: 60, width: 1400, height: 740)] }
        controller.screensChanged()
        first.forEach { $0() }
        controller.windowMoved(to: home, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), chosen)
        controller.windowMoved(to: home, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), home)
    }
}
