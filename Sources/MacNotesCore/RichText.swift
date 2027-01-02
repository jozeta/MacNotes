import Foundation

public struct RichStyle: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let bold = RichStyle(rawValue: 1), italic = RichStyle(rawValue: 2), strikethrough = RichStyle(rawValue: 4)
    public static let highlight = RichStyle(rawValue: 8), code = RichStyle(rawValue: 16)
}

/// Text with one look.
public struct RichRun: Equatable, Sendable {
    public var text: String
    public var style: RichStyle
    public var link: String?

    public init(_ text: String, _ style: RichStyle = [], link: String? = nil) {
        self.text = text
        self.style = style
        self.link = link
    }
}

public struct RichLine: Equatable, Sendable {
    public var style: LineStyle
    /// For checkboxes.
    public var isTicked: Bool
    /// How deep in a list.
    public var level: Int
    /// Of a numbered line. nil counts from the line before.
    public var number: Int?
    public var runs: [RichRun]

    public init(_ style: LineStyle = .plain, isTicked: Bool = false, level: Int = 0, number: Int? = nil, runs: [RichRun]) {
        self.style = style
        self.isTicked = isTicked
        self.level = level
        self.number = number
        self.runs = runs
    }
}

/// Counts numbered lines, level by level. Lines in between do not start a list again, unless they are further out.
public struct NumberCounter {
    private var last: [Int: Int] = [:]

    public init() {}

    public mutating func next(_ line: RichLine) -> Int {
        last = last.filter { $0.key <= line.level }
        guard line.style == .numbered else {
            last[line.level] = nil
            return 0
        }
        let number = line.number ?? (last[line.level] ?? 0) + 1
        last[line.level] = number
        return number
    }
}

/// Formatted text, for the clipboard: between Markdown and what other apps use.
public enum RichText {
    /// Whether anything would be lost as plain text.
    public static func hasFormatting(_ lines: [RichLine]) -> Bool {
        lines.contains { $0.style != .plain || $0.runs.contains { !$0.style.isEmpty || $0.link != nil } }
    }

    /// Of all parts together, in bytes.
    public static let longestLinks = 1_000_000

    /// The address of a link is written again for each of its parts, so a short text with one long link can become gigabytes.
    public static func repeatsLongLinks(_ lines: [RichLine]) -> Bool {
        var bytes = 0
        for line in lines {
            for run in line.runs { bytes += run.link?.utf8.count ?? 0 }
            if bytes > longestLinks { return true }
        }
        return false
    }

    // MARK: To Markdown

    public static func markdown(_ lines: [RichLine]) -> String {
        var numbers = NumberCounter()
        return lines.map { markdown($0, number: numbers.next($0)) }.joined(separator: "\n")
    }

    private static func markdown(_ line: RichLine, number: Int) -> String {
        let marker = switch line.style {
        case .plain: ""
        case .heading(let level): String(repeating: "#", count: level) + " "
        case .bullet: "- "
        case .checkbox: line.isTicked ? "- [x] " : "- [ ] "
        case .numbered: "\(number). "
        }
        var line = line
        // Headings are bold already.
        if case .heading = line.style { line.runs = line.runs.map { RichRun($0.text, $0.style.subtracting(.bold), link: $0.link) } }
        let start = String(repeating: "  ", count: line.level) + marker, wanted = looks(line)
        // Text that only looks like Markdown gets backslashes, as few as possible, because a note shows them.
        var result = ""
        for escaped in ["", "*", "_", "`", "~", "=", "[]", "\\*_`~=[]"] {
            // Bold within italic is not the same as italic within bold when only a part of it is both.
            for symbols in [symbols, italicFirst] {
                result = start + links(line.runs, symbols, escaping: escaped)
                if marker.isEmpty { result = escapedStart(result) }
                if looks(self.line(result)) == wanted { return result }
            }
        }
        return result
    }

    /// Every visible character with its look, to compare what a note would show with what was meant.
    private static func looks(_ line: RichLine) -> [RichRun] {
        line.runs.flatMap { run -> [RichRun] in
            let isLink = run.link.map { LinkPolicy.openableURL($0) != nil } ?? false
            let style = run.text.contains("`") ? run.style.subtracting(.code) : run.style
            return run.text.filter { !$0.isWhitespace && $0 != "\\" }.map { RichRun(String($0), style, link: isLink ? "link" : nil) }
        }
    }

