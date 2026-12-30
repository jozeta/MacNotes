import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// The colour panel is shared by all notes and the settings.
@MainActor
final class ColorChooserTests: XCTestCase {
    func testAColourGoesOnlyToWhatThePanelWasLastOpenedFor() {
        let chooser = ColorChooser(), panel = NSColorPanel.shared
        var note: [RGB] = [], setting: [RGB] = []
        chooser.begin(current: .yellow, noteID: "a") { note.append($0) }
        XCTAssertEqual(chooser.noteID, "a")
        panel.color = NSColor(RGB(hex: 0x336699))
        chooser.colorChosen(panel)
        XCTAssertEqual(note.last, RGB(hex: 0x336699))

        let count = note.count
        chooser.begin(current: .yellow, noteID: nil) { setting.append($0) }
        XCTAssertNil(chooser.noteID)
        panel.color = NSColor(RGB(hex: 0x996633))
        chooser.colorChosen(panel)
        XCTAssertEqual(note.count, count)
        XCTAssertEqual(setting.last, RGB(hex: 0x996633))
    }

    func testNothingChangesAfterThePanelIsClosed() {
        let chooser = ColorChooser()
        var chosen = 0
        chooser.begin(current: .yellow, noteID: "a") { _ in chosen += 1 }
        chosen = 0
        chooser.end()
        chooser.colorChosen(NSColorPanel.shared)
        XCTAssertEqual(chosen, 0)
        XCTAssertNil(chooser.noteID)
    }
}
