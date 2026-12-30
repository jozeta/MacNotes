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
        /// In a cell of a table with data, which is one line for each row.
        var isInCell = false
        var isMonospaced = false

        mutating func apply(_ property: String, _ value: String) {
            switch property {
            // Some apps put everything in a <b> that is not bold.
            case "font-weight": set(.bold, value.hasPrefix("bold") || (Int(value) ?? 0) >= 600)
            case "font-style": set(.italic, value == "italic" || value == "oblique")
            case "text-decoration", "text-decoration-line": if value.contains("line-through") { set(.strikethrough, true) }
            case "font-family": isMonospaced = ["mono", "menlo", "consolas", "courier"].contains { value.contains($0) }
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
    /// The last number in each list around the current line, and how many cells the current row has so far.
    private var numbers: [Int] = []
    private var cellCount = 0
    /// Copied from a code editor: its colours and italics are not meant as formatting.
    private var isCode = true

    private static let blocks: Set<String> = [
        "p", "div", "ul", "ol", "table", "tr", "blockquote", "pre", "dl", "dt", "dd", "hr", "form", "address", "body",
    ]
    private static let skipped: Set<String> = ["head", "script", "style", "title", "template", "noscript", "svg", "iframe"]

    var result: [RichLine] {
        guard !isCode else { return [] }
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
        var inner = self.context(in: element, name, context)
        let isBlock = Self.blocks.contains(name) || Self.headings.contains(name) || name == "li"
        if context.isInCell {
            if isBlock || name == "br" { add(" ", context) }
        } else {
            inner.isInCell = Self.cells.contains(name) && Self.isData(element)
            start(element, name, context, isData: inner.isInCell)
        }
        for child in element.children ?? [] { read(child, inner) }
        if name == "ol", !context.isInCell { numbers.removeLast() }
        if !context.isInCell, isBlock || (Self.cells.contains(name) && !inner.isInCell) { endLine() }
    }

    private mutating func start(_ element: XMLElement, _ name: String, _ context: Context, isData: Bool) {
        switch name {
        case "br": endLine(always: true)
        case "input": readInput(element)
        case "li":
            endLine()
            if !Self.holdsOnlyLists(element) { startItem(context) }
        case _ where Self.headings.contains(name):
            endLine()
            current.style = .heading(Int(name.dropFirst()) ?? 1)
        case _ where Self.cells.contains(name): startCell(isData: isData)
        case _ where Self.blocks.contains(name):
            startBlock()
            // The cells of a row with data are read without coming here again.
            cellCount = 0
        default: break
        }
        if name == "ol" { numbers.append(Self.firstNumber(element) - 1) }
    }

    /// A page can ask for any number.
    private static func firstNumber(_ list: XMLElement) -> Int {
        let start = list.attribute(forName: "start")?.stringValue.flatMap(Int.init) ?? 1
        return min(max(start, 0), 1_000_000)
    }

    private static let cells: Set<String> = ["td", "th"]

    private mutating func startItem(_ context: Context) {
        isStarted = true
        current.level = max(0, context.lists.count - 1)
        current.style = context.lists.last == "ol" ? .numbered : .bullet
        if current.style == .numbered, let last = numbers.last {
            numbers[numbers.count - 1] = last + 1
            current.number = last + 1
        }
    }

    /// Such as the one put around a list that is directly inside another.
    private static func holdsOnlyLists(_ item: XMLElement) -> Bool {
        let content = (item.children ?? []).filter { child in
            child.kind == .element || child.stringValue?.contains { !$0.isWhitespace } == true
        }
        return !content.isEmpty && content.allSatisfy { ["ul", "ol"].contains($0.name?.lowercased()) }
    }

    /// Tables are also used to place whole parts of a page.
    private static func isData(_ cell: XMLElement) -> Bool {
        var waiting = cell.children ?? [], seen = 0
        while let node = waiting.popLast() {
            seen += 1
            if seen > 200 || ["table", "ul", "ol", "pre"].contains(node.name) || headings.contains(node.name ?? "") { return false }
            waiting += node.children ?? []
        }
        let count = lineCount(cell)
        if count <= 1 { return true }
        // Several lines are a part of a page, unless they are short and beside other cells.
        return count <= 3 && (hasText(cell, \.previousSibling) || hasText(cell, \.nextSibling))
    }

    /// Whether one of the next few cells in a direction has text. Not all, because a row can have thousands.
    private static func hasText(_ cell: XMLNode, _ step: KeyPath<XMLNode, XMLNode?>) -> Bool {
        var node = cell[keyPath: step]
        for _ in 0..<20 {
            guard let other = node else { return false }
            if other.stringValue?.contains(where: { !$0.isWhitespace }) == true { return true }
            node = other[keyPath: step]
        }
        return false
    }

    private static func lineCount(_ cell: XMLElement) -> Int {
        var count = 0, isInLine = false
        func visit(_ node: XMLNode) {
            let ends = node.name == "br" || blocks.contains(node.name ?? "")
            if ends { isInLine = false }
            if node.kind == .text, !isInLine, node.stringValue?.contains(where: { !$0.isWhitespace }) == true {
                count += 1
                isInLine = true
            }
            node.children?.forEach(visit)
            if ends { isInLine = false }
        }
        cell.children?.forEach(visit)
        return count
    }

    /// A block at the start of a list item is on the item's own line.
    private mutating func startBlock() {
        if !(isStarted && current.runs.isEmpty) { endLine() }
    }

    /// A tab before all but the first of a row.
    private mutating func startCell(isData: Bool) {
        guard isData else {
            cellCount = 0
            return startBlock()
        }
        cellCount += 1
        guard cellCount > 1 else { return }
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
                let isAtSpace = words.last.map { $0 == " " } ?? (current.runs.last?.text.last.map { $0 == " " || $0 == "\t" } ?? true)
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
        // Code within the text of a web page is marked as such, or in a list.
        let isInText = !context.lists.isEmpty || (context.style.contains(.code) && !context.keepsSpaces)
        let isEditor = context.isMonospaced && !isInText
        if !isEditor, text.contains(where: { !$0.isWhitespace }) { isCode = false }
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
