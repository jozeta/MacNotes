import Foundation

/// Properties of a note that a label can set. nil leaves the note as it is.
public struct NoteTraits: Codable, Hashable, Sendable {
    public var position: PositionMode?
    public var color: RGB?
    public var group: NoteGroup?
    public var isPinned: Bool?
    public var isFolded: Bool?

    public init(
        position: PositionMode? = nil, color: RGB? = nil, group: NoteGroup? = nil, isPinned: Bool? = nil, isFolded: Bool? = nil
    ) {
        self.position = position
        self.color = color
        self.group = group
        self.isPinned = isPinned
        self.isFolded = isFolded
    }

    /// As the note is now.
    init(_ note: Note) {
        self.init(
            position: note.chosenPosition, color: note.color, group: note.group, isPinned: note.isPinned, isFolded: note.isFolded)
    }

    /// What it does not know, from a later version, is left out: it must not make all notes or labels unreadable.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        position = try? values.decode(PositionMode.self, forKey: .position)
        color = try? values.decode(RGB.self, forKey: .color)
        group = try? values.decode(NoteGroup.self, forKey: .group)
        isPinned = try? values.decode(Bool.self, forKey: .isPinned)
        isFolded = try? values.decode(Bool.self, forKey: .isFolded)
    }
}

/// What the label of a note has set, and what was there before.
struct LabelChange: Codable, Hashable, Sendable {
    let set, before: NoteTraits
    /// The app that the user had put the note behind.
    let behind: FollowedApp?
}

extension Note {
    /// Without the change that only keeps it above the app it follows.
    var chosenPosition: PositionMode { isOnTopForApp ? .desktop : position }

    private mutating func place(_ position: PositionMode) {
        // Below all windows, the app itself would cover the note.
        isOnTopForApp = app != nil && position == .desktop
        self.position = isOnTopForApp ? .onTop : position
    }

    public mutating func follow(_ app: FollowedApp?) {
        let position = chosenPosition
        self.app = app
        place(position)
    }

    /// Gives the note a label with its properties. Those of the label before it are taken back, except what was changed
    /// since. An alarm is only added, never removed or moved.
    public mutating func setLabel(_ label: NoteLabel?, now: Date) {
        takeBackLabelProperties()
        self.label = label?.id
        guard let label else { return }
        let set = label.traits
        labelChange = set == NoteTraits() ? nil : LabelChange(
            set: set, before: NoteTraits(self), behind: position == .desktop ? app : nil)
        if let position = set.position, position != chosenPosition { place(position) }
        if let color = set.color { self.color = color }
        if let group = set.group { self.group = group }
        if let isPinned = set.isPinned { self.isPinned = isPinned }
        if let isFolded = set.isFolded { self.isFolded = isFolded }
        if alarm == nil, let preset = label.alarm { setAlarm(preset.date(after: now)) }
    }

    /// Its label was deleted. The note still knows which one it was, in case it is restored.
    public mutating func takeBackLabelProperties() {
        if let labelChange { takeBack(labelChange) }
        labelChange = nil
    }

    private mutating func takeBack(_ change: LabelChange) {
        let (set, before) = (change.set, change.before)
        // Only the user puts a note behind its app, so that stays.
        let isBehindApp = app != nil && position == .desktop
        if !isBehindApp, set.position == chosenPosition, let position = before.position {
            place(position)
            if isOnTopForApp, change.behind?.bundleID == app?.bundleID { (self.position, isOnTopForApp) = (.desktop, false) }
        }
        if set.color == color, let color = before.color { self.color = color }
        if set.group != nil, set.group == group { group = before.group }
        if set.isPinned == isPinned { isPinned = before.isPinned ?? false }
        if set.isFolded == isFolded { isFolded = before.isFolded ?? false }
    }
}
