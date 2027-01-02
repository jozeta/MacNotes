import Foundation

public struct MarkdownSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(Int), bold, italic, strikethrough, highlight, code, link(String)
        /// The whole "![](Images/name.png)", with the path. Only for images that the app keeps itself.
        case image(String)
        /// The title between the brackets of "[[title]]", which leads to another note.
        case noteLink(String)
        /// Characters that only mark up the text, hidden while the cursor is on another line.
        case symbol
        /// List markers are always shown.
        case bullet, number
        /// The whole "- [ ]".
        case checkbox(Bool)
        /// The text after a ticked checkbox.
        case doneItem
    }

    /// UTF-16 offsets into the whole text, as NSTextView counts them.
    public let range: NSRange
    public let kind: Kind

    public init(range: NSRange, kind: Kind) {
        self.range = range
        self.kind = kind
    }
}

public enum MarkdownStyler {
    /// In UTF-16 units. Titles are short.
    static let longestNoteLink = 400

    /// The styled parts of the lines that `range` touches, or of the whole text. No style crosses a line break.
    public static func spans(in text: String, range: NSRange? = nil) -> [MarkdownSpan] {
        let string = text as NSString
        var position = 0
        var end = string.length
        if let range {
            guard range.location <= string.length, NSMaxRange(range) <= string.length else { return [] }
            let lines = string.lineRange(for: range)
            position = lines.location
            end = NSMaxRange(lines)
        }
        var spans: [MarkdownSpan] = []
        while position < end {
            var next = 0
            var contentsEnd = 0
            string.getLineStart(nil, end: &next, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            var units = [unichar](repeating: 0, count: contentsEnd - position)
            string.getCharacters(&units, range: NSRange(location: position, length: units.count))
            var line = LineParser(units: units, offset: position)
            line.parse()
            spans += line.spans
            position = next
        }
        return spans
    }

    struct Checkbox {
        let range, line: NSRange
        let isDone: Bool
    }

    /// Only the checkboxes, with the line that each is on. Much faster than `spans`, for reading whole notes often.
    static func checkboxes(in text: String) -> [Checkbox] {
        let units = Array(text.utf16)
        var result: [Checkbox] = []
        var position = 0
        while position < units.count {
            let end = units[position...].firstIndex(where: Unit.endsLine) ?? units.count
            if let start = units[position..<end].firstIndex(where: { !Unit.isBlank($0) }),
               let isDone = Unit.checkbox(in: units[start..<end]) {
                result.append(Checkbox(
                    range: NSRange(start..<start + Unit.checkboxLength), line: NSRange(position..<end), isDone: isDone))
            }
            position = end + 1
        }
        return result
    }
}

private enum Unit {
    static let space = unichar(32), tab = unichar(9), hash = unichar(35), star = unichar(42), plus = unichar(43)
    static let minus = unichar(45), dot = unichar(46), underscore = unichar(95), tilde = unichar(126)
    static let backtick = unichar(96), backslash = unichar(92), openBracket = unichar(91), closeBracket = unichar(93)
    static let equals = unichar(61), exclamation = unichar(33)
    static let openParenthesis = unichar(40), closeParenthesis = unichar(41)

    static let checkboxLength = 5

    /// Whether the checkbox at the start of these is ticked, or nil if there is none.
    static func checkbox(in units: ArraySlice<unichar>) -> Bool? {
        let start = units.startIndex, end = start + checkboxLength
        guard end <= units.endIndex, [minus, star, plus].contains(units[start]), units[start + 1] == space,
              units[start + 2] == openBracket, units[start + 4] == closeBracket, end == units.endIndex || units[end] == space
        else { return nil }
        return switch units[start + 3] {
        case space: false
        case 88, 120: true // X and x
        default: nil
        }
    }

    /// The line breaks that NSString knows.
    static func endsLine(_ unit: unichar) -> Bool { unit == 10 || unit == 13 || unit == 0x85 || unit == 0x2028 || unit == 0x2029 }

