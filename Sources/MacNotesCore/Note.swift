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
    public let id: String
    public var text: String
    public let created: Date
    public var modified: Date
    public var state: NoteState
    /// Where the paper is on screen; nil until the note has been placed.
    public var frame: CGRect?
    public var position: PositionMode
    public var style: NoteStyle

    public init(
        id: String, text: String, created: Date, modified: Date, state: NoteState = .onScreen,
        frame: CGRect? = nil, position: PositionMode = .onTop, style: NoteStyle = .standard
    ) {
        self.id = id
        self.text = text
        self.created = created
        self.modified = modified
        self.state = state
        self.frame = frame
        self.position = position
        self.style = style
    }

    public var title: String { plainLines.first ?? "New note" }

    /// The text after the title, on one line.
    public var excerpt: String { plainLines.dropFirst().joined(separator: " ") }

    public var progress: (done: Int, total: Int)? {
        let boxes = lines.compactMap { $0.wholeMatch(of: Self.checkbox)?.output.1 }
        return boxes.isEmpty ? nil : (boxes.filter { $0 != " " }.count, boxes.count)
    }

    private var lines: [Substring] { text.split(whereSeparator: \.isNewline) }

    /// The lines that say something, without their heading or list marker.
    private var plainLines: [String] {
        lines.map { $0.replacing(Self.lineMarker, with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    nonisolated(unsafe) private static let checkbox = #/\s*[-*+] \[([ xX])\](?: .*)?/#
    nonisolated(unsafe) private static let lineMarker = #/^\s*(?:#{1,6} |(?:[-*+]|\d+\.) (?:\[[ xX]\](?: |$))?)/#
}
