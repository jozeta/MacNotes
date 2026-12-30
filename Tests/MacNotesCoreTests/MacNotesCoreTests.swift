import XCTest
@testable import MacNotesCore

final class MacNotesCoreTests: XCTestCase {
    func testGreeting() {
        XCTAssertEqual(greeting(for: "Johan"), "Hello, Johan!")
    }
}
