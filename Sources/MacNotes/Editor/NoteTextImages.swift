import AppKit
import MacNotesCore

// MARK: Images as one character

extension NoteTextView {
    override func deleteBackward(_ sender: Any?) {
        if !deleteImage(at: selectedRange().location - 1) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        if !deleteImage(at: selectedRange().location) { super.deleteForward(sender) }
    }

    override func deleteBackwardByDecomposingPreviousCharacter(_ sender: Any?) {
        if !deleteImage(at: selectedRange().location - 1) { super.deleteBackwardByDecomposingPreviousCharacter(sender) }
    }

    override func deleteWordBackward(_ sender: Any?) {
        if !deleteWordWithImage(moveWordBackwardAndModifySelection) { super.deleteWordBackward(sender) }
    }

    override func deleteWordForward(_ sender: Any?) {
        if !deleteWordWithImage(moveWordForwardAndModifySelection) { super.deleteWordForward(sender) }
    }

    /// Otherwise only a hidden bracket would go, and the image would turn into its Markdown.
    private func deleteImage(at index: Int) -> Bool {
        guard selectedRange().length == 0, !hasMarkedText(), let range = imageRange(at: index) else { return false }
        apply(TextEdit(range: range, replacement: "", selection: NSRange(location: range.location, length: 0)))
        return true
    }

    /// The system would find words in the hidden Markdown. What `select` takes never ends inside an image.
    private func deleteWordWithImage(_ select: (Any?) -> Void) -> Bool {
        let cursor = selectedRange()
        guard isEditable, cursor.length == 0, !hasMarkedText() else { return false }
        select(nil)
        let word = selectedRange()
        setSelectedRange(cursor)
        guard word.length > 0, imageRange(at: word.location) != nil || imageRange(at: NSMaxRange(word) - 1) != nil else { return false }
        apply(TextEdit(range: word, replacement: "", selection: NSRange(location: word.location, length: 0)))
        return true
    }

    private func imageRange(at index: Int) -> NSRange? {
        guard let storage = textStorage, index >= 0, index < storage.length,
              // First whether there is one: where none begins or ends can take long to find out.
              let key = [NSAttributedString.Key.noteImage, .waitingImage].first(where: {
                  storage.attribute($0, at: index, effectiveRange: nil) != nil
              }) else { return nil }
        var range = NSRange()
        storage.attribute(key, at: index, longestEffectiveRange: &range, in: NSRange(location: 0, length: storage.length))
        return range
    }

    // MARK: Keeping the cursor out

    /// By place on the line, the system never gets past an image to the left. By order in the text it does.
    override func moveWordLeftAndModifySelection(_ sender: Any?) {
        let old = selectedRange()
        super.moveWordLeftAndModifySelection(sender)
        let isBehindImage = [old.location, NSMaxRange(old)].contains { imageRange(at: $0 - 1) != nil }
        if selectedRange() == old, isBehindImage { moveWordBackwardAndModifySelection(sender) }
    }

    /// The image that a position is inside of, and not just before or behind.
    private func imageAround(_ index: Int) -> NSRange? {
        imageRange(at: index).flatMap { $0.location < index ? $0 : nil }
    }

    /// With the whole of each image that they touch. An end that the keyboard moves into an image goes on to its other side.
    func outsideImages(_ ranges: [NSRange], from old: NSRange) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.map({ outsideImages($0, from: old) }) {
            // Two parts in the same image are one now, and the system does not take parts that overlap.
            if let last = result.last, range.location < NSMaxRange(last) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }

    private func outsideImages(_ range: NSRange, from old: NSRange) -> NSRange {
        if range.length == 0 {
            guard let image = imageAround(range.location) else { return range }
            return NSRange(location: old.location >= NSMaxRange(image) ? image.location : NSMaxRange(image), length: 0)
        }
        var start = range.location, end = NSMaxRange(range)
        if let image = imageAround(start) {
            let isLetGo = end == NSMaxRange(old) && old.location <= image.location && end >= NSMaxRange(image)
            start = isLetGo ? NSMaxRange(image) : image.location
        }
        if let image = imageAround(end) {
            let isLetGo = range.location == old.location && NSMaxRange(old) >= NSMaxRange(image) && start <= image.location
            end = isLetGo ? image.location : NSMaxRange(image)
        }
        return NSRange(location: start, length: end - start)
    }

    /// After styling: what the cursor is in can have become an image just now.
    func keepCursorOutOfImages() {
        let now = selectedRanges.map(\.rangeValue), outside = outsideImages(now, from: selectedRange())
        if outside != now { setSelectedRanges(outside.map { NSValue(range: $0) }, affinity: selectionAffinity, stillSelecting: false) }
    }

    /// On the right half of an image the system finds the position after its first character.
    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        let index = super.characterIndexForInsertion(at: point)
        return imageAround(index).map { NSMaxRange($0) } ?? index
    }

    /// The same for a click and for what is selected with the mouse. Other positions inside come from moving by words, and are
    /// left to `setSelectedRanges`, which knows the direction.
    override func selectionRange(forProposedRange proposed: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        let range = super.selectionRange(forProposedRange: proposed, granularity: granularity)
        if range.length == 0, let image = imageAround(range.location), range.location > image.location + 1 { return range }
        return outsideImages(range, from: NSRange(location: 0, length: 0))
    }
}
