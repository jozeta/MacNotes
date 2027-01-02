import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Folding, fitting, tidying up, and which notes are visible.
@MainActor
final class NoteFeaturesTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private var controller: AppController!
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-features-\(UUID().uuidString)")
        addTeardownBlock { [folder] in try? FileManager.default.removeItem(at: folder!) }
        controller = AppController(folder: folder, defaults: ownDefaults())
        controller.alarmSound = nil
        controller.places.screens = { [screen] in [screen] }
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private nonisolated static let place = CGRect(x: 100, y: 300, width: 260, height: 240)

    private func note(_ text: String = "a", at frame: CGRect = place) throws -> NoteWindowController {
        let id = controller.store.create(text: text, color: .yellow, position: .desktop, frame: frame).id
        controller.changed()
        return try XCTUnwrap(controller.windows[id])
    }

    private func frame(_ note: NoteWindowController) -> CGRect { note.window?.frame ?? .zero }
    private func saved(_ note: NoteWindowController) -> Note { controller.store.notes.first { $0.id == note.id }! }
    private func isVisible(_ note: NoteWindowController) -> Bool { note.window?.isVisible == true }

    // MARK: Folding and size

    func testFoldingShowsOnlyTheTitleAndKeepsTheSize() throws {
        let note = try note("# Shopping\n- [x] milk\n- [ ] bread"), whole = frame(note)
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 512, width: 260, height: 28))
        XCTAssertEqual(note.content.strip.labelText, "Shopping (1/2)")
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, whole, "the whole note is what is saved")
        note.window?.setFrameOrigin(CGPoint(x: 300, y: 600))
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 300, y: 388, width: 260, height: 240))
        XCTAssertEqual(note.content.strip.labelText, "")
    }

    func testAFoldedNoteAtTheBottomUnfoldsOnScreen() throws {
        let note = try note()
        note.toggleFold()
        note.window?.setFrameOrigin(CGPoint(x: 100, y: 10))
        note.toggleFold()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 0, width: 260, height: 240))
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, frame(note), "it must open there after a restart, too")
    }

    func testARingingNoteUnfoldsUntilItIsDismissed() throws {
        let note = try note()
        note.toggleFold()
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(frame(note).height, 240)
        note.dismissAlarm()
        XCTAssertEqual(frame(note).height, 28)
    }

    func testAnAlarmPutsAFoldedNoteBackWhereItWas() throws {
        let note = try note()
        note.toggleFold()
        note.window?.setFrameOrigin(CGPoint(x: 100, y: 10))
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 0, width: 260, height: 240))
        note.dismissAlarm()
        XCTAssertEqual(frame(note), CGRect(x: 100, y: 10, width: 260, height: 28))
    }

    func testAFoldedNoteStaysFoldedAfterARestart() throws {
        let note = try note()
        note.toggleFold()
        controller.store.flush()
        let again = AppController(folder: folder, defaults: ownDefaults())
        again.places.screens = { [screen] in [screen] }
        try again.store.load()
        again.changed()
        let copy = try XCTUnwrap(again.windows[note.id])
        XCTAssertEqual([copy.window?.frame.height, copy.wholeFrame.height], [28, 240])
        copy.window?.orderOut(nil)
    }

    func testFitToText() throws {
        let note = try note("one line")
        note.fitToText()
        XCTAssertEqual(frame(note).maxY, 540, "the top stays")
        XCTAssertEqual(frame(note).height, FramePlacement.minimumSize.height)
        let short = frame(note).height
        controller.setText((0..<12).map { "line \($0)" }.joined(separator: "\n"), for: note.id)
        controller.changed()
        note.fitToText()
        XCTAssertGreaterThan(frame(note).height, short + 100)
        XCTAssertEqual(frame(note).height, note.content.fittingHeight, accuracy: 1)
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, frame(note))
    }

    func testFitToTextLeavesNoRoomForTheButtonsOfAnAlarm() throws {
        let note = try note((0..<12).map { "line \($0)" }.joined(separator: "\n"))
        note.fitToText()
        let whole = frame(note)
        note.window?.setFrame(CGRect(x: 100, y: 200, width: 260, height: 340), display: false)
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        note.fitToText()
        XCTAssertEqual(frame(note).height, note.content.fittingHeight, accuracy: 1, "all of it is visible while it rings")
        XCTAssertGreaterThan(frame(note).height, whole.height)
        controller.places.commitMoves()
        XCTAssertEqual(saved(note).frame, whole)
        note.dismissAlarm()
        XCTAssertEqual(frame(note), whole)
    }

    // MARK: Alarms

    func testSnoozeAndRepeat() throws {
        let note = try note(), item = NSMenuItem()
        controller.store.setAlarm(.now - 1, for: note.id)
        item.representedObject = AlarmRepeat.daily
        note.setRepeat(item)
        XCTAssertFalse(note.content.ringingBar.isHidden)
        note.snoozeAlarm()
        XCTAssertTrue(note.content.ringingBar.isHidden)
        XCTAssertEqual(try XCTUnwrap(saved(note).ringsAt).timeIntervalSinceNow, 600, accuracy: 5)
        XCTAssertEqual(saved(note).alarmRepeat, .daily)
    }

    func testMondayToFridayMovesAnAlarmOutOfTheWeekend() throws {
        let note = try note(), item = NSMenuItem()
        let saturday = try XCTUnwrap(Calendar.current.nextDate(
            after: .now, matching: DateComponents(hour: 9, minute: 0, weekday: 7), matchingPolicy: .nextTime))
        controller.store.setAlarm(saturday, for: note.id)
        item.representedObject = AlarmRepeat.weekdays
        note.setRepeat(item)
        XCTAssertEqual(Calendar.current.component(.weekday, from: try XCTUnwrap(saved(note).alarm)), 2)
    }

    // MARK: Which notes are visible

    func testANoteFollowsItsApp() throws {
        let note = try note(), other = try self.note(), item = NSMenuItem()
        item.representedObject = FollowedApp(bundleID: "com.apple.mail", name: "Mail")
        note.setApp(item)
        XCTAssertEqual(saved(note).position, .onTop, "the app would cover it")
        XCTAssertTrue(isVisible(note), "until another app comes to the front")
        controller.visibility.start { [weak controller] in controller?.updateWindows() }
        controller.visibility.cameToFront("com.apple.finder")
        XCTAssertEqual([isVisible(note), isVisible(other)], [false, true])
        controller.visibility.cameToFront("com.apple.mail")
        XCTAssertTrue(isVisible(note))
        controller.visibility.cameToFront("com.apple.finder")
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertTrue(isVisible(note), "an alarm must be seen")
    }

    func testGroups() throws {
        let work = try note(), plain = try note()
        controller.store.update(work.id) { $0.group = "work" }
        controller.preferences.shownGroup = "home"
        controller.visibility.group = "home"
        controller.updateWindows()
        XCTAssertEqual([isVisible(work), isVisible(plain)], [false, true])
        controller.focusChanged(to: .all)
        XCTAssertTrue(isVisible(work), "a Focus for all notes shows all")
        controller.focusChanged(to: .only("work"))
        XCTAssertTrue(isVisible(work), "a Focus is stronger")
        controller.focusChanged(to: nil)
        XCTAssertFalse(isVisible(work))
    }

    func testAnotherGroupHidesNotesThatWereOpenedBefore() throws {
        let home = try note(), used = try note()
        for note in [home, used] { controller.store.update(note.id) { $0.group = "home" } }
        func open() {
            for note in [home, used] { controller.visibility.open(note.id) }
            controller.updateWindows()
        }
        open()
        controller.visibility.isInUse = { $0 == used.id }
        controller.preferences.shownGroup = "work"
        controller.visibility.group = "work"
        controller.updateWindows()
        XCTAssertEqual([isVisible(home), isVisible(used)], [false, true], "not the one that is being written in")
        open()
        controller.visibility.group = "work"
        controller.focusChanged(to: .only("work"))
        XCTAssertTrue(isVisible(home), "the same group is no change")
        controller.focusChanged(to: .all)
        controller.focusChanged(to: .only("work"))
        XCTAssertEqual([isVisible(home), isVisible(used)], [false, true])
    }
}

