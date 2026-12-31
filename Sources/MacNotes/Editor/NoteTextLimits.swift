import AppKit
import MacNotesCore

extension NoteTextView {
    /// Whether the note shows this text, or its beginning.
    func shows(_ text: String) -> Bool { (wholeText ?? string).isWritten(like: text) }

    /// Only the beginning is shown. It must not be changed: what is not shown would be lost.
    var isCut: Bool { wholeText != nil }

    /// Refuses what would make the text too long to be shown.
    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard !isCut else { return false }
        if let replacementStrings, becomesTooLong(ranges.map(\.rangeValue), replacementStrings) {
            onTooLong?()
            return false
        }
        return super.shouldChangeText(inRanges: ranges, replacementStrings: replacementStrings)
    }

    private func becomesTooLong(_ ranges: [NSRange], _ replacements: [String]) -> Bool {
        let added = replacements.reduce(0) { $0 + $1.utf16.count }, removed = ranges.reduce(0) { $0 + $1.length }
        guard added > 0, ranges.count == replacements.count, length + added - removed > 10_000 else { return false }
        let result = NSMutableString(string: string)
        for (range, text) in zip(ranges, replacements).sorted(by: { $0.0.location > $1.0.location }) {
            result.replaceCharacters(in: range, with: text)
        }
        return LongText.isTooLong(result)
    }
}

/// What the service "New MacNotes Note" accepts. Any app can call it, as often as it likes.
struct ServiceLimit {
    private static let mostNotes = 10, period: TimeInterval = 60
    private var times: [TimeInterval] = []

    /// Why there is no note now, or nil.
    mutating func refusal(at time: TimeInterval) -> String? {
        times.removeAll { time - $0 > Self.period }
        guard times.count < Self.mostNotes else { return "MacNotes made many notes in a short time. Try again in a minute." }
        times.append(time)
        return nil
    }

    static func refusal(of text: String) -> String? {
        LongText.shown(text) != nil ? "The text is too long for a note. Select a smaller part." : nil
    }
}