    static func isBlank(_ unit: unichar) -> Bool { unit == space || unit == tab }
    static func isDigit(_ unit: unichar) -> Bool { (48...57).contains(unit) }
    static func isPunctuation(_ unit: unichar) -> Bool {
        (33...47).contains(unit) || (58...64).contains(unit) || (91...96).contains(unit) || (123...126).contains(unit)
    }
    static func isWord(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit).map { CharacterSet.alphanumerics.contains($0) } ?? false
    }
}

/// Parses one line. Failed searches are remembered, so that a line full of unfinished symbols stays fast.
private struct LineParser {
    private struct Delimiter: Hashable { let unit: unichar, count: Int }

    let units: [unichar]
    let offset: Int
    private(set) var spans: [MarkdownSpan] = []
    /// Escaped characters and everything in code: never symbols.
    private var literal: [Bool]
    /// How far to look for the ends of addresses, in all. Only a line full of unfinished links needs more.
    private var searchSteps: Int
    /// The same for the ends of what starts with three symbols, which can be far away while the next start is near.
    private var emphasisSteps: Int
    /// No link can end after this one.
    private let lastParenthesis: Int
    /// Where each code part starts, and its closing backtick.
    private var codeEnds: [Int: Int] = [:]

    init(units: [unichar], offset: Int) {
        self.units = units
        self.offset = offset
        searchSteps = 1000 + 8 * units.count
        emphasisSteps = searchSteps
        lastParenthesis = units.lastIndex(of: Unit.closeParenthesis) ?? -1
        literal = Array(repeating: false, count: units.count)
        findLiterals()
    }

    mutating func parse() {
        parseInline(parseLineStart()..<units.count)
    }

    private mutating func add(_ kind: MarkdownSpan.Kind, _ range: Range<Int>) {
        spans.append(MarkdownSpan(range: NSRange(location: offset + range.lowerBound, length: range.count), kind: kind))
    }

    private mutating func findLiterals() {
        let lastBacktick = units.lastIndex(of: Unit.backtick) ?? -1
        var index = 0
        while index < units.count {
            if units[index] == Unit.backslash, index + 1 < units.count, Unit.isPunctuation(units[index + 1]) {
                literal[index] = true
                literal[index + 1] = true
                index += 2
            } else if units[index] == Unit.backtick, index + 1 < lastBacktick, units[index + 1] != Unit.backtick,
                      let end = units[(index + 1)...].firstIndex(of: Unit.backtick) {
                codeEnds[index] = end
                for inside in index...end { literal[inside] = true }
                index = end + 1
            } else {
                index += units[index] == Unit.backtick ? run(at: index, end: units.count) : 1
            }
        }
    }

    /// Handles a heading or list marker, and returns where the rest of the line starts.
    private mutating func parseLineStart() -> Int {
        let level = run(of: Unit.hash, at: 0)
        if (1...6).contains(level), level < units.count, units[level] == Unit.space {
            add(.heading(level), level + 1..<units.count)
            add(.symbol, 0..<level + 1)
            return level + 1
        }
        guard let start = units.firstIndex(where: { !Unit.isBlank($0) }) else { return units.count }
        if [Unit.minus, Unit.star, Unit.plus].contains(units[start]), isSpace(at: start + 1) {
            return parseBullet(at: start)
        }
        let digits = units[start...].prefix(while: Unit.isDigit).count
        if (1...9).contains(digits), start + digits < units.count, units[start + digits] == Unit.dot, isSpace(at: start + digits + 1) {
            add(.number, start..<start + digits + 1)
            return start + digits + 2
        }
        return start
    }

    private mutating func parseBullet(at start: Int) -> Int {
        let end = start + Unit.checkboxLength
        guard let done = Unit.checkbox(in: units[start...]) else {
            add(.bullet, start..<start + 1)
            return start + 2
        }
        add(.checkbox(done), start..<end)
        let rest = min(end + 1, units.count)
        if done, rest < units.count { add(.doneItem, rest..<units.count) }
        return rest
    }

