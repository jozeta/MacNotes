import Foundation
import XCTest
@testable import MacNotesCore

/// What a label does to the notes it is given to.
@MainActor
final class LabelTraitsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let blue = RGB(hex: 0x336699)

    private func note() -> Note { Note(id: "a", text: "a", created: now, modified: now) }

    private func label(_ id: String = "own", alarm: AlarmPreset? = nil, _ change: (inout NoteTraits) -> Void = { _ in }) -> NoteLabel {
        var label = NoteLabel(id: id, name: id, color: .yellow)
        change(&label.traits)
        label.alarm = alarm
        return label
    }

    private var full: NoteLabel {
        label("full", alarm: .in1Hour) {
            $0 = NoteTraits(position: .onTop, color: blue, group: .work, isPinned: true, isFolded: true)
        }
    }

    func testALabelSetsItsPropertiesAndTheNextOneTakesThemBack() {
        var note = note()
        note.setLabel(full, now: now)
        XCTAssertEqual(note.label, "full")
        XCTAssertEqual(NoteTraits(note), full.traits)
        XCTAssertEqual(note.alarm, now + 3600)
        note.setLabel(label("other") { $0.isPinned = true }, now: now)
        XCTAssertEqual(NoteTraits(note), NoteTraits(position: .desktop, color: .yellow, group: nil, isPinned: true, isFolded: false))
        note.setLabel(nil, now: now)
        XCTAssertNil(note.label)
        XCTAssertFalse(note.isPinned)
        XCTAssertNotNil(note.alarm, "an alarm is never removed")
    }

    func testWhatTheUserChangedSinceStays() {
        var note = note()
        note.setLabel(full, now: now)
        note.color = RGB(hex: 0x00FF00)
        note.position = .normal
        note.group = .home
        note.setLabel(nil, now: now)
        XCTAssertEqual(
            NoteTraits(note), NoteTraits(position: .normal, color: RGB(hex: 0x00FF00), group: .home, isPinned: false, isFolded: false))
    }

    func testTheSameLabelTwiceDoesNotForgetWhatWasThereBefore() {
        var note = note()
        note.setLabel(full, now: now)
        note.setLabel(full, now: now)
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .desktop)
        XCTAssertEqual(note.color, .yellow)
    }

    func testAnAlarmThatIsSetStays() {
        var note = note()
        note.setAlarm(now + 60)
        note.setLabel(full, now: now)
        XCTAssertEqual(note.alarm, now + 60)
    }

    func testANoteThatFollowsAnAppStaysAboveIt() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        note.setLabel(label { $0.position = .normal }, now: now)
        XCTAssertEqual(note.position, .normal)
        note.setLabel(label { $0.position = .desktop }, now: now)
        XCTAssertEqual(note.position, .onTop)
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .onTop)
        note.follow(nil)
        XCTAssertEqual(note.position, .desktop)
    }

    func testANoteTheUserPutBehindItsAppGoesBackThere() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        (note.position, note.isOnTopForApp) = (.desktop, false)
        note.setLabel(label { $0.position = .normal }, now: now)
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .desktop)
        XCTAssertFalse(note.isOnTopForApp)
        note.setLabel(label { $0.position = .normal }, now: now)
        note.follow(FollowedApp(bundleID: "com.apple.Notes", name: "Notes"))
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .onTop, "that was for another app")
    }

    func testStickToDesktopLeavesANoteBehindItsApp() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        (note.position, note.isOnTopForApp) = (.desktop, false)
        for label in [label { $0.position = .desktop }, nil] {
            note.setLabel(label, now: now)
            XCTAssertEqual(note.position, .desktop)
            XCTAssertFalse(note.isOnTopForApp)
        }
    }

    func testANotePutBehindItsAppAfterTheLabelStaysThere() {
        var note = note()
        note.position = .normal
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        note.setLabel(label { $0.position = .desktop }, now: now)
        (note.position, note.isOnTopForApp) = (.desktop, false)
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .desktop)
        XCTAssertFalse(note.isOnTopForApp)
    }

    func testAnAppWithANewNameIsTheSameApp() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        (note.position, note.isOnTopForApp) = (.desktop, false)
        note.setLabel(label { $0.position = .normal }, now: now)
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Post"))
        note.setLabel(nil, now: now)
        XCTAssertEqual(note.position, .desktop)
    }

    func testEverythingIsSaved() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let id = first.create(text: "a", color: .yellow, position: .desktop).id
        first.update(id) { $0.setLabel(full, now: now) }
        let copy = try XCTUnwrap(first.duplicate(id)).id
        first.flush()
        let later = try fixture.loadedStore()
        for one in [id, copy] {
            later.update(one) { $0.setLabel(nil, now: now) }
            XCTAssertEqual(later.notes.first { $0.id == one }?.position, .desktop)
            XCTAssertEqual(later.notes.first { $0.id == one }?.color, .yellow)
        }
    }

    func testLabelsFromBeforeAndFromLaterVersionsCanBeRead() throws {
        let decoder = JSONDecoder()
        let saved = try JSONEncoder().encode(full)
        XCTAssertEqual(try decoder.decode(NoteLabel.self, from: saved), full)
        let color = try XCTUnwrap(String(bytes: JSONEncoder().encode(RGB.yellow), encoding: .utf8))
        let old = try decoder.decode(NoteLabel.self, from: Data(#"{"id":"a","name":"A","color":\#(color)}"#.utf8))
        XCTAssertEqual(old, NoteLabel(id: "a", name: "A", color: .yellow))
        let odd = #"{"id":"a","name":"A","color":\#(color),"alarm":99,"traits":{"position":"sideways","group":"later","isPinned":true}}"#
        let later = try decoder.decode(NoteLabel.self, from: Data(odd.utf8))
        XCTAssertEqual(later.traits, NoteTraits(isPinned: true))
        XCTAssertNil(later.alarm)
    }
}
