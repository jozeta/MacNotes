import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Notes that are only on one of the desktops of Mission Control. The desktops are made up: the tests do not switch the user's.
@MainActor
final class DesktopTests: ExtrasTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private var current = "one"
    /// Of an app in full screen, which is no desktop.
    private var fullScreen: String?
    private var all = ["one", "two", "three"]
    private var places: [ObjectIdentifier: String] = [:]

    override func setUp() async throws {
        try await super.setUp()
        controller.desktops.read = { [unowned self] in
            [Desktops.Display(
                frame: screen, current: fullScreen == nil ? current : nil, space: fullScreen ?? current, desktops: all, firstNumber: 1)]
        }
        // Where macOS would have put the window.
        controller.desktops.find = { [unowned self] in places[ObjectIdentifier($0)] }
    }

    private func go(to desktop: String) {
        current = desktop
        controller.desktopChanged()
    }

    private func isShown(_ note: NoteWindowController) -> Bool { note.panel.isVisible }
    private func behavior(_ note: NoteWindowController) -> NSWindow.CollectionBehavior { note.panel.collectionBehavior }

    func testANoteIsOnAllDesktopsUnlessTheUserChoosesOne() throws {
        for position in PositionMode.allCases {
            let note = try note("a") { $0.position = position }
            XCTAssertTrue(behavior(note).contains(.canJoinAllSpaces), "\(position)")
            controller.change(note.id) { $0.desktop = "one" }
            XCTAssertFalse(behavior(note).contains(.canJoinAllSpaces), "\(position)")
            XCTAssertFalse(note.panel.shadowPanel.collectionBehavior.contains(.canJoinAllSpaces))
            XCTAssertTrue(isShown(note))
        }
    }

    func testItWaitsForItsDesktopAfterAStart() throws {
        let note = try note("a") { $0.desktop = "two" }
        XCTAssertFalse(isShown(note))
        go(to: "two")
        XCTAssertTrue(isShown(note))
        places[ObjectIdentifier(note.panel)] = "two"
        go(to: "one")
        XCTAssertTrue(isShown(note), "macOS leaves it on its desktop, so that it is there at once")
        XCTAssertEqual(saved(note).desktop, "two")
    }

    func testANoteWhoseDesktopWasRemovedIsOnAll() throws {
        let note = try note("a") { $0.desktop = "removed" }
        XCTAssertTrue(isShown(note))
        XCTAssertTrue(behavior(note).contains(.canJoinAllSpaces))
        XCTAssertEqual(saved(note).desktop, "removed", "its display may only be disconnected")
    }

    func testWithoutKnownDesktopsAllNotesAreShown() throws {
        controller.desktops.read = { [] }
        let note = try note("a") { $0.desktop = "two" }
        XCTAssertTrue(isShown(note))
        preferences.newNotesStayOnDesktop = true
        XCTAssertNil(controller.desktop(for: screen))
    }

    func testANoteOpenedElsewhereComesHereAndGoesBack() throws {
        let note = try note("a") { $0.desktop = "two" }
        controller.visibility.open(note.id)
        controller.changed()
        XCTAssertTrue(isShown(note), "it comes to the user")
        places[ObjectIdentifier(note.panel)] = "one"
        controller.visibility.cameToFront("com.example")
        controller.changed()
        XCTAssertFalse(isShown(note))
        XCTAssertEqual(saved(note).desktop, "two")
        go(to: "two")
        XCTAssertTrue(isShown(note))
    }

    func testARingingNoteComesHere() throws {
        let note = try note("a") {
            $0.desktop = "two"
            $0.setAlarm(.now - 1)
        }
        XCTAssertTrue(isShown(note))
    }

    func testANoteDraggedToAnotherDesktopBelongsThere() throws {
        let note = try note("a") { $0.desktop = "one" }
        places[ObjectIdentifier(note.panel)] = "one"
        RunLoop.main.run(until: .now + 2 * Desktops.answerTime)
        places[ObjectIdentifier(note.panel)] = "two"
        go(to: "two")
        XCTAssertTrue(isShown(note))
        XCTAssertEqual(saved(note).desktop, "two")
    }

    func testChoosingAnotherDesktopInTheMenuSendsItThere() throws {
        let note = try note("a")
        places[ObjectIdentifier(note.panel)] = "one"
        let menu = try XCTUnwrap(note.makeMenu().items.first { $0.title == "Show On: All Desktops" }?.submenu)
        XCTAssertEqual(menu.items.map(\.title), ["All Desktops", "", "Desktop 1 (This One)", "Desktop 2", "Desktop 3"])
        XCTAssertEqual(menu.items.map(\.state), [.on, .off, .off, .off, .off])
        note.setDesktop(menu.items[3])
        XCTAssertEqual(saved(note).desktop, "two")
        XCTAssertFalse(isShown(note))
        go(to: "two")
        XCTAssertTrue(isShown(note))
        XCTAssertNotNil(note.makeMenu().items.first { $0.title == "Show On: Desktop 2" })
        note.setDesktop(menu.items[0])
        XCTAssertNil(saved(note).desktop)
    }

    func testADesktopThatComesBackKeepsItsNotes() throws {
        all = ["one", "three"]
        let note = try note("a") { $0.desktop = "two" }
        XCTAssertTrue(isShown(note), "on all, while its display is disconnected")
        all = ["one", "two", "three"]
        // macOS puts a window that was on all desktops on the one that is shown.
        places[ObjectIdentifier(note.panel)] = "one"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "two")
        XCTAssertFalse(isShown(note))
        go(to: "two")
        XCTAssertTrue(isShown(note))
    }

    /// Taking the window away and showing it again would take the keyboard from it.
    func testANoteOpenedOverAFullScreenAppStaysPutAndLeavesAfterwards() throws {
        let note = try note("a") { $0.desktop = "one" }
        fullScreen = "app"
        controller.visibility.open(note.id)
        controller.changed()
        places[ObjectIdentifier(note.panel)] = "app"
        var hidden = 0
        let observation = note.panel.observe(\.isVisible, options: .new) { _, change in if change.newValue == false { hidden += 1 } }
        controller.changed()
        controller.saveNow()
        XCTAssertEqual(hidden, 0)
        XCTAssertTrue(isShown(note))
        controller.visibility.cameToFront("com.example")
        controller.changed()
        observation.invalidate()
        XCTAssertFalse(isShown(note))
        XCTAssertEqual(saved(note).desktop, "one")
    }

    func testANoteDraggedInMissionControlStaysThereAlsoIfTheUserDoesNot() throws {
        let note = try note("a") { $0.desktop = "one" }
        places[ObjectIdentifier(note.panel)] = "one"
        controller.visibility.open(note.id)
        controller.changed()
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "two")
        XCTAssertFalse(controller.visibility.isOpened(note.id), "or it would come back at the next change")
    }
}

