import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NotePanelTests: XCTestCase {
    private let desktop = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    func testLevelsAndSpaces() {
        let panel = NotePanel(frame: CGRect(x: 0, y: 0, width: 260, height: 240))
        panel.apply(position: .onTop, raised: false)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        panel.apply(position: .normal, raised: false)
        XCTAssertEqual(panel.level, .normal)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        panel.apply(position: .desktop, raised: false)
        XCTAssertEqual(panel.level, desktop)
        XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .stationary]))
    }

    func testARaisedNoteIsInFrontInEveryPosition() {
        let panel = NotePanel(frame: CGRect(x: 0, y: 0, width: 260, height: 240))
        for position in PositionMode.allCases {
            panel.apply(position: position, raised: true)
            XCTAssertEqual(panel.level, .floating)
            // Also when the user is in a full-screen app, or in another Space than the note.
            XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
            XCTAssertFalse(panel.collectionBehavior.isDisjoint(with: [.canJoinAllSpaces, .moveToActiveSpace]))
        }
        panel.apply(position: .normal, raised: false)
        XCTAssertEqual(panel.collectionBehavior, .canJoinAllSpaces)
    }
}
