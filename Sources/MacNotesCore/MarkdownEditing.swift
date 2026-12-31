import Foundation

/// One replacement in a text, and the selection afterwards. All in UTF-16 offsets.
public struct TextEdit: Equatable, Sendable {
    public let range: NSRange
    public let replacement: String
    public let selection: NSRange

    public init(range: NSRange, replacement: String, selection: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }
}

/// What a whole line is.
public enum LineStyle: Equatable, Sendable {
    case plain, heading(Int), bullet, numbered, checkbox
}

public enum MarkdownEditing {
    /// Ticks or clears the checkbox on the line at `location`; nil if there is none.
    public static func toggleCheckbox(in text: String, at location: Int, selection: NSRange) -> TextEdit? {
        guard location <= (text as NSString).length else { return nil }
        for span in MarkdownStyler.spans(in: text, range: NSRange(location: location, length: 0)) {
            if case .checkbox(let done) = span.kind {
                return TextEdit(
                    range: NSRange(location: span.range.location + 3, length: 1), replacement: done ? " " : "x", selection: selection)
            }
        }
        return nil
    }

    /// What Return does in a list: starts the next item, or ends the list on an empty one. nil means an ordinary line break.
    public static func newline(in text: String, selection: NSRange) -> TextEdit? {
        let string = text as NSString
        let line = contents(of: string, at: selection.location)
        guard let item = listItem.firstMatch(in: text, range: line), selection.location >= NSMaxRange(item.range) else { return nil }
        let rest = NSRange(location: NSMaxRange(item.range), length: NSMaxRange(line) - NSMaxRange(item.range))
        if selection.length == 0, string.substring(with: rest).allSatisfy(\.isWhitespace) {
            return TextEdit(range: line, replacement: "", selection: NSRange(location: line.location, length: 0))
        }
        var marker = string.substring(with: item.range(at: 2))
        if let number = Int(marker.dropLast()) { marker = "\(number + 1)." }
        let box = item.range(at: 3).length > 0 ? "[ ] " : ""
        let start = "\n" + string.substring(with: item.range(at: 1)) + marker + " " + box
        return TextEdit(
            range: selection, replacement: start, selection: NSRange(location: selection.location + (start as NSString).length, length: 0))
    }

    /// Puts `symbol` around the selection, or takes it away if it is there. Several lines are wrapped one by one,
    /// because no style crosses a line break.
    public static func toggleWrap(in text: String, selection: NSRange, with symbol: String) -> TextEdit {
        let string = text as NSString
        let length = (symbol as NSString).length
        var parts = wrappableParts(of: string, in: selection)
        if parts.isEmpty { parts = [selection.length == 0 ? selection : NSRange(location: selection.location, length: 0)] }
        let first = parts[0], last = parts[parts.count - 1]
        let whole = NSRange(location: first.location, length: NSMaxRange(last) - first.location)

        if parts.count == 1, isWrapped(string, inside: first, by: symbol) {
            return TextEdit(
                range: NSRange(location: first.location - length, length: first.length + 2 * length),
                replacement: string.substring(with: first), selection: NSRange(location: first.location - length, length: first.length))
        }

        let bare = parts.map { NSRange(location: $0.location + length, length: $0.length - 2 * length) }
        let unwrap = bare.allSatisfy { $0.length > 0 && isWrapped(string, inside: $0, by: symbol) }
        let result = NSMutableString(string: string.substring(with: whole))
        for (part, inner) in zip(parts, bare).reversed() {
            let replacement = unwrap ? string.substring(with: inner) : symbol + string.substring(with: part) + symbol
            result.replaceCharacters(in: NSRange(location: part.location - whole.location, length: part.length), with: replacement)
        }
        let outer = unwrap ? 0 : length
        return TextEdit(
            range: whole, replacement: result as String,
            selection: NSRange(location: whole.location + outer, length: result.length - 2 * outer))
    }

    /// Gives the selected lines a style in place of the one they have, or takes it away if all of them have it.
    public static func toggleLines(in text: String, selection: NSRange, style: LineStyle) -> TextEdit {
        let string = text as NSString
        var lines = [contents(of: string, at: selection.location)]
        while let last = lines.last, case let next = NSMaxRange(string.lineRange(for: last)), next < NSMaxRange(selection) {
            lines.append(contents(of: string, at: next))
        }
        let whole = NSRange(location: lines[0].location, length: NSMaxRange(lines[lines.count - 1]) - lines[0].location)
        // Empty lines between others stay empty.
        if lines.count > 1 { lines.removeAll { string.substring(with: $0).allSatisfy(\.isWhitespace) } }
        var markers = lines.map { marker(in: text, line: $0) }
        let isOn = markers.allSatisfy { self.style(of: string.substring(with: $0)) == style }
        if case .heading = style, !isOn {
            // A heading starts at the very beginning of its line.
            markers = zip(lines, markers).map { NSRange(location: $0.location, length: NSMaxRange($1) - $0.location) }
        }

        let result = NSMutableString(string: string.substring(with: whole))
        var firstMarker = 0
        for (index, old) in markers.enumerated().reversed() {
            let oldText = string.substring(with: old)
            let new = isOn ? "" : newMarker(style, number: index + 1, replacing: oldText)
            result.replaceCharacters(in: NSRange(location: old.location - whole.location, length: old.length), with: new)
            firstMarker = (new as NSString).length
        }
        if selection.length > 0 {
            let all = NSRange(location: whole.location, length: result.length)
            return TextEdit(range: whole, replacement: result as String, selection: all)
        }
        // The cursor stays at the same place in the text, and after the marker.
        let old = markers.first ?? NSRange(location: whole.location, length: 0)
        let cursor = max(selection.location, NSMaxRange(old)) + firstMarker - old.length
        return TextEdit(range: whole, replacement: result as String, selection: NSRange(location: cursor, length: 0))
    }

