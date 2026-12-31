import Foundation

/// A date in the text of a note that could become its alarm.
public struct DateOffer: Equatable, Sendable {
    public let date: Date
    /// As it is written.
    public let words: String

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
    /// Further away it is more likely a number of something else.
    private static let longest: TimeInterval = 366 * 86400

    /// The first one that is still to come. Not in code, addresses and what has been ticked off. Works offline.
    public static func find(in text: String, now: Date, calendar: Calendar = .current) -> DateOffer? {
        for line in text.split(whereSeparator: \.isNewline) {
            guard let line = readable(String(line.prefix(1000))) else { continue }
            let string = line as NSString
            for match in detector?.matches(in: line, range: NSRange(location: 0, length: string.length)) ?? [] {
                let words = string.substring(with: match.range)
                guard var date = match.date else { continue }
                // The detector says noon when there is no time.
                if calendar.dateComponents([.hour, .minute], from: date) == DateComponents(hour: 12, minute: 0), !saysNoon(words) {
                    date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
                }
                if date > now, date < now + longest { return DateOffer(date: date, words: words) }
            }
        }
        return nil
    }

    /// Without its symbols; nil if it is done.
    private static func readable(_ line: String) -> String? {
        let result = NSMutableString(string: line)
        for span in MarkdownStyler.spans(in: line).sorted(by: { $0.range.location > $1.range.location }) {
            switch span.kind {
            case .checkbox(true): return nil
            // What is around it must not be read together.
            case .code: result.replaceCharacters(in: span.range, with: "|")
            case .symbol, .checkbox, .bullet, .number, .image: result.deleteCharacters(in: span.range)
            default: break
            }
        }
        return result as String
    }

    private static func saysNoon(_ words: String) -> Bool {
        let noon = #"\b12[:.]00|\b12 ?p\.?m|\b(at|kl\.?|klockan) ?12\b|noon|lunch|middag"#
        return words == "12" || words.range(of: noon, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