// MARK: Labels

extension NoteFeaturesTests {
    func testTheRibbonShowsLabelAndAlarm() throws {
        let note = try note()
        XCTAssertNil(note.content.ribbon)
        controller.change(note.id) { $0.label = "important" }
        XCTAssertEqual(note.content.ribbon?.name, "Important")
        XCTAssertFalse(note.content.ribbonView.isHidden)
        controller.store.setAlarm(.now + 3600, for: note.id)
        controller.changed()
        XCTAssertNotNil(note.content.ribbon?.alarm)
        XCTAssertEqual(note.content.ribbon?.color, NoteLabel.standard[1].color)
        controller.change(note.id) {
            $0.label = "deleted"
            $0.setAlarm(nil)
        }
        XCTAssertNil(note.content.ribbon)
        XCTAssertTrue(note.content.ribbonView.isHidden)
    }

    func testAnAlarmOnAnotherDayShowsItsTime() {
        XCTAssertEqual(NoteRibbon(label: nil, alarm: "Thu 31 Dec 18:30", isRinging: false)?.lines, ["⏰ Thu 31 Dec", "18:30"])
        XCTAssertEqual(NoteRibbon(label: NoteLabel.standard[0], alarm: "18:30", isRinging: false)?.lines, ["URGENT", "⏰ 18:30"])
        XCTAssertNil(NoteRibbon(label: nil, alarm: nil, isRinging: false))
    }

