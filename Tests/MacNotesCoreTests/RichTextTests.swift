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
            ("<strong><em>Note</em>: be careful</strong> here", "***Note*: be careful** here"),
            ("<i><b>Note</b>: be careful</i> here", "***Note**: be careful* here"),
            ("<b>bold</b><i>italic</i><b>bold</b>", "**bold***italic***bold**"),
            ("a<br>b", "a\nb"),
            ("<div>a</div><div><br></div><div>b</div>", "a\n\nb"),
            ("<b style=\"font-weight:normal\"><span style=\"font-weight:700\">bold</span> not</b>", "**bold** not"),
            ("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table>", "a\tb\nc\td"),
            ("<pre>a\n  b</pre>", "a\n  b"),
            ("<script>evil()</script><style>p{}</style>å ä &amp; ö", "å ä & ö"),
            ("<a href=\"https://e.org/#n1\">[1]</a>", "[\\[1\\]](https://e.org/#n1)"),
            ("5*3 is <b>15</b> and 2*4 is 8", "5\\*3 is **15** and 2\\*4 is 8"),
            ("a_b <b>c</b> 2*4", "a_b **c** 2*4"),
            ("<ul><li>a</li><ul><li>nested</li></ul><li>b</li></ul>", "- a\n  - nested\n- b"),
            ("<ol><li>a</li><ul><li>nested</li></ul><li>b</li></ol>", "1. a\n  - nested\n2. b"),
            ("<ol><li>one<br>more</li><li>two</li></ol><p>x</p><ol><li>new</li></ol>", "1. one\nmore\n2. two\nx\n1. new"),
            ("<ol start=\"4\"><li>four</li></ol>", "4. four"),
            ("<table><tr><td><p>a</p></td> <td><p><b>b</b></p></td></tr></table>", "a\t**b**"),
            ("<table><tr><td><p>One <b>x</b>.</p><p>Two.</p>Three<br>Four</td></tr></table>", "One **x**.\nTwo.\nThree\nFour"),
            ("<table><tr><td>a<br>b</td><td><b>c</b></td></tr></table>", "a b\t**c**"),
            ("<table><tr><td>a<br>b<br>c<br>d</td><td><b>e</b></td></tr></table>", "a\nb\nc\nd\n**e**"),
            ("<ul><li><code style=\"font-family: monospace\">npm test</code></li></ul>", "- `npm test`"),
            ("<table><tr><td><b>x</b></td><td>a<br>b<br>c<br>d</td><td>y</td></tr></table>", "**x**\na\nb\nc\nd\ny"),
            ("<ul><li><table><tr><td><p>One</p><p>Two</p></td></tr></table></li></ul>", "- One\nTwo"),
            ("<table><tr><td></td><td> <b>b</b></td></tr></table>", "\t**b**"),
            ("<table><tr><td><ul><li>in a page</li></ul></td><td>side</td></tr></table>", "- in a page\nside"),
        ] {
            XCTAssertEqual(fromHTML(html), markdown, html)
        }
    }

    func testCodeFromAnEditorIsNotFormatting() {
        let code = "<div style=\"font-family: Menlo, monospace\"><span>x = a *b* c </span><i style=\"font-style: italic\">// note</i></div>"
        XCTAssertFalse(RichText.hasFormatting(RichText.lines(html: code) ?? []))
        let block = "<pre style=\"font-family: monospace\"><code>let a = 1\nlet b = <i>2</i></code></pre>"
        XCTAssertFalse(RichText.hasFormatting(RichText.lines(html: block) ?? []))
        XCTAssertEqual(fromHTML("<p>use <code style=\"font-family: monospace\">ls</code></p>"), "use `ls`")
    }

    func testAVeryWideTableIsReadQuickly() {
        let html = "<table><tr>" + String(repeating: "<td>a<br>b", count: 20_000) + "</tr></table>"
        let start = ContinuousClock.now
        XCTAssertNotNil(RichText.lines(html: html))
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(5) * slowness)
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

    /// Every way to style three words, with and without spaces between them.
    func testStyledTextLooksTheSameAsMarkdown() {
        let styles: [RichStyle] = [[], .bold, .italic, [.bold, .italic]]
        for first in styles {
            for second in styles {
                for third in styles {
                    let runs = [RichRun("one ", first), RichRun("two", second), RichRun(" three", third)]
                    let markdown = RichText.markdown([RichLine(runs: runs)])
                    let look = { (runs: [RichRun]) in
                        runs.flatMap { run in run.text.filter { $0 != " " }.map { RichRun(String($0), run.style) } }
                    }
                    XCTAssertEqual(look(RichText.lines(markdown: markdown)[0].runs), look(runs), markdown)
                }
            }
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

    /// Each level of a list can be indented by any number of spaces.
    func testItemsWithTheSameIndentationAreInTheSameList() {
        func html(_ markdown: String) -> String {
            RichText.html(RichText.lines(markdown: markdown)).replacingOccurrences(of: "<meta charset=\"utf-8\">", with: "")
        }
        let nested = "<ul><li>a<ul><li>b</li><li>c</li></ul></li><li>d</li></ul>"
        for indent in ["  ", "   ", "    ", "        ", "\t"] {
            XCTAssertEqual(html("- a\n\(indent)- b\n\(indent)- c\n- d"), nested, indent.debugDescription)
        }
        XCTAssertEqual(html("    - a\n    - b"), "<ul><li>a</li><li>b</li></ul>")
        XCTAssertEqual(
            html("- a\n    - b\n        - c\n    - d"), "<ul><li>a<ul><li>b<ul><li>c</li></ul></li><li>d</li></ul></li></ul>")
        XCTAssertEqual(html("- a\n        - b\n    - c"), "<ul><li>a<ul><li>b</li></ul><ul><li>c</li></ul></li></ul>")
        XCTAssertEqual(html("- a\n    1. b\n    - c"), "<ul><li>a<ol><li>b</li></ol><ul><li>c</li></ul></li></ul>")
    }

    /// ⌃Return and other apps end a line with other characters than Return does.
    func testEveryKindOfLineBreakEndsALine() {
        for end in ["\n", "\r\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"] {
            let lines = RichText.lines(markdown: "Hello\(end)- item **x**\(end)\(end)b\(end)")
            XCTAssertEqual(RichText.markdown(lines), "Hello\n- item **x**\n\nb\n", end.debugDescription)
            XCTAssertTrue(RichText.html(lines).contains("<div>Hello</div><ul><li>item <b>x</b></li></ul>"))
        }
        XCTAssertEqual(RichText.markdown(RichText.lines(markdown: "")), "")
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
