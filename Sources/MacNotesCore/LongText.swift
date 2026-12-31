import Foundation

/// How much of a text a note can show. The system measures all lines again and again while it lays them out, so a file of 10 MB would
/// stop the app for hours, and again at every start.
public enum LongText {
    private static let mostCharacters = 250_000, mostLines = 10_000
    /// Of those that can be a part of Markdown.
    private static let mostSymbols = 50_000

    /// The beginning, up to a whole line if that does not leave out much. nil if all of the text can be shown.
    public static func shown(_ text: String) -> String? {
        // Quick for most notes. UTF-8 is never shorter than UTF-16.
        guard text.utf8.count > mostLines else { return nil }
        let string = text as NSString
        return end(of: string).map(string.substring(to:))
    }

    public static func isTooLong(_ text: NSString) -> Bool { text.length > mostLines && end(of: text) != nil }

    private static func end(of text: NSString) -> Int? {
        var units = [unichar](repeating: 0, count: min(text.length, mostCharacters + 1))
        text.getCharacters(&units, range: NSRange(location: 0, length: units.count))
        var lines = 0, symbols = 0, lineStart = 0
        for (index, unit) in units.enumerated() {
            // Windows ends a line with two characters.
            let isSecondHalf = unit == 10 && index > 0 && units[index - 1] == 13
            if index == mostCharacters || symbols == mostSymbols || lines == mostLines && !isSecondHalf {
                if lineStart > 0, index - lineStart <= index / 10 { return lineStart }
                return UTF16.isTrailSurrogate(unit) ? index - 1 : index
            }
            switch unit {
            case 10 where isSecondHalf: lineStart = index + 1
            case 10, 13, 0x85, 0x2028, 0x2029: (lines, lineStart) = (lines + 1, index + 1)
            case 33, 42, 61, 91, 95, 96, 126: symbols += 1 // ! * = [ _ ` ~
            default: break
            }
        }
        return nil
    }
}