    func testAnAlarmAloneHasARibbonThatTurnsRed() throws {
        let note = try note()
        controller.store.setAlarm(.now + 3600, for: note.id)
        controller.changed()
        XCTAssertEqual(note.content.ribbon?.color, NoteLabel.alarmColor)
        controller.store.setAlarm(.now - 1, for: note.id)
        controller.changed()
        XCTAssertEqual(note.content.ribbon?.color, NoteLabel.ringingColor)
    }

    func testClicksOnTheRibbonAndItsButtons() throws {
        let note = try note(), content = note.content
        controller.change(note.id) { $0.label = "urgent" }
        content.layoutSubtreeIfNeeded()
        let top = content.bounds.height
        XCTAssertTrue(content.hitTest(NSPoint(x: 31, y: top - 31)) === content.ribbonView)
        XCTAssertTrue(content.hitTest(NSPoint(x: 10, y: top - 10)) === content.strip, "beside it, the note is dragged")
        XCTAssertTrue(content.hitTest(NSPoint(x: 100, y: top - 100)) === content.scrollView.documentView)
        let hide = content.strip.hideButton.convert(content.strip.hideButton.bounds, to: content)
        XCTAssertGreaterThan(hide.minX, 150, "not under the ribbon")
    }

    func testALabelFromTheMenuSetsItsProperties() throws {
        let labels = controller.preferences.labels
        defer { controller.preferences.labels = labels }
        controller.preferences.labels[0].traits = NoteTraits(position: .onTop, group: "work", isFolded: true)
        let position = controller.preferences.newNotePosition
        defer { controller.preferences.newNotePosition = position }
        controller.preferences.newNotePosition = .normal
        let note = try note(), item = NSMenuItem()
        controller.visibility.group = "home"
        item.representedObject = controller.preferences.labels[0]
        note.setLabel(item)
        XCTAssertEqual(note.window?.level, .floating)
        XCTAssertTrue(note.content.isFolded)
        XCTAssertTrue(isVisible(note), "until the group is changed, to see what was chosen")
        item.representedObject = nil
        note.setLabel(item)
        XCTAssertEqual(saved(note).position, .normal, "as new notes")
        XCTAssertNotEqual(note.window?.level, .floating)
        XCTAssertFalse(note.content.isFolded)
        XCTAssertNil(saved(note).group)
    }

    func testANoteFromBeforeItsLabelHadPropertiesGetsTheDefaultsToo() throws {
        let labels = controller.preferences.labels
        defer { controller.preferences.labels = labels }
        let note = try note(), item = NSMenuItem()
        controller.change(note.id) { ($0.label, $0.position) = (labels[0].id, .onTop) }
        controller.preferences.labels[0].traits.position = .onTop
        note.setLabel(item)
        XCTAssertEqual(saved(note).position, .desktop)
    }