    /// Keeps "# a" or "1. a" at the start of a plain line from becoming a heading or a list.
    private static func escapedStart(_ text: String) -> String {
        var result = text
        switch line(text).style {
        case .plain: break
        case .numbered: if let index = text.firstIndex(of: ".") { result.insert("\\", at: index) }
        default: if let index = text.firstIndex(where: { !$0.isWhitespace }) { result.insert("\\", at: index) }
        }
        return result
    }

    private static func links(_ runs: [RichRun], _ symbols: [(RichStyle, String)], escaping: String) -> String {
        groups(runs, by: \.link).map { group in
            let text = styled(group[...], symbols[...], escaping: escaping)
            guard let link = group[0].link, LinkPolicy.openableURL(link) != nil, !text.allSatisfy(\.isWhitespace) else { return text }
            return wrap(text, "[", "](\(MarkdownEditing.withMatchingParentheses(link)))")
        }
        .joined()
    }

    private static let symbols: [(RichStyle, String)] = [
        (.highlight, "=="), (.strikethrough, "~~"), (.bold, "**"), (.italic, "*"), (.code, "`"),
    ]
    private static let italicFirst = [symbols[0], symbols[1], symbols[3], symbols[2], symbols[4]]

    /// One style after the other, so that parts with several styles are nested and never overlap.
    private static func styled(_ runs: ArraySlice<RichRun>, _ rest: ArraySlice<(RichStyle, String)>, escaping: String) -> String {
        guard let (style, symbol) = rest.first else {
            let text = runs.map(\.text).joined()
            if runs.first?.style.contains(.code) == true, !text.contains("`") { return text }
            return text.map { escaping.contains($0) ? "\\\($0)" : String($0) }.joined()
        }
        return groups(Array(runs)) { $0.style.contains(style) }.map { group in
            let text = styled(group[...], rest.dropFirst(), escaping: escaping)
            guard group[0].style.contains(style), style != .code || !group.contains(where: { $0.text.contains("`") }) else { return text }
            return wrap(text, symbol, symbol)
        }
        .joined()
    }

    private static func groups<Key: Equatable>(_ runs: [RichRun], by key: (RichRun) -> Key) -> [[RichRun]] {
        var result: [[RichRun]] = []
        for run in runs where !run.text.isEmpty {
            if let last = result.last?.first, key(last) == key(run) {
                result[result.count - 1].append(run)
            } else {
                result.append([run])
            }
        }
        return result
    }

    /// Symbols must touch the text they style, so spaces at the ends go outside.
    private static func wrap(_ text: String, _ open: String, _ close: String) -> String {
        guard let first = text.firstIndex(where: { !$0.isWhitespace }), let last = text.lastIndex(where: { !$0.isWhitespace }) else {
            return text
        }
        let end = text.index(after: last)
        let before = String(text[..<first]), middle = String(text[first..<end]), after = String(text[end...])
        return before + open + middle + close + after
    }

    // MARK: From Markdown

