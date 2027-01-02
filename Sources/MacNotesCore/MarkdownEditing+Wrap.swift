import Foundation

/// Bold, italic, strikethrough, highlight and code: the styles with the same symbols before and after the text.
extension MarkdownEditing {
    /// Puts `symbol` around the selection, or takes the style away if all of it has it. Several lines are wrapped one by one,
    /// because no style crosses a line break.
    public static func toggleWrap(in text: String, selection: NSRange, with symbol: String) -> TextEdit {
        wrapping(text, selection, with: symbol).edit
    }

    /// Also whether the style is taken away. The length does not tell: symbols inside the selection go in both cases.
    public static func wrapping(_ text: String, _ selection: NSRange, with symbol: String) -> (edit: TextEdit, isRemoving: Bool) {
        let string = text as NSString, length = (symbol as NSString).length
        let parts = wrappableParts(of: string, in: selection).map { part in
            (range: part, styled: styledParts(of: text, near: part, by: symbol))
        }
        let only = parts.count == 1 ? parts[0].range : NSRange(location: selection.location, length: 0)
        // Also when the symbols style nothing, such as those around a cursor.
        if parts.count <= 1, parts.allSatisfy({ $0.styled.all.count < 2 }), isWrapped(string, inside: only, by: symbol) {
            return (TextEdit(
                range: NSRange(location: only.location - length, length: only.length + 2 * length),
                replacement: string.substring(with: only), selection: NSRange(location: only.location - length, length: only.length)), true)
        }
        guard let first = parts.first, let last = parts.last else {
            let cursor = NSRange(location: only.location + length, length: 0)
            return (TextEdit(range: only, replacement: symbol + symbol, selection: cursor), false)
        }

        if parts.allSatisfy(\.styled.isComplete) {
            let symbols = parts.flatMap { part in
                symbols(of: part.styled.all.filter { $0.whole.intersection(part.range) != nil })
            }
            let selected = first.range.location..<NSMaxRange(last.range)
            return (edit(string, symbols.map { Change(range: $0, new: "") }, selecting: selected), true)
        }
        var changes: [Change] = []
        var start = first.range.location, end = NSMaxRange(last.range)
        for (index, part) in parts.enumerated() where !part.styled.isComplete {
            // A style cannot be within itself, so it goes around the parts that have it already, and these lose their symbols.
            let whole = part.styled.all.reduce(part.range) { $0.union($1.whole) }
            changes.append(Change(range: NSRange(location: whole.location, length: 0), new: symbol))
            changes += symbols(of: part.styled.all).map { Change(range: $0, new: "") }
            changes.append(Change(range: NSRange(location: NSMaxRange(whole), length: 0), new: symbol))
            if index == 0 { start = whole.location }
            if index == parts.count - 1 { end = NSMaxRange(whole) }
        }
        return (edit(string, changes, selecting: start..<end), false)
    }

    /// A part of a line that has the style, with its own symbols.
    private struct StyledPart {
        let open, close: NSRange
        var whole: NSRange { open.union(close) }
    }

    /// The parts with the style that the range touches, and whether all of the range has it.
    private static func styledParts(of text: String, near range: NSRange, by symbol: String) -> (all: [StyledPart], isComplete: Bool) {
        let length = (symbol as NSString).length, spans = MarkdownStyler.spans(in: text, range: range)
        let symbols = spans.filter { $0.kind == .symbol }.map(\.range)
        let opening = Dictionary(symbols.map { (NSMaxRange($0), $0) }) { first, _ in first }
        let closing = Dictionary(symbols.map { ($0.location, $0) }) { first, _ in first }
        let contents = spans.filter { $0.kind == kind(of: symbol) }.map(\.range).sorted { $0.location < $1.location }
        let parts = contents.compactMap { content -> StyledPart? in
            guard let open = opening[content.location], let close = closing[NSMaxRange(content)] else { return nil }
            // Of the three symbols of bold and italic, the outer ones.
            return StyledPart(
                open: NSRange(location: open.location, length: length),
                close: NSRange(location: NSMaxRange(close) - length, length: length))
        }
        .filter { $0.whole.location <= NSMaxRange(range) && NSMaxRange($0.whole) >= range.location }

        var rest = IndexSet(integersIn: range.location..<NSMaxRange(range))
        for range in (symbols + contents).sorted(by: { $0.location < $1.location }) {
            rest.remove(integersIn: range.location..<NSMaxRange(range))
        }
        let string = text as NSString
        return (parts, !parts.isEmpty && rest.allSatisfy { isBlank(string.character(at: $0)) })
    }

    private static func kind(of symbol: String) -> MarkdownSpan.Kind {
        switch symbol {
        case "**": .bold
        case "~~": .strikethrough
        case "==": .highlight
        case "`": .code
        default: .italic
        }
    }

    private static func symbols(of parts: [StyledPart]) -> [NSRange] {
        parts.flatMap { [$0.open, $0.close] }.sorted { $0.location < $1.location }
    }

    private struct Change { let range: NSRange, new: String }

    /// All changes in one go, which are in order. What is put in at the ends of the selection stays outside it.
    private static func edit(_ string: NSString, _ changes: [Change], selecting selection: Range<Int>) -> TextEdit {
        let start = changes.first?.range.location ?? selection.lowerBound
        let result = NSMutableString()
        var position = start, selected = (start: selection.lowerBound, end: selection.upperBound)
        for change in changes {
            let (place, end) = (change.range.location, NSMaxRange(change.range)), added = (change.new as NSString).length
            result.append(string.substring(with: NSRange(position..<place)))
            result.append(change.new)
            position = end
            selected.start += (place <= selection.lowerBound ? added : 0) - max(0, min(end, selection.lowerBound) - place)
            selected.end += (place < selection.upperBound ? added : 0) - max(0, min(end, selection.upperBound) - place)
        }
        return TextEdit(
            range: NSRange(start..<position), replacement: result as String,
            selection: NSRange(selected.start..<max(selected.start, selected.end)))
    }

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
