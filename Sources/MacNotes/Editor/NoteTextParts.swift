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
        toggle(parts.map { MarkdownEditing.wrapping(all, $0, with: symbol) })
    }

    func toggleLines(_ style: LineStyle) {
        let all = string
        toggle(selectedBlocks.map { block in
            let edit = MarkdownEditing.toggleLines(in: all, selection: block, style: style)
            let plain = MarkdownEditing.toggleLines(in: all, selection: edit.range, style: .plain)
            return (edit, style != .plain && plain.replacement == edit.replacement)
        })
    }

    /// A style is taken away only if all parts have it. Otherwise the parts without it get it.
    private func toggle(_ changes: [(edit: TextEdit, isRemoving: Bool)]) {
        guard changes.count > 1 else { return apply(changes.map(\.edit)) }
        let adding = changes.filter { !$0.isRemoving }
        var end = 0
        // Two parts can share a symbol, which can be taken away only once.
        apply((adding.isEmpty ? changes : adding).map(\.edit).filter { edit in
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