// MARK: Moved by the user, or by macOS

extension DesktopTests {
    private func noteAtHome() throws -> NoteWindowController {
        let note = try note("a") { $0.desktop = "one" }
        places[ObjectIdentifier(note.panel)] = "one"
        controller.changed()
        controller.saveNow()
        return note
    }

    func testADragJustBeforeQuittingIsSaved() throws {
        let note = try noteAtHome()
        places[ObjectIdentifier(note.panel)] = "two"
        controller.saveBeforeQuitting()
        XCTAssertEqual(saved(note).desktop, "two")
        XCTAssertFalse(controller.store.hasUnsavedChanges, "or the app would warn of a full disk")
    }

    func testANoteBetweenTwoDesktopsIsLeftAlone() throws {
        let note = try noteAtHome()
        places[ObjectIdentifier(note.panel)] = nil
        go(to: "two")
        XCTAssertTrue(isShown(note))
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "two")
    }

    func testANoteMovedWithItsDisplayKeepsItsDesktop() throws {
        var displays = [screen]
        controller.places.displays = { displays }
        var waiting: [@MainActor () -> Void] = []
        controller.places.later = { waiting.append($0) }
        controller.places.start()
        let note = try noteAtHome()
        displays.append(screen.offsetBy(dx: 1440, dy: 0))
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "one", "macOS has not told yet")
        controller.screensChanged()
        // It is seen at home once more before macOS moves it.
        places[ObjectIdentifier(note.panel)] = "one"
        controller.changed()
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        waiting.forEach { $0() }
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "one")
        // Afterwards the user can move it again.
        places[ObjectIdentifier(note.panel)] = "one"
        controller.changed()
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "two")
    }

    /// The display was gone so briefly that macOS did not tell, or the Dock now covers the note.
    func testANoteThatTheAppPutElsewhereWasNotDragged() throws {
        var displays = [screen]
        controller.places.displays = { displays }
        controller.places.screens = { [screen] in [screen] }
        controller.places.start()
        let note = try noteAtHome(), frame = try XCTUnwrap(saved(note).frame)
        controller.places.moved(note.id, from: nil, to: frame, byUser: true)
        displays = []
        note.panel.setFrame(frame.offsetBy(dx: 300, dy: 0), display: false)
        displays = [screen]
        controller.screensChanged()
        XCTAssertEqual(note.panel.frame.origin, frame.origin)
        places[ObjectIdentifier(note.panel)] = "two"
        controller.changed()
        XCTAssertEqual(saved(note).desktop, "one")
    }

    func testTheWaitDoesNotEndDuringADrag() throws {
        var displays = [screen], waiting: [@MainActor () -> Void] = [], isDown = true
        controller.places.displays = { displays }
        controller.places.later = { waiting.append($0) }
        controller.places.isMouseDown = { isDown }
        controller.places.start()
        let note = try noteAtHome()
        displays.append(screen.offsetBy(dx: 1440, dy: 0))
        controller.screensChanged()
        places[ObjectIdentifier(note.panel)] = nil
        current = "two"
        waiting.removeFirst()()
        XCTAssertTrue(isShown(note), "it is under the mouse")
        XCTAssertFalse(controller.places.isSettled(note.id))
        isDown = false
        XCTAssertEqual(waiting.count, 1)
        waiting.removeFirst()()
        XCTAssertTrue(controller.places.isSettled(note.id))
    }

    func testADragAfterTheDockWasResizedCounts() throws {
        var area = screen
        controller.places.displays = { [screen] in [screen] }
        controller.places.screens = { [area] }
        controller.places.start()
        let note = try noteAtHome()
        area.size.height -= 100
        controller.screensChanged()
        places[ObjectIdentifier(note.panel)] = "two"
        go(to: "two")
        XCTAssertTrue(isShown(note))
        XCTAssertEqual(saved(note).desktop, "two")
    }

    func testANewNoteLeavesWhenAnotherDesktopIsChosen() throws {
        let note = try note("a"), item = NSMenuItem()
        places[ObjectIdentifier(note.panel)] = "one"
        controller.visibility.open(note.id)
        item.representedObject = "two"
        note.setDesktop(item)
        XCTAssertFalse(isShown(note))
        XCTAssertEqual(saved(note).desktop, "two")
    }

    func testChoosingADesktopDoesNotHideANoteOfAnotherApp() throws {
        let note = try note("a") { $0.app = FollowedApp(bundleID: "com.example", name: "Example") }, item = NSMenuItem()
        controller.visibility.open(note.id)
        controller.changed()
        item.representedObject = "one"
        note.setDesktop(item)
        XCTAssertTrue(isShown(note), "it was opened by hand")
    }

    func testTheSettingDecidesForNewNotes() {
        XCTAssertFalse(preferences.newNotesStayOnDesktop)
        XCTAssertNil(controller.desktop(for: screen))
        preferences.newNotesStayOnDesktop = true
        XCTAssertEqual(controller.desktop(for: screen), "one")
        fullScreen = "app" // the desktop of an app in full screen, which is gone when the app leaves it
        XCTAssertNil(controller.desktop(for: screen))
    }

    func testADesktopOfAnotherDisplay() throws {
        let second = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        controller.desktops.read = { [screen] in
            [Desktops.Display(frame: screen, current: "one", space: "one", desktops: ["one", "two"], firstNumber: 1),
             Desktops.Display(frame: second, current: "four", space: "four", desktops: ["three", "four"], firstNumber: 3)]
        }
        preferences.newNotesStayOnDesktop = true
        XCTAssertEqual(controller.desktop(for: second.insetBy(dx: 300, dy: 300)), "four")
        let note = try note("a") { $0.desktop = "one" }
        controller.windowMoved(to: second.insetBy(dx: 500, dy: 300), for: note.id, byUser: true)
        XCTAssertEqual(saved(note).desktop, "four", "dragged to the other display")
        controller.windowMoved(to: second.insetBy(dx: 510, dy: 300), for: note.id, byUser: true)
        XCTAssertEqual(saved(note).desktop, "four")
    }

    func testTheDesktopsOfThisMacCanBeRead() {
        let displays = Desktops().read()
        guard Desktops.isAvailable, !displays.isEmpty else { return }
        XCTAssertEqual(Set(displays.flatMap(\.desktops)).count, displays.flatMap(\.desktops).count)
        for display in displays { XCTAssertTrue(display.current.map(display.desktops.contains) ?? true) }
    }

    /// With the desktops of this Mac. Nothing is switched.
    func testMacOSKeepsANoteOnOneDesktop() throws {
        let real = Desktops()
        real.refresh()
        let frame = CGRect(x: 40, y: 40, width: 160, height: 120)
        guard let display = real.display(at: frame), let shown = display.current else { throw XCTSkip("no desktop is shown") }
        let panel = NotePanel(frame: frame)
        defer { panel.close() }
        for position in PositionMode.allCases {
            panel.apply(position: position, raised: false, staysOnDesktop: true)
            panel.orderOut(nil)
            panel.orderBack(nil)
            RunLoop.main.run(until: .now + Desktops.answerTime)
            let place = real.find(panel)
            real.refresh()
            // Whoever uses this Mac may switch meanwhile.
            guard real.display(at: frame)?.current == shown else { throw XCTSkip("another desktop is shown now") }
            XCTAssertEqual(place, shown, "\(position)")
            panel.apply(position: position, raised: false)
            RunLoop.main.run(until: .now + 0.2)
            if display.desktops.count > 1 { XCTAssertNil(real.find(panel), "\(position): on all of them") }
        }
    }
}
