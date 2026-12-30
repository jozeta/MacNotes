import CoreGraphics
import Foundation

public enum NoteState: Codable, Equatable, Sendable {
    case onScreen, hidden, trashed(Date)
}

public enum PositionMode: String, Codable, CaseIterable, Sendable {
    case onTop, normal, desktop
}

public struct Note: Identifiable, Equatable, Sendable {
    /// Also the name of the note's file, without ".md".
    public internal(set) var id: String
    public var text: String
    public let created: Date
    public var modified: Date
    public var state: NoteState
    /// Where the paper is on screen; nil until the note has been placed.
    public var frame: CGRect?
    /// The displays that were connected when the note got its place. Its coordinates only mean something with these.
    public var displays: [CGRect]?
    public var position: PositionMode
    public var color: RGB
    /// Stays set while it rings, until it is dismissed.
    public var alarm: Date?

    public init(
        id: String, text: String, created: Date, modified: Date, state: NoteState = .onScreen,
        frame: CGRect? = nil, position: PositionMode = .desktop, color: RGB = .yellow, alarm: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.created = created
        self.modified = modified
        self.state = state
        self.frame = frame
        self.position = position
        self.color = color
        self.alarm = alarm
    }

    public var title: String { plainLines(1).first ?? "New note" }

    /// The first few lines after the title, on one line.
    public var excerpt: String { plainLines(6).dropFirst().joined(separator: " ") }

    public var progress: (done: Int, total: Int)? {
        let boxes = MarkdownStyler.spans(in: text).compactMap { span -> Bool? in
            if case .checkbox(let done) = span.kind { done } else { nil }
        }
        return boxes.isEmpty ? nil : (boxes.filter { $0 }.count, boxes.count)
    }

    /// The first lines that say something, without Markdown symbols and list markers.
    private func plainLines(_ limit: Int) -> [String] {
        var result: [String] = []
        for wholeLine in text.split(whereSeparator: \.isNewline) {
            if result.count == limit { break }
            // Long enough for a link with a very long address.
            let line = wholeLine.prefix(10_000)
            let plain = NSMutableString(string: String(line))
            let marks = MarkdownStyler.spans(in: String(line)).filter { span in
                switch span.kind {
                case .symbol, .bullet, .number, .checkbox: true
                default: false
                }
            }
            for mark in marks.sorted(by: { $0.range.location > $1.range.location }) { plain.deleteCharacters(in: mark.range) }
            let trimmed = plain.trimmingCharacters(in: .whitespaces)
            // More than fits anywhere it is shown.
            if !trimmed.isEmpty { result.append(String(trimmed.prefix(400))) }
        }
        return result
    }
}
