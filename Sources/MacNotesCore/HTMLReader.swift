import Foundation

extension RichText {
    /// Reads copied HTML. It never loads anything, unlike the system's own conversion, which would fetch remote images and
    /// tell their servers. nil if it cannot be read, or is too large to be worth it.
    public static func lines(html: String) -> [RichLine]? {
        guard html.utf8.count <= 1_000_000 else { return nil }
        let options: XMLNode.Options = [.documentTidyHTML, .nodeLoadExternalEntitiesNever]
        // The system's reader only knows the elements of HTML 4, and drops others.
        var known = html.replacingOccurrences(of: "<mark\\b", with: "<span class=\"\(HTMLReader.mark)\"", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "</mark\\b", with: "</span", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(
                of: "<(/?)(section|article|header|footer|main|figure|aside|nav)\\b", with: "<$1div",
                options: [.regularExpression, .caseInsensitive])
        if known.range(of: "<html\\b", options: [.regularExpression, .caseInsensitive]) == nil { known = "<html><body>\(known)</body></html>" }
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
        var inner = context
        inner.depth += 1
        change(&inner, for: name, element)
        switch name {
        case "br": return endLine(always: true)
        case "input":
            if element.attribute(forName: "type")?.stringValue?.lowercased() == "checkbox" {
                current.style = .checkbox
                current.isTicked = element.attribute(forName: "checked") != nil
            }
            return
        case "h1", "h2", "h3", "h4", "h5", "h6":
            endLine()
            current.style = .heading(Int(name.dropFirst()) ?? 1)
        case "li":
            endLine()
            current.style = context.lists.last == "ol" ? .numbered : .bullet
            current.level = max(0, context.lists.count - 1)
            isStarted = true
        case "td", "th": if !current.runs.isEmpty {
                trimEnd()
                current.runs.append(RichRun("\t"))
            }
        default: if Self.blocks.contains(name), !(isStarted && current.runs.isEmpty) { endLine() }
        }
        for child in element.children ?? [] { read(child, inner) }
        if Self.blocks.contains(name) || name == "li" || name.first == "h" && name.count == 2 { endLine() }
    }

    private func change(_ context: inout Context, for name: String, _ element: XMLElement) {
        switch name {
        case "b", "strong", "th": context.style.insert(.bold)
        case "i", "em": context.style.insert(.italic)
        case "s", "del", "strike": context.style.insert(.strikethrough)
        case "span": if element.attribute(forName: "class")?.stringValue == Self.mark { context.style.insert(.highlight) }
        case "code", "kbd", "tt": context.style.insert(.code)
        case "pre": context.keepsSpaces = true
        case "a": context.link = element.attribute(forName: "href")?.stringValue ?? context.link
        case "ul", "ol": context.lists.append(name)
        default: break
        }
        guard let css = element.attribute(forName: "style")?.stringValue?.lowercased() else { return }
        for rule in css.split(separator: ";") {
            let parts = rule.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            func set(_ style: RichStyle, _ isOn: Bool) { if isOn { context.style.insert(style) } else { context.style.remove(style) } }
            switch parts[0] {
            // Some apps put everything in a <b> that is not bold.
            case "font-weight": set(.bold, parts[1].hasPrefix("bold") || (Int(parts[1]) ?? 0) >= 600)
            case "font-style": set(.italic, parts[1] == "italic" || parts[1] == "oblique")
            case "text-decoration", "text-decoration-line": if parts[1].contains("line-through") { set(.strikethrough, true) }
            case "white-space": context.keepsSpaces = parts[1].hasPrefix("pre")
            default: break
            }
        }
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
