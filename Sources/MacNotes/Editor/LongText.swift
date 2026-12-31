import AppKit
import MacNotesCore

/// How much of a text a note can show. The system measures all lines again and again while it lays them out, so a file of 10 MB would
/// stop the app for hours, and again at every start.
enum LongText {
    private static let mostCharacters = 250_000, mostLines = 10_000
    /// Of those that can be a part of Markdown.
    private static let mostSymbols = 50_000

    /// The beginning, up to a whole line if possible. nil if all of the text can be shown.
    static func shown(_ text: String) -> String? {
        // Quick for most notes. UTF-8 is never shorter than UTF-16.
        guard text.utf8.count > mostLines else { return nil }
        let string = text as NSString
        return end(of: string).map(string.substring(to:))
    }

    static func isTooLong(_ text: NSString) -> Bool { text.length > mostLines && end(of: text) != nil }

    private static func end(of text: NSString) -> Int? {
        var units = [unichar](repeating: 0, count: min(text.length, mostCharacters + 1))
        text.getCharacters(&units, range: NSRange(location: 0, length: units.count))
        var lines = 0, symbols = 0, lineStart = 0
        for (index, unit) in units.enumerated() {
            if index == mostCharacters || lines == mostLines || symbols == mostSymbols {
                if lineStart > 0 { return lineStart }
                return UTF16.isTrailSurrogate(unit) ? index - 1 : index
            }
            switch unit {
            case 10, 13, 0x85, 0x2028, 0x2029: (lines, lineStart) = (lines + 1, index + 1)
            case 33, 42, 61, 91, 95, 96, 126: symbols += 1 // ! * = [ _ ` ~
            default: break
            }
        }
        return nil
    }
}

extension NoteTextView {
    /// Whether the note shows this text, or its beginning.
    func shows(_ text: String) -> Bool { (wholeText ?? string).isWritten(like: text) }

    /// Only the beginning is shown. It must not be changed: what is not shown would be lost.
    var isCut: Bool { wholeText != nil }

    /// Refuses what would make the text too long to be shown.
    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard !isCut else { return false }
        if let replacementStrings, !hasMarkedText(), becomesTooLong(ranges.map(\.rangeValue), replacementStrings) {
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
    static let longestText = 1_000_000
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
        text.utf16.count > longestText ? "The text is too long for a note. Select a smaller part." : nil
    }
}
