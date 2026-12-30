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
    public var runs: [RichRun]

    public init(_ style: LineStyle = .plain, isTicked: Bool = false, level: Int = 0, runs: [RichRun]) {
        self.style = style
        self.isTicked = isTicked
        self.level = level
        self.runs = runs
    }
}

/// Formatted text, for the clipboard: between Markdown and what other apps use.
public enum RichText {
    /// Whether anything would be lost as plain text.
    public static func hasFormatting(_ lines: [RichLine]) -> Bool {
        lines.contains { $0.style != .plain || $0.runs.contains { !$0.style.isEmpty || $0.link != nil } }
    }

    // MARK: To Markdown

    public static func markdown(_ lines: [RichLine]) -> String {
        var numbers: [Int: Int] = [:]
        return lines.map { line in
            numbers = numbers.filter { $0.key < line.level || ($0.key == line.level && line.style == .numbered) }
            let marker: String
            switch line.style {
            case .plain: marker = ""
            case .heading(let level): marker = String(repeating: "#", count: level) + " "
            case .bullet: marker = "- "
            case .checkbox: marker = line.isTicked ? "- [x] " : "- [ ] "
            case .numbered:
                numbers[line.level, default: 0] += 1
                marker = "\(numbers[line.level] ?? 1). "
            }
            var runs = line.runs
            // Headings are bold already.
            if case .heading = line.style { runs = runs.map { RichRun($0.text, $0.style.subtracting(.bold), link: $0.link) } }
            let text = links(runs, isLineStart: marker.isEmpty)
            return String(repeating: "  ", count: line.level) + marker + text
        }
        .joined(separator: "\n")
    }

    private static func links(_ runs: [RichRun], isLineStart: Bool) -> String {
        groups(runs, by: \.link).enumerated().map { index, group in
            let text = styled(group[...], symbols[...], isLineStart: isLineStart && index == 0)
            guard let link = group[0].link, LinkPolicy.openableURL(link) != nil, !text.allSatisfy(\.isWhitespace) else { return text }
            return wrap(text, "[", "](\(MarkdownEditing.withMatchingParentheses(link)))")
        }
        .joined()
    }

    private static let symbols: [(RichStyle, String)] = [
        (.highlight, "=="), (.strikethrough, "~~"), (.bold, "**"), (.italic, "*"), (.code, "`"),
    ]

    /// One style after the other, so that parts with several styles are nested and never overlap.
    private static func styled(_ runs: ArraySlice<RichRun>, _ rest: ArraySlice<(RichStyle, String)>, isLineStart: Bool) -> String {
        guard let (style, symbol) = rest.first else {
            let text = runs.map(\.text).joined()
            return runs.first?.style.contains(.code) == true && !text.contains("`") ? text : escaped(text, isLineStart: isLineStart)
        }
        return groups(Array(runs)) { $0.style.contains(style) }.enumerated().map { index, group in
            let text = styled(group[...], rest.dropFirst(), isLineStart: isLineStart && index == 0)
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
        return text[..<first] + open + text[first...last] + close + text[text.index(after: last)...]
    }

    /// Text that only looks like Markdown gets backslashes. Other text is left alone, because a note shows them.
    private static func escaped(_ text: String, isLineStart: Bool) -> String {
        let start = isLineStart ? "" : "."
        guard !MarkdownStyler.spans(in: start + text).isEmpty else { return text }
        var result = ""
        for character in text {
            if "\\*_`~=[".contains(character) { result += "\\" }
            result.append(character)
        }
        guard isLineStart, let kind = MarkdownStyler.spans(in: result).first?.kind else { return result }
        switch kind {
        case .heading, .bullet, .symbol:
            if let index = result.firstIndex(where: { !$0.isWhitespace }) { result.insert("\\", at: index) }
        case .number:
            if let index = result.firstIndex(of: ".") { result.insert("\\", at: index) }
        default: break
        }
        return result
    }

    // MARK: From Markdown

    public static func lines(markdown: String) -> [RichLine] {
        markdown.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
            .map { line(String($0)) }
    }

    private static func line(_ text: String) -> RichLine {
        let string = text as NSString
        var line = RichLine(runs: [])
        var styles = [RichStyle](repeating: [], count: string.length)
        var links = [String?](repeating: nil, count: string.length)
        var isHidden = [Bool](repeating: false, count: string.length)
        var markerEnd = 0
        for span in MarkdownStyler.spans(in: text) {
            let range = span.range.location..<NSMaxRange(span.range)
            var style: RichStyle = []
            switch span.kind {
            case .heading(let level): line.style = .heading(level)
            case .bold: style = .bold
            case .italic: style = .italic
            case .strikethrough: style = .strikethrough
            case .highlight: style = .highlight
            case .code: style = .code
            case .link(let address): for index in range { links[index] = address }
            case .image, .symbol: for index in range { isHidden[index] = true }
            case .bullet, .number, .checkbox:
                line.style = span.kind == .bullet ? .bullet : span.kind == .number ? .numbered : .checkbox
                line.isTicked = span.kind == .checkbox(true)
                markerEnd = min(range.upperBound + 1, string.length)
            case .doneItem: break
            }
            if !style.isEmpty { for index in range { styles[index].insert(style) } }
        }
        if markerEnd > 0 {
            let indent = text.prefix { $0 == " " || $0 == "\t" }
            line.level = indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        }
        var start = markerEnd
        while start < string.length {
            var end = start + 1
            while end < string.length, styles[end] == styles[start], links[end] == links[start], isHidden[end] == isHidden[start] { end += 1 }
            if !isHidden[start] {
                line.runs.append(RichRun(string.substring(with: NSRange(start..<end)), styles[start], link: links[start]))
            }
            start = end
        }
        return line
    }

    // MARK: To HTML

    public static func html(_ lines: [RichLine]) -> String {
        var result = ""
        var lists: [String] = []
        func close(to count: Int) { while lists.count > count { result += "</li></\(lists.removeLast())>" } }
        for line in lines {
            let content = line.runs.map(html).joined()
            switch line.style {
            case .plain:
                close(to: 0)
                result += "<div>\(content.isEmpty ? "<br>" : content)</div>"
            case .heading(let level):
                close(to: 0)
                result += "<h\(level)>\(content)</h\(level)>"
            case .bullet, .numbered, .checkbox:
                let tag = line.style == .numbered ? "ol" : "ul"
                let depth = min(line.level, lists.count) + 1
                close(to: depth)
                if lists.count == depth, lists[depth - 1] != tag { close(to: depth - 1) }
                if lists.count == depth {
                    result += "</li><li>"
                } else {
                    lists.append(tag)
                    result += "<\(tag)><li>"
                }
                if line.style == .checkbox { result += line.isTicked ? "☑ " : "☐ " }
                result += content
            }
        }
        close(to: 0)
        return "<meta charset=\"utf-8\">" + result
    }

    private static func html(_ run: RichRun) -> String {
        var result = escapedHTML(run.text)
        let tags: [(RichStyle, String)] = [(.code, "code"), (.italic, "i"), (.bold, "b"), (.strikethrough, "s"), (.highlight, "mark")]
        for (style, tag) in tags where run.style.contains(style) { result = "<\(tag)>\(result)</\(tag)>" }
        if let link = run.link, LinkPolicy.openableURL(link) != nil { result = "<a href=\"\(escapedHTML(link))\">\(result)</a>" }
        return result
    }

    private static func escapedHTML(_ text: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
