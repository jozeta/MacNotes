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
        let changes = MarkdownEditing.wrapping(all, parts, with: symbol)
        toggle(zip(parts, changes).map { PartChange(part: $0, edit: $1.edit, isRemoving: $1.isRemoving) })
    }

    func toggleLines(_ style: LineStyle) {
        let all = string
        toggle(selectedBlocks.map { block in
            let edit = MarkdownEditing.toggleLines(in: all, selection: block, style: style)
            let plain = MarkdownEditing.toggleLines(in: all, selection: edit.range, style: .plain)
            return PartChange(part: block, edit: edit, isRemoving: style != .plain && plain.replacement == edit.replacement)
        })
    }

    private struct PartChange { let part: NSRange, edit: TextEdit, isRemoving: Bool }

    /// A style is taken away only if all parts have it. Otherwise the parts without it get it.
    private func toggle(_ changes: [PartChange]) {
        guard changes.count > 1 else { return apply(changes.map(\.edit)) }
        let isAdding = changes.contains { !$0.isRemoving }, text = string as NSString
        var result: [(edit: TextEdit, isKept: Bool)] = []
        for change in changes {
            let isKept = isAdding && change.isRemoving, part = change.part
            // What has the style already stays as it is, and selected.
            let edit = isKept ? TextEdit(range: part, replacement: text.substring(with: part), selection: part) : change.edit
            func overlapsLast() -> Bool { result.last.map { edit.range.location < NSMaxRange($0.edit.range) } ?? false }
            // Two parts can share a symbol, which can be taken away only once. A real change goes before none.
            while !isKept, result.last?.isKept == true, overlapsLast() { result.removeLast() }
            if !overlapsLast() { result.append((edit, isKept)) }
        }
        apply(result.map(\.edit))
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