    private mutating func parseInline(_ range: Range<Int>) {
        var failed: [Delimiter: Int] = [:]
        var closeBracket = -1
        var linksFailed = false
        var index = range.lowerBound
        while index < range.upperBound {
            let unit = units[index]
            if let end = codeEnds[index] {
                add(.code, index + 1..<end)
                addSymbols(index..<index + 1, end..<end + 1)
                index = end + 1
            } else if literal[index] {
                index += 1
            } else if unit == Unit.exclamation, let end = parseImage(at: index, end: range.upperBound) {
                index = end
            } else if unit == Unit.openBracket, let end = parseNoteLink(at: index, end: range.upperBound) {
                index = end
            } else if unit == Unit.openBracket, !linksFailed {
                if closeBracket <= index {
                    closeBracket = nextUnit(Unit.closeBracket, from: index + 1, to: range.upperBound) ?? range.upperBound
                }
                if closeBracket == range.upperBound { linksFailed = true }
                index = parseLink(at: index, closeBracket: closeBracket, end: range.upperBound) ?? index + 1
            } else if [Unit.star, Unit.underscore, Unit.tilde, Unit.equals].contains(unit) {
                index = parseEmphasis(at: index, in: range, failed: &failed)
            } else {
                index += 1
            }
        }
    }

    private mutating func parseImage(at index: Int, end: Int) -> Int? {
        guard index + 1 < end, units[index + 1] == Unit.openBracket else { return nil }
        // Descriptions and names are short: no need to look far.
        let limit = min(end, index + 400)
        guard let bracket = nextUnit(Unit.closeBracket, from: index + 2, to: limit), bracket + 1 < end,
              units[bracket + 1] == Unit.openParenthesis,
              let close = nextUnit(Unit.closeParenthesis, from: bracket + 2, to: limit) else { return nil }
        let path = String(decoding: units[bracket + 2..<close], as: UTF16.self)
        guard NoteImages.isValid(path) else { return nil }
        add(.image(path), index..<close + 1)
        return close + 1
    }

    /// A title has no brackets, so the search always ends at the next one.
    private mutating func parseNoteLink(at index: Int, end: Int) -> Int? {
        let start = index + 2
        guard start < end, units[index + 1] == Unit.openBracket else { return nil }
        let limit = min(end, start + MarkdownStyler.longestNoteLink + 1)
        guard let close = (start..<limit).first(where: {
            units[$0] == Unit.openBracket || units[$0] == Unit.closeBracket || literal[$0]
        }), !literal[close], units[close] == Unit.closeBracket, close + 1 < end, units[close + 1] == Unit.closeBracket else { return nil }
        let title = String(decoding: units[start..<close], as: UTF16.self).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        add(.noteLink(title), start..<close)
        addSymbols(index..<start, close..<close + 2)
        return close + 2
    }

    private mutating func parseLink(at index: Int, closeBracket: Int, end: Int) -> Int? {
        guard closeBracket > index + 1, closeBracket + 1 < end, units[closeBracket + 1] == Unit.openParenthesis else { return nil }
        let start = closeBracket + 2
        guard start < lastParenthesis, let close = addressEnd(from: start, to: end), close > start else { return nil }
        add(.link(String(decoding: units[start..<close], as: UTF16.self)), index + 1..<closeBracket)
        addSymbols(index..<index + 1, closeBracket..<close + 1)
        parseInline(index + 1..<closeBracket)
        return close + 1
    }

    /// The parenthesis that ends an address. Pairs inside belong to the address, as in `Swift_(bird)`. If they do not
    /// match up, the first one ends it.
    private mutating func addressEnd(from start: Int, to end: Int) -> Int? {
        var depth = 0
        var first: Int?
        for index in start..<end {
            searchSteps -= 1
            if searchSteps < 0 || Unit.isBlank(units[index]) { break }
            if literal[index] { continue }
            if units[index] == Unit.openParenthesis { depth += 1 }
            if units[index] == Unit.closeParenthesis {
                if depth == 0 { return index }
                depth -= 1
                first = first ?? index
            }
        }
        return first
    }

