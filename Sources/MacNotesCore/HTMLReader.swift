import Foundation

extension RichText {
    /// Reads copied HTML. It never loads anything, unlike the system's own conversion, which would fetch remote images and
    /// tell their servers. nil if it cannot be read, or is too large to be worth it.
    public static func lines(html: String) -> [RichLine]? {
        guard html.utf8.count <= 1_000_000 else { return nil }
        let options: XMLNode.Options = [.documentTidyHTML, .nodeLoadExternalEntitiesNever]
        // The system's reader only knows the elements of HTML 4, and drops others.
        let anyCase: String.CompareOptions = [.regularExpression, .caseInsensitive]
        var known = html.replacingOccurrences(of: "<mark\\b", with: "<span class=\"\(HTMLReader.mark)\"", options: anyCase)
            .replacingOccurrences(of: "</mark\\b", with: "</span", options: anyCase)
            .replacingOccurrences(of: "<(/?)(section|article|header|footer|main|figure|aside|nav)\\b", with: "<$1div", options: anyCase)
        if known.range(of: "<html\\b", options: anyCase) == nil { known = "<html><body>\(known)</body></html>" }
        guard let root = try? XMLDocument(xmlString: known, options: options).rootElement() else { return nil }
        var reader = HTMLReader()
        reader.read(root, HTMLReader.Context())
        return reader.result
    }
}

private struct HTMLReader {
    static let mark = "macnotes-mark"

    struct Context {
        var style: RichStyle = []
        var link: String?
        var lists: [String] = []
        var keepsSpaces = false
        var depth = 0

        mutating func apply(_ property: String, _ value: String) {
            switch property {
            // Some apps put everything in a <b> that is not bold.
            case "font-weight": set(.bold, value.hasPrefix("bold") || (Int(value) ?? 0) >= 600)
            case "font-style": set(.italic, value == "italic" || value == "oblique")
            case "text-decoration", "text-decoration-line": if value.contains("line-through") { set(.strikethrough, true) }
            case "white-space": keepsSpaces = value.hasPrefix("pre")
            default: break
            }
        }

        private mutating func set(_ style: RichStyle, _ isOn: Bool) {
            if isOn { self.style.insert(style) } else { self.style.remove(style) }
        }
    }

    private var lines: [RichLine] = []
    private var current = RichLine(runs: [])
    /// The line has a marker or was asked for, and counts even if it is empty.
    private var isStarted = false

    private static let blocks: Set<String> = [
        "p", "div", "ul", "ol", "table", "tr", "blockquote", "pre", "dl", "dt", "dd", "hr", "form", "address", "body",
    ]
    private static let skipped: Set<String> = ["head", "script", "style", "title", "template", "noscript", "svg", "iframe"]

    var result: [RichLine] {
        var copy = self
        copy.endLine()
        while copy.lines.last?.runs.isEmpty == true, copy.lines.last?.style == .plain { copy.lines.removeLast() }
        return Array(copy.lines.drop { $0.runs.isEmpty && $0.style == .plain })
    }

    mutating func read(_ node: XMLNode, _ context: Context) {
        // Deeper than any real page: what is inside is left out.
        guard context.depth < 200 else { return }
        if node.kind == .text { return add(node.stringValue ?? "", context) }
        guard let element = node as? XMLElement, let name = element.name?.lowercased(), !Self.skipped.contains(name) else { return }
        if name == "br" { return endLine(always: true) }
        if name == "input" { return readInput(element) }
        let isHeading = Self.headings.contains(name)
        if isHeading || name == "li" {
            endLine()
            current.style = isHeading ? .heading(Int(name.dropFirst()) ?? 1) : context.lists.last == "ol" ? .numbered : .bullet
            current.level = isHeading ? 0 : max(0, context.lists.count - 1)
            isStarted = !isHeading
        } else if name == "td" || name == "th" {
            startCell()
        } else if Self.blocks.contains(name), !(isStarted && current.runs.isEmpty) {
            endLine()
        }
        let inner = self.context(in: element, name, context)
        for child in element.children ?? [] { read(child, inner) }
        if isHeading || name == "li" || Self.blocks.contains(name) { endLine() }
    }

    /// A tab before all but the first of a row.
    private mutating func startCell() {
        guard !current.runs.isEmpty else { return }
        trimEnd()
        current.runs.append(RichRun("\t"))
    }

    private mutating func readInput(_ element: XMLElement) {
        guard element.attribute(forName: "type")?.stringValue?.lowercased() == "checkbox" else { return }
        current.style = .checkbox
        current.isTicked = element.attribute(forName: "checked") != nil
    }

    private static let headings: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let styles: [String: RichStyle] = [
        "b": .bold, "strong": .bold, "th": .bold, "i": .italic, "em": .italic, "s": .strikethrough, "del": .strikethrough,
        "strike": .strikethrough, "code": .code, "kbd": .code, "tt": .code,
    ]

    private func context(in element: XMLElement, _ name: String, _ outer: Context) -> Context {
        var context = outer
        context.depth += 1
        if let style = Self.styles[name] { context.style.insert(style) }
        if element.attribute(forName: "class")?.stringValue == Self.mark { context.style.insert(.highlight) }
        if name == "pre" { context.keepsSpaces = true }
        if name == "a" { context.link = element.attribute(forName: "href")?.stringValue ?? context.link }
        if name == "ul" || name == "ol" { context.lists.append(name) }
        for rule in element.attribute(forName: "style")?.stringValue?.lowercased().split(separator: ";") ?? [] {
            let parts = rule.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { context.apply(parts[0], parts[1]) }
        }
        return context
    }

    private mutating func add(_ text: String, _ context: Context) {
        if context.keepsSpaces {
            for (index, part) in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").enumerated() {
                if index > 0 { endLine(always: true) }
                append(part, context)
            }
            return
        }
        // Line breaks and several spaces count as one space, and none at the start of a line. A no-break space is a space.
        var words = ""
        for character in text {
            if character == "\u{a0}" {
                words.append(" ")
            } else if character.isWhitespace {
                let isAtSpace = words.last.map { $0 == " " } ?? (current.runs.last?.text.last.map { $0 == " " } ?? true)
                if !isAtSpace { words.append(" ") }
            } else {
                words.append(character)
            }
        }
        append(words, context)
    }

    private mutating func append(_ text: String, _ context: Context) {
        var text = text
        if current.style == .bullet, current.runs.isEmpty, let box = text.first, "☐☑☒".contains(box) {
            current.style = .checkbox
            current.isTicked = box != "☐"
            text = String(text.dropFirst().drop { $0 == " " })
        }
        guard !text.isEmpty else { return }
        // A space between two bold words is bold, wherever the tags are.
        if let last = current.runs.last, last.text != "\t", text.allSatisfy({ $0 == " " }) {
            current.runs[current.runs.count - 1].text += text
        } else if let last = current.runs.last, last.style == context.style, last.link == context.link {
            current.runs[current.runs.count - 1].text += text
        } else {
            current.runs.append(RichRun(text, context.style, link: context.link))
        }
    }

    private mutating func trimEnd() {
        guard let last = current.runs.last else { return }
        let text = String(last.text.reversed().drop { $0 == " " }.reversed())
        current.runs[current.runs.count - 1].text = text
        if text.isEmpty { current.runs.removeLast() }
    }

    private mutating func endLine(always: Bool = false) {
        trimEnd()
        if always || isStarted || !current.runs.isEmpty { lines.append(current) }
        current = RichLine(runs: [])
        isStarted = false
    }
}
