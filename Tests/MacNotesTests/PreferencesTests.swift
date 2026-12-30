import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class PreferencesTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "macnotes-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testDefaults() {
        let preferences = Preferences(defaults: defaults())
        XCTAssertFalse(preferences.showDockIcon)
        XCTAssertEqual(preferences.trashDays, 30)
        XCTAssertEqual(preferences.noteStyle, .standard)
        XCTAssertEqual(preferences.newNoteColor, .yellow)
        XCTAssertEqual(preferences.newNotePosition, .desktop)
    }

    func testChangesAreKeptAndReported() {
        let defaults = defaults(), preferences = Preferences(defaults: defaults)
        var changes = 0
        preferences.onChange = { changes += 1 }
        let style = NoteStyle(theme: .cartoon, fontName: "Menlo", fontSize: 20, shadow: .strong)
        preferences.showDockIcon = true
        preferences.trashDays = nil
        preferences.noteStyle = style
        preferences.newNoteColor = RGB(hex: 0x123456)
        preferences.newNotePosition = .onTop
        XCTAssertEqual(changes, 5)
        let again = Preferences(defaults: defaults)
        XCTAssertTrue(again.showDockIcon)
        XCTAssertNil(again.trashDays)
        XCTAssertEqual(again.noteStyle, style)
        XCTAssertEqual(again.newNoteColor, RGB(hex: 0x123456))
        XCTAssertEqual(again.newNotePosition, .onTop)
    }

    func testInvalidValuesGiveTheDefaults() {
        let defaults = defaults()
        defaults.set("nonsense", forKey: "noteStyle")
        defaults.set(-4, forKey: "trashDays")
        defaults.set(Data("{}".utf8), forKey: "newNotePosition")
        let preferences = Preferences(defaults: defaults)
        XCTAssertEqual(preferences.noteStyle, .standard)
        XCTAssertEqual(preferences.trashDays, 30)
        XCTAssertEqual(preferences.newNotePosition, .desktop)
    }
}
