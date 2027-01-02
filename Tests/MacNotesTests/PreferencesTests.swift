import MacNotesCore
import ServiceManagement
import SwiftUI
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

    func testManyLabelsFitOnASmallScreen() {
        let defaults = UserDefaults(suiteName: "macnotes-many-labels")!
        defer { defaults.removePersistentDomain(forName: "macnotes-many-labels") }
        let preferences = Preferences(defaults: defaults)
        func height() -> CGFloat {
            let view = LabelSettings(preferences: preferences, chooseColor: { _ in }, openLabel: "urgent")
            let host = NSHostingController(rootView: view.frame(width: 480).fixedSize(horizontal: false, vertical: true))
            host.view.layoutSubtreeIfNeeded()
            return host.view.fittingSize.height
        }
        let few = height()
        for _ in 0..<20 { preferences.addLabel() }
        XCTAssertGreaterThan(height(), 400)
        XCTAssertLessThanOrEqual(height(), 640)
        XCTAssertLessThanOrEqual(few, height())
    }

    func testTheStyleSettingsFitOnASmallScreen() {
        let view = StyleSettings(preferences: Preferences(defaults: defaults()), chooseColor: {})
        let host = NSHostingController(rootView: view.frame(width: 480).fixedSize(horizontal: false, vertical: true))
        host.view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.view.fittingSize.height, 400)
        XCTAssertLessThanOrEqual(host.view.fittingSize.height, 640)
    }

    func testTheGeneralSettingsFitOnASmallScreen() {
        struct Login: LoginService {
            let status = SMAppService.Status.requiresApproval // with the longest message
            func register() {}
            func unregister() {}
        }
        let view = GeneralSettings(
            preferences: Preferences(defaults: ownDefaults()), loginItem: LoginItem(service: Login(), isInstalled: true),
            notesFolder: URL(filePath: "/"))
        let host = NSHostingController(rootView: view.frame(width: 480).fixedSize(horizontal: false, vertical: true))
        host.view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.view.fittingSize.height, 400)
        XCTAssertLessThanOrEqual(host.view.fittingSize.height, 640)
    }

    func testRestoringLabelsKeepsTheirProperties() {
        let defaults = UserDefaults(suiteName: "macnotes-restored-labels")!
        defer { defaults.removePersistentDomain(forName: "macnotes-restored-labels") }
        let preferences = Preferences(defaults: defaults)
        preferences.labels[0].traits.position = .onTop
        preferences.labels[0].alarm = .in1Hour
        let urgent = preferences.labels[0]
        preferences.labels.removeLast()
        preferences.restoreLabels()
        XCTAssertEqual(preferences.labels.map(\.id), NoteLabel.standard.map(\.id))
        XCTAssertEqual(preferences.labels[0], urgent)
    }

    func testALabelIsNotBothThereAndDeleted() throws {
        let defaults = UserDefaults(suiteName: "macnotes-deleted-labels")!
        defer { defaults.removePersistentDomain(forName: "macnotes-deleted-labels") }
        let preferences = Preferences(defaults: defaults)
        var changes = 0
        preferences.onChange = { changes += 1 }
        preferences.labels.removeAll { $0.id == "urgent" || $0.id == "done" }
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(Preferences(defaults: defaults).deletedLabels.map(\.id), ["urgent", "done"])
        // As an earlier version does, which does not know about deleted ones.
        defaults.set(try JSONEncoder().encode([NoteLabel.standard[0]]), forKey: "labels")
        XCTAssertEqual(Preferences(defaults: defaults).deletedLabels.map(\.id), ["done"])
    }

    func testStandardGroupsAreRestoredAsFarAsThereIsRoom() {
        let preferences = Preferences(defaults: ownDefaults()), own = (1...12).map { NoteGroup(name: "Own \($0)") }
        for (count, restored) in [(10, ["work", "home"]), (11, ["work"]), (12, [])] {
            preferences.groups = Array(own.prefix(count))
            preferences.restoreGroups()
            XCTAssertEqual(preferences.groups.map(\.id), restored + own.prefix(count).map(\.id))
        }
        // One that is there gets its name back, and needs no room.
        preferences.groups = own.prefix(11) + [NoteGroup(id: "home", name: "Cottage")]
        preferences.restoreGroups()
        XCTAssertEqual(preferences.groups.map(\.name), ["Home"] + own.prefix(11).map(\.name))
    }

    func testLabelsAreKeptAndCanBeRestored() {
        let defaults = defaults(), preferences = Preferences(defaults: defaults)
        XCTAssertEqual(preferences.labels, NoteLabel.standard)
        preferences.labels.removeAll { $0.id == "urgent" }
        preferences.labels[0].name = "Soon"
        preferences.addLabel()
        XCTAssertEqual(Preferences(defaults: defaults).labels, preferences.labels)
        let own = preferences.labels.last
        preferences.restoreLabels()
        XCTAssertEqual(preferences.labels, NoteLabel.standard + [own].compactMap { $0 })
        for _ in 0..<20 { preferences.addLabel() }
        XCTAssertEqual(preferences.labels.count, NoteLabel.maximumCount)
        preferences.labels = (0..<11).map { NoteLabel(id: "own\($0)", name: "Own", color: .yellow) }
        preferences.restoreLabels()
        XCTAssertEqual(preferences.labels.filter { $0.id.hasPrefix("own") }.count, 11, "own labels are never dropped")
        XCTAssertEqual(preferences.labels.count, NoteLabel.maximumCount)
        preferences.labels = []
        XCTAssertEqual(Preferences(defaults: defaults).labels, [], "deleting all is a choice")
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
