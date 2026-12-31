import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class ScreenChangeTests: ScreenTestCase {
    func testNotesReturnWhenTheirDisplayDoes() throws {
        start(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        // macOS moves the window first, and tells about the display afterwards.
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        controller.screensChanged()
        settle()
        XCTAssertTrue(builtIn.contains(window.frame))
        XCTAssertEqual(stored(id), home)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testAMoveBeforeTheNewsOfADisplayIsForgotten() {
        start(builtIn, external)
        let id = note(at: home)
        controller.windowMoved(to: CGRect(x: 900, y: 500, width: 260, height: 240), for: id, byUser: false)
        connect(builtIn)
        controller.screensChanged()
        settle()
        XCTAssertEqual(stored(id), home)
    }

    func testAPlaceTheUserChoosesMeanwhileCounts() throws {
        start(builtIn, external)
        let id = note(at: home), other = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        controller.screensChanged()
        controller.windowMoved(to: chosen, for: id, byUser: true)
        XCTAssertEqual(stored(id), chosen)
        settle()
        // By keyboard, with a window manager or an accessibility tool.
        controller.windowMoved(to: chosen, for: other, byUser: false)
        settle()
        XCTAssertEqual(stored(other), chosen)
        window.setFrame(chosen, display: false)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
    }

    /// The coordinates start at the main display, so they all change when another one becomes the main one.
    func testNotesOnTheRemainingDisplayStayWhereMacOSPutsThem() throws {
        let left = CGRect(x: -1400, y: 0, width: 1400, height: 800), main = CGRect(x: 0, y: 0, width: 1900, height: 1000)
        start(main, left)
        let id = note(at: CGRect(x: -1000, y: 500, width: 260, height: 240)), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        let moved = CGRect(x: 400, y: 500, width: 260, height: 240)
        window.setFrame(moved, display: false)
        controller.screensChanged()
        XCTAssertEqual(window.frame, moved)
        connect(main, left)
        controller.screensChanged()
        XCTAssertEqual(window.frame.minX, -1000)
    }

    func testAChangeOfTheDockDoesNotUndoAMove() throws {
        start(builtIn)
        let id = note(at: CGRect(x: 500, y: 300, width: 260, height: 240)), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.places.screens = { [CGRect(x: 0, y: 60, width: 1400, height: 740)] }
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
        settle()
        XCTAssertEqual(stored(id), chosen)
        // Nor does it make the app ignore the next one, also when macOS tells about it twice.
        controller.screensChanged()
        let next = chosen.offsetBy(dx: 50, dy: 50)
        controller.windowMoved(to: next, for: id, byUser: false)
        settle()
        XCTAssertEqual(stored(id), next)
    }

    func testNotesReturnAlsoAfterARestartWithoutTheirDisplay() throws {
        let main = CGRect(x: 0, y: 0, width: 1900, height: 1000), side = CGRect(x: -1400, y: 0, width: 1400, height: 800)
        start(main, side)
        // This place can be reached on the built-in display too.
        let id = note(at: chosen)
        controller.saveNow()
        let restarted = AppController(folder: folder, defaults: ownDefaults())
        restarted.places.screens = { [self.builtIn] }
        restarted.places.displays = { [self.builtIn] }
        restarted.places.isMouseDown = { false }
        restarted.places.start()
        try restarted.store.load()
        restarted.changed()
        let window = try XCTUnwrap(restarted.windows[id]?.window)
        window.setFrame(CGRect(x: -900, y: 100, width: 260, height: 240), display: false)
        restarted.places.screens = { [main, side] }
        restarted.places.displays = { [main, side] }
        restarted.screensChanged()
        XCTAssertEqual(window.frame, chosen)
        restarted.windows.values.forEach { $0.close() }
    }

    func testEachMoveWaitsForItself() {
        start(builtIn, external)
        let one = note(at: home), other = note(at: home)
        controller.windowMoved(to: chosen, for: one, byUser: false)
        let first = waiting
        controller.windowMoved(to: chosen, for: other, byUser: false)
        first.forEach { $0() }
        XCTAssertEqual(stored(one), chosen)
        XCTAssertEqual(stored(other), home)
    }

    func testQuittingJustAfterADisplayIsGoneKeepsThePlace() {
        start(builtIn, external)
        let id = note(at: home), other = note(at: home)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.places.commitMoves()
        XCTAssertEqual(stored(id), chosen, "quitting does not wait")
        controller.windowMoved(to: chosen, for: other, byUser: false)
        connect(builtIn)
        controller.places.commitMoves()
        XCTAssertEqual(stored(other), home)
    }

    func testTheOrderOfDisplaysDoesNotMatter() throws {
        let third = CGRect(x: -1000, y: 0, width: 1000, height: 800)
        start(builtIn, external, third)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        connect(builtIn)
        controller.screensChanged()
        XCTAssertNotEqual(window.frame, home)
        connect(builtIn, third, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testANoteShownAgainAtOnceKeepsItsNewPlace() throws {
        start(builtIn)
        let id = note(at: CGRect(x: 500, y: 300, width: 260, height: 240))
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.store.hide(id)
        controller.changed()
        controller.store.show(id)
        controller.changed()
        XCTAssertEqual(try XCTUnwrap(controller.windows[id]?.window).frame, chosen)
    }

    func testMacOSMayTellTwiceAboutTheDock() throws {
        start(builtIn, external)
        let id = note(at: CGRect(x: 500, y: 300, width: 260, height: 240)), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        controller.screensChanged()
        settle()
        XCTAssertEqual(window.frame, chosen)
        XCTAssertEqual(stored(id), chosen)
    }

    func testAShortDropoutMayChangeTheOrderOfScreens() throws {
        start(builtIn, external)
        let id = note(at: home), window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(chosen, display: false)
        controller.windowMoved(to: chosen, for: id, byUser: false)
        connect(external, builtIn)
        controller.screensChanged()
        settle()
        XCTAssertEqual(window.frame, home)
        XCTAssertEqual(stored(id), home)
    }

    func testAnOlderNoteReturnsWhenItsDisplayWasMissingAtTheStart() throws {
        start(builtIn)
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: home).id
        controller.changed()
        let window = try XCTUnwrap(controller.windows[id]?.window)
        XCTAssertNotEqual(window.frame, home)
        connect(builtIn, external)
        controller.screensChanged()
        XCTAssertEqual(window.frame, home)
    }

    func testANoteRemembersEveryDisplayItWasOpenedOn() throws {
        let main = CGRect(x: 0, y: 0, width: 1900, height: 1000), side = CGRect(x: -1400, y: 0, width: 1400, height: 800)
        start(main, side)
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: chosen).id
        controller.changed()
        connect(builtIn)
        controller.screensChanged()
        controller.store.hide(id)
        controller.changed()
        controller.store.show(id)
        controller.changed()
        let window = try XCTUnwrap(controller.windows[id]?.window)
        window.setFrame(CGRect(x: -900, y: 100, width: 260, height: 240), display: false)
        connect(main, side)
        controller.screensChanged()
        XCTAssertEqual(window.frame, chosen)
    }
}
