import XCTest
@testable import MacNotesCore

final class MarkdownStylerTests: XCTestCase {
    /// The spans as "kind: text", in order.
    private func styled(_ text: String) -> [String] {
        MarkdownStyler.spans(in: text).map { "\($0.kind): \((text as NSString).substring(with: $0.range))" }
    }

    func testExactRanges() {
        XCTAssertEqual(MarkdownStyler.spans(in: "a\nb **c**"), [
            MarkdownSpan(range: NSRange(location: 6, length: 1), kind: .bold),
            MarkdownSpan(range: NSRange(location: 4, length: 2), kind: .symbol),
            MarkdownSpan(range: NSRange(location: 7, length: 2), kind: .symbol),
        ])
    }

    func testHeadings() {
        for level in 1...6 {
            let marker = String(repeating: "#", count: level) + " "
            XCTAssertEqual(styled(marker + "A"), ["heading(\(level)): A", "symbol: \(marker)"])
        }
        XCTAssertEqual(styled("#A"), [])
        XCTAssertEqual(styled("####### A"), [])
    }

    func testInlineStyles() {
        XCTAssertEqual(styled("**b**"), ["bold: b", "symbol: **", "symbol: **"])
        XCTAssertEqual(styled("__b__"), ["bold: b", "symbol: __", "symbol: __"])
        XCTAssertEqual(styled("*i*"), ["italic: i", "symbol: *", "symbol: *"])
        XCTAssertEqual(styled("_i_"), ["italic: i", "symbol: _", "symbol: _"])
        XCTAssertEqual(styled("~~s~~"), ["strikethrough: s", "symbol: ~~", "symbol: ~~"])
        XCTAssertEqual(styled("`c`"), ["code: c", "symbol: `", "symbol: `"])
        XCTAssertEqual(styled("***x***"), ["bold: x", "italic: x", "symbol: ***", "symbol: ***"])
    }

    func testLink() {
        XCTAssertEqual(styled("[t](https://a.se)"), ["link(\"https://a.se\"): t", "symbol: [", "symbol: ](https://a.se)"])
    }

    func testNesting() {
        XCTAssertEqual(styled("**a *b* c**"), ["bold: a *b* c", "symbol: **", "symbol: **", "italic: b", "symbol: *", "symbol: *"])
        XCTAssertEqual(styled("**a *b***"), ["bold: a *b*", "symbol: **", "symbol: **", "italic: b", "symbol: *", "symbol: *"])
        XCTAssertEqual(styled("# **A**"), ["heading(1): **A**", "symbol: # ", "bold: A", "symbol: **", "symbol: **"])
        XCTAssertEqual(styled("- *a*"), ["bullet: -", "italic: a", "symbol: *", "symbol: *"])
    }

    /// As other apps read it: the system has a parser for CommonMark.
    func testBoldAndItalicTogetherAreReadLikeInOtherApps() throws {
        for text in [
            "***a* b**", "***a** b*", "***a* b** c", "***a** b* c", "**a *b***", "*a **b***", "***a***", "**a***b*", "*a***b**",
            "***a**", "***a*", "**a***", "*a***", "***a", "***a* b *c***", "***a** b **c***",
            "x ***a* b** y *c* **d**", "___a_ b__", "___a__ b_", "***Note*: text**", "***a* b", "***a** b", "**un*b***", "***å* 😀**",
        ] {
            var expected: [String] = []
            let parsed = try AttributedString(markdown: text)
            for run in parsed.runs {
                let intent = run.inlinePresentationIntent ?? []
                let look = (intent.contains(.stronglyEmphasized) ? "b" : "") + (intent.contains(.emphasized) ? "i" : "")
                expected += parsed[run.range].characters.map { "\($0)\(look)" }
            }
            let found = RichText.lines(markdown: text)[0].runs.flatMap { run in
                run.text.map { "\($0)" + (run.style.contains(.bold) ? "b" : "") + (run.style.contains(.italic) ? "i" : "") }
            }
            XCTAssertEqual(found, expected, text)
        }
        for text in ["***a **b** c***", "***a *b* c***"] {
            let runs = RichText.lines(markdown: text)[0].runs
            XCTAssertEqual(runs.map(\.text).joined(), "a b c", text)
            XCTAssertTrue(runs.allSatisfy { $0.style == [.bold, .italic] }, text)
        }
    }