    /// Returns where to go on: after the styled part, or after the symbols if they style nothing.
    private mutating func parseEmphasis(at index: Int, in range: Range<Int>, failed: inout [Delimiter: Int]) -> Int {
        let unit = units[index]
        var count = run(at: index, end: range.upperBound)
        var start = index + count
        let isDouble = unit == Unit.tilde || unit == Unit.equals
        guard count <= 3, !isDouble || count == 2, start < range.upperBound, !Unit.isBlank(units[start]),
              unit != Unit.underscore || index == 0 || !Unit.isWord(units[index - 1]) else { return start }
        /// Where a search has failed, one that starts later does too.
        func find(_ count: Int, from place: Int, with search: (Delimiter) -> Int?) -> Int? {
            let delimiter = Delimiter(unit: unit, count: count)
            if let last = failed[delimiter], last <= place { return nil }
            let found = search(delimiter)
            if found == nil { failed[delimiter] = place }
            return found
        }
        var searchStart = start
        if count == 3 {
            guard let end = find(3, from: start, with: { firstClosing($0.unit, from: start, to: range.upperBound) }) else { return start }
            let inner = run(at: end, end: range.upperBound)
            // In `***a* b**` one of the three ends first, and the other two are around it.
            if inner < 3 { (count, start, searchStart) = (3 - inner, index + 3 - inner, end + inner) }
        }
        guard let close = find(count, from: searchStart, with: { closing($0, from: searchStart, to: range.upperBound) })
        else { return start }
        if unit == Unit.tilde {
            add(.strikethrough, start..<close)
        } else if unit == Unit.equals {
            add(.highlight, start..<close)
        } else {
            if count >= 2 { add(.bold, start..<close) }
            if count != 2 { add(.italic, start..<close) }
        }
        addSymbols(index..<start, close..<close + count)
        parseInline(start..<close)
        return close + count
    }

    /// Where the first symbols are that can end a part of what started with three. Those that end something inside it do not.
    private mutating func firstClosing(_ unit: unichar, from start: Int, to end: Int) -> Int? {
        var index = start + 1, open = [1: 0, 2: 0]
        while index < end {
            emphasisSteps -= 1
            if emphasisSteps < 0 { return nil }
            guard units[index] == unit, !literal[index] else {
                index += 1
                continue
            }
            let count = run(at: index, end: end), after = index + count
            emphasisSteps -= count
            if count <= 3 {
                let isEnd = !Unit.isBlank(units[index - 1])
                    && (unit != Unit.underscore || after >= units.count || !Unit.isWord(units[after]))
                if isEnd, open[count, default: 0] == 0 { return index }
                open[count, default: 0] += isEnd ? -1 : after < end && !Unit.isBlank(units[after]) ? 1 : 0
            }
            index = after
        }
        return nil
    }

    /// Where the closing symbols start. In a run of three they are the last ones if the other kind is open, so that `**a *b***` works, and
    /// otherwise the first ones, as in `**a***b*`.
    private func closing(_ delimiter: Delimiter, from start: Int, to end: Int) -> Int? {
        var index = start + 1, isOtherOpen = false
        while index < end {
            guard units[index] == delimiter.unit, !literal[index] else {
                index += 1
                continue
            }
            let count = run(at: index, end: end)
            let after = index + count
            let fits = count == delimiter.count || (count == 3 && [Unit.star, Unit.underscore].contains(delimiter.unit))
            if fits, !Unit.isBlank(units[index - 1]),
               delimiter.unit != Unit.underscore || after >= units.count || !Unit.isWord(units[after]) {
                return isOtherOpen ? after - delimiter.count : index
            }
            if count + delimiter.count == 3 {
                isOtherOpen = (!isOtherOpen || Unit.isBlank(units[index - 1])) && after < end && !Unit.isBlank(units[after])
            }
            index = after
        }
        return nil
    }

    private mutating func addSymbols(_ open: Range<Int>, _ close: Range<Int>) {
        add(.symbol, open)
        add(.symbol, close)
    }

    private func isSpace(at index: Int) -> Bool { index < units.count && units[index] == Unit.space }

    private func nextUnit(_ unit: unichar, from start: Int, to end: Int) -> Int? {
        var index = start
        while index < end {
            if units[index] == unit, !literal[index] { return index }
            index += 1
        }
        return nil
    }

    private func run(at index: Int, end: Int) -> Int { units[index..<end].prefix { $0 == units[index] }.count }
    private func run(of unit: unichar, at index: Int) -> Int { units[index...].prefix { $0 == unit }.count }
}
