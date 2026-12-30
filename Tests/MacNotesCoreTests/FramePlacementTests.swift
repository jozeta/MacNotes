import XCTest
@testable import MacNotesCore

/// Screen coordinates as in AppKit: y goes up.
final class FramePlacementTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let second = CGRect(x: 1440, y: 0, width: 1000, height: 800)

    func testAFrameOnAMissingScreenMovesOntoTheFirst() {
        let moved = FramePlacement.visible(CGRect(x: 2000, y: 100, width: 260, height: 240), screens: [main])
        XCTAssertTrue(main.contains(moved))
        XCTAssertEqual(moved.size, CGSize(width: 260, height: 240))
    }

    func testAReachableFrameIsUnchanged() {
        for frame in [
            CGRect(x: 1500, y: 100, width: 260, height: 240),
            CGRect(x: -100, y: 100, width: 260, height: 240),
            CGRect(x: 100, y: -200, width: 260, height: 240),
        ] {
            XCTAssertEqual(FramePlacement.visible(frame, screens: [main, second]), frame)
        }
    }

    func testAFrameWithItsTopStripOutOfReachIsMoved() {
        let above = CGRect(x: 100, y: 880, width: 260, height: 240)
        XCTAssertTrue(main.contains(FramePlacement.visible(above, screens: [main])))
    }

    func testAFrameThatIsTooLargeOrTooSmallIsFitted() {
        XCTAssertEqual(FramePlacement.visible(CGRect(x: 0, y: 0, width: 5000, height: 5000), screens: [main]), main)
        XCTAssertEqual(
            FramePlacement.visible(CGRect(x: 10, y: 10, width: 1, height: 1), screens: [main]).size, FramePlacement.minimumSize)
    }

    func testWithoutAScreenTheFrameIsKept() {
        let frame = CGRect(x: 1, y: 2, width: 260, height: 240)
        XCTAssertEqual(FramePlacement.visible(frame, screens: []), frame)
    }

    func testNewNotesStartInTheCentreAndStepAside() {
        let first = FramePlacement.newNote(on: main, after: nil)
        XCTAssertEqual(first, CGRect(x: 590, y: 330, width: 260, height: 240))
        XCTAssertEqual(FramePlacement.newNote(on: main, after: first), first.offsetBy(dx: 24, dy: -24))
    }

    func testNewNotesWrapAtTheEdge() {
        let atEdge = CGRect(x: 1170, y: 10, width: 260, height: 240)
        let next = FramePlacement.newNote(on: main, after: atEdge)
        XCTAssertEqual(next.origin, CGPoint(x: 24, y: 900 - 24 - 240))
    }

    func testANewNoteOnAnotherScreenStartsInItsCentre() {
        let onMain = CGRect(x: 590, y: 330, width: 260, height: 240)
        XCTAssertEqual(FramePlacement.newNote(on: second, after: onMain).midX, second.midX)
    }
}