    func testThatIsAlsoSoWhenTheLabelIsDeletedButOnlyOnce() throws {
        let labels = controller.preferences.labels
        defer { controller.preferences.labels = labels }
        let note = try note()
        controller.change(note.id) { ($0.label, $0.position) = (labels[0].id, .onTop) }
        controller.preferences.labels[0].traits.position = .onTop
        controller.preferences.labels.removeFirst()
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .desktop)
        controller.change(note.id) { $0.position = .onTop }
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .onTop, "chosen by the user since")
        // Restored and deleted once more.
        controller.preferences.restoreLabels()
        controller.takeBackDeletedLabels()
        controller.preferences.labels[0].traits.position = .onTop
        controller.preferences.labels.removeFirst()
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .desktop)
    }

    /// As when the settings could not be read, or are those of another Mac.
    func testALabelThatIsOnlyMissingKeepsItsProperties() throws {
        let note = try note()
        var missing = NoteLabel(name: "Client", color: .yellow)
        missing.traits.position = .onTop
        controller.change(note.id) { $0.setLabel(missing, defaults: controller.preferences.noteDefaults, now: .now) }
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .onTop)
    }

    func testDeletingALabelTakesItsPropertiesBack() throws {
        let labels = controller.preferences.labels
        defer { controller.preferences.labels = labels }
        controller.preferences.labels = NoteLabel.standard
        controller.preferences.labels[0].traits.position = .onTop
        let note = try note(), other = try self.note(), item = NSMenuItem()
        item.representedObject = controller.preferences.labels[0]
        note.setLabel(item)
        controller.change(other.id) { $0.label = "deleted long ago" }
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .onTop)
        // Also when the deletion itself was not noticed, such as for a note that could not be read then.
        let label = controller.preferences.labels.removeFirst()
        controller.takeBackDeletedLabels()
        XCTAssertEqual(saved(note).position, .desktop)
        XCTAssertEqual(saved(note).label, label.id, "it has its ribbon again when the label is restored")
        XCTAssertEqual(saved(other).label, "deleted long ago")
    }

    func testAFoldedNoteSaysItsLabelInTheStrip() throws {
        let note = try note("Trip")
        controller.change(note.id) { $0.label = "urgent" }
        note.toggleFold()
        XCTAssertTrue(note.content.ribbonView.isHidden)
        XCTAssertEqual(note.content.strip.labelText, " URGENT   Trip")
    }

    // MARK: Tidy up

    func testTidyUpAndUndo() throws {
        let notes = try (0..<4).map { try note("\($0)", at: CGRect(x: 100 + 10 * $0, y: 300 + 10 * $0, width: 260, height: 240)) }
        let before = notes.map(frame)
        controller.tidyNotes(nil)
        for (index, one) in notes.enumerated() {
            for other in notes[(index + 1)...] { XCTAssertFalse(frame(one).intersects(frame(other))) }
        }
        XCTAssertEqual(notes.map { saved($0).frame }, notes.map { Optional(frame($0)) })
        controller.hide(notes[0].id)
        controller.undoTidy(nil)
        XCTAssertEqual(notes.dropFirst().map(frame), Array(before.dropFirst()))
        controller.places.commitMoves()
        XCTAssertEqual(saved(notes[0]).frame, before[0], "a note that was hidden since goes back too")
        XCTAssertTrue(controller.places.beforeTidy.isEmpty)
    }

    func testTidyUpTakesNotesThatAreHalfOutOfSight() throws {
        let note = try note(at: CGRect(x: -150, y: 300, width: 260, height: 240))
        XCTAssertEqual(frame(note).minX, -150)
        controller.tidyNotes(nil)
        XCTAssertTrue(screen.contains(frame(note)))
    }

    func testNotesMadeAfterTidyUpCanBeTidiedToo() throws {
        func menu() -> [String] { StatusMenu.tidyItems(for: controller).map { ($0.isEnabled ? "" : "-") + $0.title } }
        XCTAssertEqual(menu(), ["-Tidy Up Notes"])
        let old = try note(), place = frame(old)
        XCTAssertEqual(menu(), ["Tidy Up Notes"])
        controller.tidyNotes(nil)
        XCTAssertEqual(menu(), ["Undo Tidy Up"])
        let new = try note(at: CGRect(x: 20, y: 500, width: 260, height: 240)), newPlace = frame(new)
        XCTAssertEqual(menu(), ["Tidy Up Notes", "Undo Tidy Up"])
        controller.tidyNotes(nil)
        XCTAssertFalse(frame(old).intersects(frame(new)))
        XCTAssertEqual(menu(), ["Undo Tidy Up"])
        controller.undoTidy(nil)
        XCTAssertEqual([frame(old), frame(new)], [place, newPlace], "both where the user had them")
        XCTAssertEqual(menu(), ["Tidy Up Notes"])
    }
}
