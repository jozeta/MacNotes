import XCTest
@testable import MacNotesCore

final class DateOfferTests: XCTestCase {
    private let calendar = Calendar.current

    private func time(_ text: String, now: Date = .now) -> String? {
        DateOffer.find(in: text, now: now).map { offer in
            let today = calendar.startOfDay(for: now)
            let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: offer.date)).day ?? 0
            let parts = calendar.dateComponents([.hour, .minute], from: offer.date)
            return String(format: "%d %02d:%02d", days, parts.hour ?? 0, parts.minute ?? 0)
        }
    }

    func testDatesWithATime() {
        XCTAssertEqual(time("Call Anna tomorrow 14:00"), "1 14:00")
        XCTAssertEqual(time("**tomorrow** at 12:00"), "1 12:00")
    }

    /// macOS knows English everywhere, and other languages by the region of the Mac.
    func testSwedishDates() throws {
        try XCTSkipUnless(Locale.current.region == .sweden, "The region of this Mac is not Sweden")
        XCTAssertEqual(time("- [ ] Ring Anna i morgon kl 14"), "1 14:00")
    }

    func testADateWithoutATimeIsInTheMorning() {
        XCTAssertEqual(time("Pay the rent tomorrow"), "1 09:00")
    }

    func testNothingIsOffered() {
        for text in [
            "", "version 1.2.3", "buy 12 eggs", "2020-01-05 10:00", "- [x] Call Anna tomorrow 14:00", "`tomorrow 14:00`",
            "[a](https://a.se/2099-01-05)", "2099-01-05 10:00",
        ] { XCTAssertNil(time(text), text) }
        XCTAssertNil(time("tomorrow 14:00", now: .now + 3 * 86400), "it has passed")
    }

    func testTheWordsAreKnown() {
        XCTAssertEqual(DateOffer.find(in: "Call Anna tomorrow 14:00", now: .now)?.words, "tomorrow 14:00")
    }
}
