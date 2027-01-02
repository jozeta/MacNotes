import AppKit
import MacNotesCore

// MARK: Styles for several selected parts

extension NoteTextView {
    func toggleWrap(_ symbol: String) {
        let all = string, text = all as NSString
        var parts = selectedRanges.map(\.rangeValue)
        if parts.count > 1 {
            // A column can go past the end of a line, where there is nothing to style.
            parts.removeAll { text.substring(with: $0).allSatisfy(\.isWhitespace) }
        }
        let edits = parts.map { MarkdownEditing.toggleWrap(in: all, selection: $0, with: symbol) }
        toggle(edits) { ($0.replacement as NSString).length < $0.range.length }
    }

    func toggleLines(_ style: LineStyle) {
        let all = string
        let edits = selectedBlocks.map { MarkdownEditing.toggleLines(in: all, selection: $0, style: style) }
        toggle(edits) { edit in
            let plain = MarkdownEditing.toggleLines(in: all, selection: edit.range, style: .plain)
            return style != .plain && plain.replacement == edit.replacement
        }
    }

    /// A style is taken away only if all parts have it. Otherwise the parts without it get it.
    private func toggle(_ edits: [TextEdit], isRemoving: (TextEdit) -> Bool) {
        guard edits.count > 1 else { return apply(edits) }
        let adding = edits.filter { !isRemoving($0) }
        var end = 0
        // Two parts can share a symbol, which can be taken away only once.
        apply((adding.isEmpty ? edits : adding).filter { edit in
            guard edit.range.location >= end else { return false }
            end = NSMaxRange(edit.range)
            return true
        })
    }

    /// Parts on the same line, or on lines that follow each other, are one: a column becomes one list.
    private var selectedBlocks: [NSRange] {
        let text = string as NSString
        var blocks: [NSRange] = []
        for part in selectedRanges.map(\.rangeValue) {
            if let last = blocks.last, text.lineRange(for: part).location <= NSMaxRange(text.lineRange(for: last)) {
                blocks[blocks.count - 1] = NSUnionRange(last, part)
            } else {
                blocks.append(part)
            }
        }
        return blocks
    }
}