    /// With the line breaks that the parser knows, or a marker in the middle of a line would hide what is before it.
    public static func lines(markdown: String) -> [RichLine] {
        let string = markdown as NSString
        var lines: [RichLine] = [], position = 0, isEnded = true
        while position < string.length {
            var next = 0, end = 0
            string.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: position, length: 0))
            lines.append(line(string.substring(with: NSRange(position..<end))))
            (position, isEnded) = (next, end < next)
        }
        // After the last line break there is one more line, which is empty.
        return isEnded ? lines + [line("")] : lines
    }

    /// What the parser found for each character of a line.
    private struct Looks {
        var styles: [RichStyle]
        var links: [String?]
        var isHidden: [Bool]

        init(_ count: Int) {
            styles = Array(repeating: [], count: count)
            links = Array(repeating: nil, count: count)
            isHidden = Array(repeating: false, count: count)
        }

        func isSame(_ first: Int, _ second: Int) -> Bool {
            styles[first] == styles[second] && links[first] == links[second] && isHidden[first] == isHidden[second]
        }

        mutating func add(_ kind: MarkdownSpan.Kind, _ range: Range<Int>) {
            for index in range {
                switch kind {
                case .bold: styles[index].insert(.bold)
                case .italic: styles[index].insert(.italic)
                case .strikethrough: styles[index].insert(.strikethrough)
                case .highlight: styles[index].insert(.highlight)
                case .code: styles[index].insert(.code)
                case .link(let address): links[index] = address
                case .image, .symbol: isHidden[index] = true
                default: break
                }
            }
        }
    }

    private static func line(_ text: String) -> RichLine {
        let string = text as NSString
        var line = RichLine(runs: [])
        var looks = Looks(string.length)
        var start = 0
        for span in MarkdownStyler.spans(in: text) {
            looks.add(span.kind, span.range.location..<NSMaxRange(span.range))
            guard let style = lineStyle(span.kind) else { continue }
            line.style = style
            line.isTicked = span.kind == .checkbox(true)
            if case .heading = style { continue }
            start = min(NSMaxRange(span.range) + 1, string.length)
            if style == .numbered { line.number = Int(string.substring(with: span.range).filter(\.isNumber)) }
            line.level = text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        }
        while start < string.length {
            var end = start + 1
            while end < string.length, looks.isSame(start, end) { end += 1 }
            if !looks.isHidden[start] {
                line.runs.append(RichRun(string.substring(with: NSRange(start..<end)), looks.styles[start], link: looks.links[start]))
            }
            start = end
        }
        return line
    }

    private static func lineStyle(_ kind: MarkdownSpan.Kind) -> LineStyle? {
        switch kind {
        case .heading(let level): .heading(level)
        case .bullet: .bullet
        case .number: .numbered
        case .checkbox: .checkbox
        default: nil
        }
    }

    // MARK: To HTML

    public static func html(_ lines: [RichLine]) -> String {
        var result = ""
        // The level of a line says how far it is indented, not in how many lists it is.
        var lists: [(tag: String, level: Int)] = []
        func close(to count: Int) { while lists.count > count { result += "</li></\(lists.removeLast().tag)>" } }
        for line in lines {
            let content = html(line.runs)
            switch line.style {
            case .plain:
                close(to: 0)
                result += "<div>\(content.isEmpty ? "<br>" : content)</div>"
            case .heading(let level):
                close(to: 0)
                result += "<h\(level)>\(content)</h\(level)>"
            case .bullet, .numbered, .checkbox:
                let tag = line.style == .numbered ? "ol" : "ul"
                close(to: lists.prefix { $0.level < line.level || $0 == (tag, line.level) }.count)
                if lists.last?.level == line.level {
                    result += "</li><li>"
                } else {
                    lists.append((tag, line.level))
                    let start = line.number.map { $0 == 1 || tag == "ul" ? "" : " start=\"\($0)\"" } ?? ""
                    result += "<\(tag)\(start)><li>"
                }
                if line.style == .checkbox { result += line.isTicked ? "☑ " : "☐ " }
                result += content
            }
        }
        close(to: 0)
        return "<meta charset=\"utf-8\">" + result
    }

    private static let tags: [(RichStyle, String)] = [
        (.code, "code"), (.italic, "i"), (.bold, "b"), (.strikethrough, "s"), (.highlight, "mark"),
    ]

    /// A link is written once, around all its parts: its address can be very long.
    private static func html(_ runs: [RichRun]) -> String {
        groups(runs, by: \.link).map { group in
            let text = group.map(html).joined()
            guard let link = group[0].link, LinkPolicy.openableURL(link) != nil else { return text }
            return "<a href=\"\(escapedHTML(link))\">\(text)</a>"
        }
        .joined()
    }

    private static func html(_ run: RichRun) -> String {
        tags.reduce(escapedHTML(run.text)) { run.style.contains($1.0) ? "<\($1.1)>\($0)</\($1.1)>" : $0 }
    }

    /// By scalar: a quote with an accent on it is one character here, but still a quote for a browser.
    private static func escapedHTML(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result.append(contentsOf: "&amp;".unicodeScalars)
            case "<": result.append(contentsOf: "&lt;".unicodeScalars)
            case ">": result.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": result.append(contentsOf: "&quot;".unicodeScalars)
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}
