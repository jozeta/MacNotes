import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NoteMenuTests: XCTestCase {
    private func menu(_ change: (inout Note) -> Void = { _ in }) -> NSMenu {
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        change(&note)
        return NoteMenu.make(for: note, target: nil, now: Date(timeIntervalSince1970: 0))
    }

    private func titles(_ menu: NSMenu?) -> [String] { menu?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }
    private func ticked(_ menu: NSMenu?) -> [String] { menu?.items.filter { $0.state == .on }.map(\.title) ?? [] }

    func testItems() {
        XCTAssertEqual(titles(menu()), [
            "Always on Top", "Stick to Desktop", "Normal Window", "Show Only with App", "Label", "Background", "Group",
            "Fold Note", "Fit to Text", "Lock Note", "Fade When Not in Use",
            "Pin in Library", "Duplicate", "Copy as Markdown", "Hide Note", "Move to Trash",
        ])
    }

    func testThePositionIsTicked() {
        XCTAssertEqual(ticked(menu()), ["Stick to Desktop"])
        XCTAssertEqual(ticked(menu { $0.position = .onTop }), ["Always on Top"])
        XCTAssertEqual(ticked(menu { $0.position = .normal }), ["Normal Window"])
    }

    func testTheAlarmCanBeRemovedOnlyIfThereIsOne() {
        let presets = ["In 15 Minutes", "In 1 Hour", "Tomorrow at 09:00", "Choose Date and Time…"]
        XCTAssertEqual(titles(menu().item(withTitle: "Label")?.submenu?.item(withTitle: "Set Alarm")?.submenu), presets)
        let set = menu { $0.alarm = Date(timeIntervalSince1970: 60) }
        let alarm = set.item(withTitle: "Label")?.submenu?.items.first { $0.title.hasPrefix("Alarm: ") }
        XCTAssertEqual(titles(alarm?.submenu), presets + ["Once", "Every Day", "Monday to Friday", "Every Week", "Remove Alarm"])
    }

    func testTheChosenAppIsListedAlsoWhenItIsNotRunning() {
        let mail = FollowedApp(bundleID: "com.apple.mail", name: "Mail"), safari = FollowedApp(bundleID: "com.apple.Safari", name: "Safari")
        var note = Note(id: "a", text: "a", created: .now, modified: .now)
        note.app = mail
        let apps = NoteMenu.make(for: note, target: nil, now: .now, apps: [safari]).item(withTitle: "Only with Mail")?.submenu
        XCTAssertEqual(titles(apps), ["Any App", "Mail", "Safari"])
        XCTAssertEqual(ticked(apps), ["Mail"])
    }

    func testLabels() {
        let labels = menu { $0.label = "waiting" }.item(withTitle: "Label: Waiting")?.submenu
        XCTAssertEqual(titles(labels), [
            "None", "Urgent", "Important", "In Progress", "Waiting", "Done", "Set Alarm", "Edit Labels…",
        ])
        XCTAssertEqual(ticked(labels), ["Waiting"])
        XCTAssertEqual(ticked(menu { $0.label = "deleted" }.item(withTitle: "Label")?.submenu), ["None"])
    }

    func testAFoldedNoteOffersToUnfold() {
        let items = titles(menu { $0.isFolded = true })
        XCTAssertTrue(items.contains("Unfold Note"))
        XCTAssertFalse(items.contains("Fit to Text"))
    }

    func testBackgrounds() {
        let colors = ["Yellow", "Pink", "Blue", "Green", "Orange", "Grey", "Other Colour…"]
        XCTAssertEqual(titles(menu().item(withTitle: "Background")?.submenu), colors)
        XCTAssertEqual(ticked(menu().item(withTitle: "Background")?.submenu), ["Yellow"])
        let custom = menu { $0.color = RGB(hex: 0x123456) }
        XCTAssertEqual(ticked(custom.item(withTitle: "Background")?.submenu), ["Other Colour…"])
    }
}