    func testThreeSymbolsAreReadQuickly() {
        let start = Date()
        for part in ["***a* ", "***a** ", "***a *b* ", "***a **b ", "***a* **b ", "**a***", "***a", "___a_ ", "***a* b ***c** "] {
            for end in ["", "x**", "x***", String(repeating: "x** ", count: 10_000)] {
                _ = MarkdownStyler.spans(in: String(repeating: part, count: 20_000) + end)
            }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testCodeAndEscapesAreLiteral() {
        XCTAssertEqual(styled("`*a*`"), ["code: *a*", "symbol: `", "symbol: `"])
        XCTAssertEqual(styled("*a `*` b*"), ["italic: a `*` b", "symbol: *", "symbol: *", "code: *", "symbol: `", "symbol: `"])
        XCTAssertEqual(styled("\\*a\\*"), [])
    }

    func testLists() {
        for bullet in ["-", "*", "+"] { XCTAssertEqual(styled("\(bullet) a"), ["bullet: \(bullet)"]) }
        XCTAssertEqual(styled("12. a"), ["number: 12."])
        XCTAssertEqual(styled("\t - a"), ["bullet: -"])
    }

    func testCheckboxes() {
        XCTAssertEqual(styled("- [ ] a"), ["checkbox(false): - [ ]"])
        XCTAssertEqual(styled("  - [ ]"), ["checkbox(false): - [ ]"])
        XCTAssertEqual(styled("- [x] a"), ["checkbox(true): - [x]", "doneItem: a"])
        XCTAssertEqual(styled("- [X] a"), ["checkbox(true): - [X]", "doneItem: a"])
        XCTAssertEqual(styled("- [y] a"), ["bullet: -"])
        XCTAssertEqual(styled("- [ ]a"), ["bullet: -"])
    }

    func testOrdinaryTextIsLeftAlone() {
        for text in ["2 * 3 * 4", "snake_case_name", "**unfinished", "*a", "[t](", "[t]", "a ** b ** c", "****", "``", "-a", "1.a"] {
            XCTAssertEqual(styled(text), [], text)
        }
    }

    func testStylesDoNotCrossLines() {
        XCTAssertEqual(styled("**a\nb**"), [])
    }

    func testEmojiAndWindowsLineEndings() {
        XCTAssertEqual(styled("👩‍👩‍👧 é **b**"), ["bold: b", "symbol: **", "symbol: **"])
        XCTAssertEqual(styled("# A\r\n- [x] b\r\n"), ["heading(1): A", "symbol: # ", "checkbox(true): - [x]", "doneItem: b"])
    }

    func testParsingOneLineGivesTheSameAsParsingEverything() {
        let text = "# A **b**\n- [x] *c*\nd", all = MarkdownStyler.spans(in: text)
        let second = (text as NSString).lineRange(for: NSRange(location: 14, length: 0))
        XCTAssertEqual(
            MarkdownStyler.spans(in: text, range: NSRange(location: 14, length: 0)),
            all.filter { NSLocationInRange($0.range.location, second) })
    }

    func testARangeOutsideTheTextIsIgnored() {
        XCTAssertEqual(MarkdownStyler.spans(in: "**a**", range: NSRange(location: 50, length: 3)), [])
    }

    /// A note like this must not crash the app, which would then crash at every start.
    func testExtremeNestingIsHarmless() {
        let depth = 20000
        let start = Date()
        for (open, close) in [("[", "](https://a.b)"), ("**a *b ", " c* d**"), ("~~a **b ", " c** d~~"), ("*a _b ", " c_ d*")] {
            let text = String(repeating: open, count: depth) + "x" + String(repeating: close, count: depth)
            XCTAssertFalse(MarkdownStyler.spans(in: text).isEmpty)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testLongTextsAreFast() {
        let list = String(repeating: "- [x] some **bold** text\n", count: 8000)
        let openers = String(repeating: "*a [b _c ~~d ", count: 16000)
        let start = Date()
        _ = MarkdownStyler.spans(in: list)
        _ = MarkdownStyler.spans(in: openers)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    func testAddressesWithParentheses() {
        func links(_ text: String) -> [String] {
            MarkdownStyler.spans(in: text).compactMap { if case .link(let address) = $0.kind { address } else { nil } }
        }
        XCTAssertEqual(links("[a](https://e.org/Swift_(bird)) and [b](https://b.c)"), ["https://e.org/Swift_(bird)", "https://b.c"])
        XCTAssertEqual(links("([a](https://b.c))"), ["https://b.c"])
        XCTAssertEqual(links("[a](https://(x [b](https://b.c)"), ["https://b.c"], "one unfinished link does not stop the next")
        XCTAssertEqual(links("see [x](`foo bar`)"), [], "a blank ends an address, also in code")
        XCTAssertEqual(links("[a](https://e.org/a(b) c"), ["https://e.org/a(b"], "not balanced, but still a link")
        let long = "https://e.org/" + String(repeating: "x", count: 5000)
        XCTAssertEqual(links("[a](\(long))"), [long])
        let start = Date()
        _ = MarkdownStyler.spans(in: String(repeating: "[a](x", count: 20000))
        _ = MarkdownStyler.spans(in: String(repeating: "[a](x", count: 20000) + ")")
        _ = MarkdownStyler.spans(in: String(repeating: "[a](x", count: 20000) + " )")
        _ = MarkdownStyler.spans(in: String(repeating: "[a]((x)", count: 20000))
        // A closing parenthesis at the end must not make every unfinished link search the whole line.
        _ = MarkdownStyler.spans(in: String(repeating: "[a](", count: 5000) + " )")
        _ = MarkdownStyler.spans(in: String(repeating: "[a](b ", count: 50000) + ")")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