    /// Makes the selection a link, and selects the part that is still to be filled in.
    public static func link(in text: String, selection: NSRange) -> TextEdit {
        // One line only, and without its list marker: a link cannot cross a line break.
        let part = wrappableParts(of: text as NSString, in: selection).first ?? NSRange(location: selection.location, length: 0)
        let selected = (text as NSString).substring(with: part)
        let isAddress = LinkPolicy.openableURL(selected) != nil
        let title = isAddress || selected.isEmpty ? "link" : selected
        let address = isAddress ? withMatchingParentheses(selected) : "https://"
        let start = part.location + 1, length = (title as NSString).length
        let rest = title == selected
            ? NSRange(location: start + length + 2, length: (address as NSString).length) : NSRange(location: start, length: length)
        return TextEdit(range: part, replacement: "[\(title)](\(address))", selection: rest)
    }

    /// Makes the selection a link to the note with that title.
    public static func noteLink(in text: String, selection: NSRange) -> TextEdit {
        let part = wrappableParts(of: text as NSString, in: selection).first ?? NSRange(location: selection.location, length: 0)
        let title = (text as NSString).substring(with: part)
        return TextEdit(
            range: part, replacement: "[[\(title)]]", selection: NSRange(location: part.location + 2, length: part.length))
    }

    /// An address may hold pairs of parentheses. A single one would end the link too early.
    static func withMatchingParentheses(_ address: String) -> String {
        var depth = 0
        for character in address where depth >= 0 { depth += character == "(" ? 1 : character == ")" ? -1 : 0 }
        return depth == 0 ? address : address.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    /// The heading or list marker of a line, after its indentation. Empty if there is none.
    private static func marker(in text: String, line: NSRange) -> NSRange {
        let string = text as NSString
        var start = line.location
        while start < NSMaxRange(line), isBlank(string.character(at: start)) { start += 1 }
        let end = lineMarker.firstMatch(in: text, range: line).map { NSMaxRange($0.range) } ?? start
        return NSRange(location: start, length: end - start)
    }

    private static func style(of marker: String) -> LineStyle {
        if marker.isEmpty { return .plain }
        if marker.hasPrefix("#") { return .heading(marker.filter { $0 == "#" }.count) }
        if marker.contains("[") { return .checkbox }
        return marker.first?.isNumber == true ? .numbered : .bullet
    }

    private static func newMarker(_ style: LineStyle, number: Int, replacing old: String) -> String {
        switch style {
        case .plain: ""
        case .heading(let level): String(repeating: "#", count: level) + " "
        case .bullet: "- "
        case .numbered: "\(number). "
        case .checkbox: old.contains("[") ? old : "- [ ] "
        }
    }

    // Constant patterns, so they cannot fail.
    // swiftlint:disable:next force_try
    private static let listItem = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+]|\d{1,9}\.) (\[[ xX]\](?: |$))?"#)
    private static let lineMarker = try! NSRegularExpression( // swiftlint:disable:this force_try
        pattern: #"^[ \t]*(?:#{1,6} |[-*+] (?:\[[ xX]\](?: |$))?|\d{1,9}\. )"#)

    /// The line at `location`, without its line break.
    private static func contents(of string: NSString, at location: Int) -> NSRange {
        var start = 0
        var end = 0
        string.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
        return NSRange(location: start, length: end - start)
    }

    /// The selected text on each line, without list markers and surrounding spaces.
    private static func wrappableParts(of string: NSString, in selection: NSRange) -> [NSRange] {
        var parts: [NSRange] = []
        var position = selection.location
        while position < NSMaxRange(selection) {
            let line = contents(of: string, at: position)
            var start = max(line.location, selection.location)
            var end = min(NSMaxRange(line), NSMaxRange(selection))
            if let marker = lineMarker.firstMatch(in: string as String, range: line) { start = max(start, NSMaxRange(marker.range)) }
            while start < end, isBlank(string.character(at: start)) { start += 1 }
            while start < end, isBlank(string.character(at: end - 1)) { end -= 1 }
            if start < end { parts.append(NSRange(location: start, length: end - start)) }
            position = NSMaxRange(string.lineRange(for: line))
        }
        return parts
    }

    private static func isBlank(_ unit: unichar) -> Bool { unit == 32 || unit == 9 }

    /// Whether the symbol is directly around the range. `***` counts as both `*` and `**`, but `**` does not count as `*`.
    /// Symbols at the ends inside the range count too: `**` that is half selected is not italic.
    private static func isWrapped(_ string: NSString, inside range: NSRange, by symbol: String) -> Bool {
        let unit = (symbol as NSString).character(at: 0)
        var before = 0
        while range.location - before > 0, string.character(at: range.location - before - 1) == unit { before += 1 }
        var after = 0
        while NSMaxRange(range) + after < string.length, string.character(at: NSMaxRange(range) + after) == unit { after += 1 }
        guard min(before, after) >= (symbol as NSString).length else { return false }
        var start = range.location, end = NSMaxRange(range)
        while start < end, string.character(at: start) == unit { start += 1 }
        while end > start, string.character(at: end - 1) == unit { end -= 1 }
        let count = min(before + start - range.location, after + NSMaxRange(range) - end)
        return (symbol as NSString).length == 1 ? count % 2 == 1 : count >= 2
    }
}
