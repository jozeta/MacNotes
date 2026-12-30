import XCTest
@testable import MacNotesCore

final class LinkPolicyTests: XCTestCase {
    func testWebAndMailLinksMayOpen() {
        for link in ["https://a.se/x?y=1", "http://a.se", "HTTPS://A.SE", "mailto:a@example.com"] {
            XCTAssertNotNil(LinkPolicy.openableURL(link), link)
        }
    }

    func testEverythingElseIsRefused() {
        for link in [
            "file:///etc/passwd", "javascript:alert(1)", "x-apple.systempreferences:", "a.se", "", "/Applications", "https:", "ssh://a.se",
        ] {
            XCTAssertNil(LinkPolicy.openableURL(link), link)
        }
    }
}
