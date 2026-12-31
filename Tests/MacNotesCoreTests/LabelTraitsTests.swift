import Foundation
import XCTest
@testable import MacNotesCore

private extension NoteTraits {
    /// As the note is now.
    init(_ note: Note) {
        self.init(
            position: note.chosenPosition, color: note.color, group: note.group, isPinned: note.isPinned, isFolded: note.isFolded)
    }
}

/// What a label does to the notes it is given to.
@MainActor
final class LabelTraitsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let blue = RGB(hex: 0x336699)

    /// Not the same as those of `note()`.
    private let defaults = NoteTraits(position: .normal, color: RGB(hex: 0xABCDEF))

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
        note.setLabel(full, defaults: defaults, now: now)
        XCTAssertEqual(note.label, "full")
        XCTAssertEqual(NoteTraits(note), full.traits)
        XCTAssertEqual(note.alarm, now + 3600)
        note.setLabel(label("other") { $0.isPinned = true }, defaults: defaults, now: now)
        XCTAssertEqual(NoteTraits(note), NoteTraits(position: .normal, color: defaults.color, isPinned: true, isFolded: false))
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertNil(note.label)
        XCTAssertFalse(note.isPinned)
    }

    func testWhatTheLabelDidNotSetStays() {
        var note = note()
        note.color = blue
        note.group = .home
        note.setLabel(label { $0.position = .onTop }, defaults: defaults, now: now)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(NoteTraits(note), NoteTraits(position: .normal, color: blue, group: .home, isPinned: false, isFolded: false))
    }

    /// Such as a note that was on top already, or got its label before the label had properties.
    func testANoteThatWasAlreadyLikeItsLabelGetsTheDefaults() {
        let onTop = label { $0.position = .onTop }
        var note = note()
        note.position = .onTop
        note.setLabel(onTop, defaults: defaults, now: now)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .normal)
        note.setLabel(label(), defaults: defaults, now: now)
        note.position = .onTop
        note.setLabel(nil, replacing: onTop, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .normal)
    }

    func testPropertiesTheLabelGotLaterAreResetToo() {
        var note = note()
        note.position = .onTop
        note.setLabel(label(alarm: .in1Hour) { $0.color = blue }, defaults: defaults, now: now)
        note.setLabel(nil, replacing: label { $0 = NoteTraits(position: .onTop, color: .yellow) }, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .normal)
        XCTAssertEqual(note.color, defaults.color, "the label has set the colour it had then")
    }

    func testTheAlarmOfTheLabelGoesWithIt() {
        let alarming = label(alarm: .in1Hour)
        var note = note()
        note.setLabel(alarming, defaults: defaults, now: now)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertNil(note.alarm)
        let changes: [(inout Note) -> Void] = [
            { $0.setAlarm(self.now + 60) }, { $0.alarmRepeat = .daily }, { $0.snoozedUntil = self.now + 4000 },
        ]
        for change in changes {
            note.setLabel(alarming, defaults: defaults, now: now)
            change(&note)
            note.setLabel(nil, defaults: defaults, now: now)
            XCTAssertNotNil(note.alarm, "the user has changed it")
            note.setAlarm(nil)
        }
    }

    func testWhatTheUserChangedSinceStays() {
        var note = note()
        note.setLabel(full, defaults: defaults, now: now)
        note.color = RGB(hex: 0x00FF00)
        note.position = .normal
        note.group = .home
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(
            NoteTraits(note), NoteTraits(position: .normal, color: RGB(hex: 0x00FF00), group: .home, isPinned: false, isFolded: false))
    }

    func testTheSameLabelTwice() {
        var note = note()
        note.setLabel(full, defaults: defaults, now: now)
        note.setLabel(full, defaults: defaults, now: now)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .normal)
        XCTAssertEqual(note.color, defaults.color)
    }

    func testChoosingTheSameLabelAgainDoesNotPostponeItsAlarm() {
        var note = note()
        note.setLabel(full, defaults: defaults, now: now)
        note.setLabel(full, defaults: defaults, now: now + 3000)
        XCTAssertEqual(note.alarm, now + 3600)
        note.setLabel(nil, defaults: defaults, now: now + 3000)
        XCTAssertNil(note.alarm)
    }

    func testAnAlarmTheUserSetsAtTheTimeOfTheLabelStays() {
        var note = note()
        note.setLabel(full, defaults: defaults, now: now)
        note.setAlarm(nil)
        note.setAlarm(now + 3600)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(note.alarm, now + 3600)
    }

    /// Without it 0.4.0 could not read any note.
    func testWhatIsSavedCanBeReadByTheVersionBefore() throws {
        struct Earlier: Decodable { let set, before: NoteTraits }
        var note = note()
        note.setLabel(full, defaults: defaults, now: now)
        XCTAssertEqual(try JSONDecoder().decode(Earlier.self, from: JSONEncoder().encode(note.labelChange)).set, full.traits)
    }

    func testAnAlarmThatIsSetStays() {
        var note = note()
        note.setAlarm(now + 60)
        note.setLabel(full, defaults: defaults, now: now)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(note.alarm, now + 60)
    }

    func testANoteThatFollowsAnAppStaysAboveIt() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        note.setLabel(label { $0.position = .normal }, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .normal)
        note.setLabel(label { $0.position = .desktop }, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .onTop)
        note.setLabel(nil, defaults: NoteTraits(position: .desktop), now: now)
        XCTAssertEqual(note.position, .onTop)
        note.follow(nil)
        XCTAssertEqual(note.position, .desktop)
    }

    func testStickToDesktopLeavesANoteBehindItsApp() {
        var note = note()
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        (note.position, note.isOnTopForApp) = (.desktop, false)
        for label in [label { $0.position = .desktop }, nil] {
            note.setLabel(label, defaults: defaults, now: now)
            XCTAssertEqual(note.position, .desktop)
            XCTAssertFalse(note.isOnTopForApp)
        }
    }

    func testANotePutBehindItsAppAfterTheLabelStaysThere() {
        var note = note()
        note.position = .normal
        note.follow(FollowedApp(bundleID: "com.apple.mail", name: "Mail"))
        note.setLabel(label { $0.position = .desktop }, defaults: defaults, now: now)
        (note.position, note.isOnTopForApp) = (.desktop, false)
        note.setLabel(nil, defaults: defaults, now: now)
        XCTAssertEqual(note.position, .desktop)
        XCTAssertFalse(note.isOnTopForApp)
    }

    func testEverythingIsSaved() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let id = first.create(text: "a", color: .yellow, position: .desktop).id
        first.update(id) { $0.setLabel(full, defaults: defaults, now: now) }
        let copy = try XCTUnwrap(first.duplicate(id)).id
        first.flush()
        let later = try fixture.loadedStore()
        for one in [id, copy] {
            later.update(one) { $0.setLabel(nil, defaults: defaults, now: now) }
            XCTAssertEqual(later.notes.first { $0.id == one }?.position, .normal)
            XCTAssertNil(later.notes.first { $0.id == one }?.alarm)
            XCTAssertEqual(later.notes.first { $0.id == one }?.color, defaults.color)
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
