import XCTest
@testable import MacNotesCore

final class RichTextTests: XCTestCase {
    private func fromHTML(_ html: String) -> String? { RichText.lines(html: html).map(RichText.markdown) }

    func testHTMLBecomesMarkdown() {
        for (html, markdown) in [
            ("<p>a <b>bold</b> and <i>italic</i> word</p>", "a **bold** and *italic* word"),
            ("<h2><b>Title</b></h2><p>text</p>", "## Title\ntext"),
            ("<ul><li>one</li><li>two<ul><li>deep</li></ul></li></ul>", "- one\n- two\n  - deep"),
            ("<ol><li>one</li><li><p>two</p></li></ol>", "1. one\n2. two"),
            ("<a href=\"https://example.com/a_(b)\">site</a>", "[site](https://example.com/a_(b))"),
            ("<a href=\"javascript:alert(1)\">bad</a>", "bad"),
            ("<a href=\"file:///etc/passwd\">bad</a>", "bad"),
            ("<p><s>old</s> <mark>new</mark> <code>x = 1</code></p>", "~~old~~ ==new== `x = 1`"),
            ("<b>all <i>both</i></b>", "**all *both***"),
            ("<b>word </b>next", "**word** next"),
            ("<ul><li><input type=\"checkbox\" checked> done</li></ul>", "- [x] done"),
            ("a<br>b", "a\nb"),
            ("<div>a</div><div><br></div><div>b</div>", "a\n\nb"),
            ("<b style=\"font-weight:normal\"><span style=\"font-weight:700\">bold</span> not</b>", "**bold** not"),
            ("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table>", "a\tb\nc\td"),
            ("<pre>a\n  b</pre>", "a\n  b"),
            ("<script>evil()</script><style>p{}</style>å ä &amp; ö", "å ä & ö"),
        ] {
            XCTAssertEqual(fromHTML(html), markdown, html)
        }
    }

    func testTextThatLooksLikeMarkdownStaysText() {
        for text in ["2 * 3 * 4", "snake_case_name", "a # b", "100 = 100"] {
            XCTAssertEqual(RichText.markdown([RichLine(runs: [RichRun(text)])]), text)
        }
        for text in ["*not italic*", "# not a heading", "- not a list", "1. not a number", "a [b](https://c.org) d", "`x`"] {
            let markdown = RichText.markdown([RichLine(runs: [RichRun(text)])])
            XCTAssertEqual(MarkdownStyler.spans(in: markdown), [], markdown)
        }
    }

    func testMarkdownSurvivesTheWayThroughHTML() {
        let markdown = """
        # Title
        plain **bold *both*** ~~old~~ ==new== `code` [site](https://example.com)

        - one
          - deep
        - two
        - [ ] open
        - [x] done
        1. first
        2. second
        """
        let lines = RichText.lines(markdown: markdown)
        XCTAssertEqual(RichText.markdown(lines), markdown)
        XCTAssertEqual(RichText.lines(html: RichText.html(lines)).map(RichText.markdown), markdown)
    }

    func testHTMLIsEscaped() {
        let html = RichText.html(RichText.lines(markdown: "<img src=x onerror=1> & [a](https://e.org/\"x)"))
        XCTAssertFalse(html.contains("<img"))
        XCTAssertFalse(html.contains("/\"x"))
        XCTAssertFalse(RichText.html(RichText.lines(markdown: "[a](javascript:x)")).contains("href"))
    }

    func testStrangeHTML() {
        XCTAssertNil(RichText.lines(html: String(repeating: "x", count: 1_000_001)))
        XCTAssertEqual(RichText.lines(html: "")?.count ?? 0, 0)
        _ = RichText.lines(html: String(repeating: "<b><div>", count: 5000) + "x")
        _ = RichText.lines(html: "<!DOCTYPE a [<!ENTITY x SYSTEM \"file:///etc/hosts\">]><p>&x;</p>").map { lines in
            XCTAssertFalse(RichText.markdown(lines).contains("localhost"))
        }
        XCTAssertFalse(RichText.hasFormatting(RichText.lines(html: "<div style=\"color:red\">let a = 1</div>") ?? []))
    }
}
