import CoreGraphics
import Foundation

public enum NoteState: Codable, Equatable, Sendable {
    case onScreen, hidden, trashed(Date)
}

public enum PositionMode: String, Codable, CaseIterable, Sendable {
    case onTop, normal, desktop
}

public struct FollowedApp: Codable, Hashable, Sendable {
    public let bundleID: String
    /// To show in menus, also when the app is not running.
    public let name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// For showing only some notes, by hand or with a Focus. The user can change them all; notes only know their ids.
public struct NoteGroup: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String

    public init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = name
    }

    public static let maximumCount = 12

    /// The ids are those of the two groups that were built in before 0.5.
    public static let standard = [NoteGroup(id: "work", name: "Work"), NoteGroup(id: "home", name: "Home")]

    public var title: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Group" : String(name.prefix(40))
    }

    /// Each id once, and not too many.
    public static func valid(_ groups: [NoteGroup]) -> [NoteGroup] {
        var seen: Set<String> = []
        return Array(groups.filter { seen.insert($0.id).inserted }.prefix(maximumCount))
    }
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
    /// When a ringing alarm rings again. The alarm itself keeps its time, so that its repeats do not move.
    public var snoozedUntil: Date?
    public var alarmRepeat: AlarmRepeat?
    /// The time that was chosen for the alarm, in minutes since the start of the week on Sunday. Repeats keep it.
    var alarmMinutes: Int?
    /// Only the strip at the top is shown. `frame` stays the one of the whole note.
    public var isFolded = false
    /// First in the library.
    public var isPinned = false
    /// Shown only while this app is in front.
    public var app: FollowedApp?
    /// It is on top only because it follows an app, and goes back to the desktop when it no longer does.
    public var isOnTopForApp = false
    /// The id of a `NoteGroup`. It may have been deleted since.
    public var group: String?
    /// The id of a `NoteLabel`. It may have been deleted since.
    public var label: String?
    var labelChange: LabelChange?
    /// Set while it has a label that it got by itself, for its ticked boxes.
    var ruleLabel: RuleLabel?
    /// The text cannot be changed by mistake. Boxes can still be ticked.
    public var isLocked = false
    /// Lets through what is behind it while it is not used.
    public var isTransparent = false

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

    /// nil if nothing is written that could be one.
    public var writtenTitle: String? { plainLines(1).first }

    public var title: String { writtenTitle ?? (NoteImages.paths(in: text).isEmpty ? "New note" : "Image") }

    /// The first few lines after the title, on one line.
    public var excerpt: String { plainLines(6).dropFirst().joined(separator: " ") }

    public var progress: (done: Int, total: Int)? {
        let boxes = MarkdownStyler.checkboxes(in: text)
        return boxes.isEmpty ? nil : (boxes.filter(\.isDone).count, boxes.count)
    }

    /// Notes without a group are always shown. A group that was deleted counts as none, so that no note disappears.
    public func isShown(in active: String?, of groups: [String]) -> Bool {
        guard let active, groups.contains(active), let group, groups.contains(group) else { return true }
        return group == active
    }

    /// The first lines that say something, without Markdown symbols and list markers.
    private func plainLines(_ limit: Int) -> [String] {
        var result: [String] = []
        var rest = text[...]
        // Line by line, because the rest of the text can be very long.
        while !rest.isEmpty {
            // Long enough for a link with a very long address.
            let line = rest.prefix(10_000).prefix { !$0.isNewline }
            let trimmed = Self.plain(String(line))
            // More than fits anywhere it is shown.
            if !trimmed.isEmpty { result.append(String(trimmed.prefix(400))) }
            if result.count == limit { break }
            rest = rest[line.endIndex...].drop { !$0.isNewline }.dropFirst()
        }
        return result
    }

    /// A line without Markdown symbols and list markers.
    static func plain(_ line: String) -> String {
        let plain = NSMutableString(string: line)
        let marks = MarkdownStyler.spans(in: line).filter { span in
            switch span.kind {
            case .symbol, .bullet, .number, .checkbox, .image: true
            default: false
            }
        }
        for mark in marks.sorted(by: { $0.range.location > $1.range.location }) { plain.deleteCharacters(in: mark.range) }
        return plain.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
