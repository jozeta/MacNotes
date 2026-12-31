import Foundation

/// Properties of a note that a label can set. nil leaves the note as it is.
public struct NoteTraits: Codable, Hashable, Sendable {
    public var position: PositionMode?
    public var color: RGB?
    /// The id of a `NoteGroup`.
    public var group: String?
    public var isPinned: Bool?
    public var isFolded: Bool?

    public init(
        position: PositionMode? = nil, color: RGB? = nil, group: String? = nil, isPinned: Bool? = nil, isFolded: Bool? = nil
    ) {
        self.position = position
        self.color = color
        self.group = group
        self.isPinned = isPinned
        self.isFolded = isFolded
    }

    /// With those of `other` where it has none.
    func filled(from other: NoteTraits?) -> NoteTraits {
        NoteTraits(
            position: position ?? other?.position, color: color ?? other?.color, group: group ?? other?.group,
            isPinned: isPinned ?? other?.isPinned, isFolded: isFolded ?? other?.isFolded)
    }

    /// What it does not know, from a later version, is left out: it must not make all notes or labels unreadable.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        position = try? values.decode(PositionMode.self, forKey: .position)
        color = try? values.decode(RGB.self, forKey: .color)
        group = try? values.decode(String.self, forKey: .group)
        isPinned = try? values.decode(Bool.self, forKey: .isPinned)
        isFolded = try? values.decode(Bool.self, forKey: .isFolded)
    }
}

/// What the label of a note has set.
struct LabelChange: Codable, Hashable, Sendable {
    var set = NoteTraits()
    var alarm: Date?
    /// The label was deleted, and the note has the defaults since.
    var isTakenBack: Bool?
    /// Always empty. 0.4.0 cannot read the library without it.
    private(set) var before = NoteTraits()
}

extension Note {
    /// Without the change that only keeps it above the app it follows.
    var chosenPosition: PositionMode { isOnTopForApp ? .desktop : position }

    mutating func place(_ position: PositionMode) {
        // Below all windows, the app itself would cover the note.
        isOnTopForApp = app != nil && position == .desktop
        self.position = isOnTopForApp ? .onTop : position
    }

    public mutating func follow(_ app: FollowedApp?) {
        let position = chosenPosition
        self.app = app
        place(position)
    }

    /// Gives the note a label with its properties. What the label before it has set goes back to the defaults, except what was
    /// changed since. `old` is that label as it is now, with properties it may have got later.
    public mutating func setLabel(_ label: NoteLabel?, replacing old: NoteLabel? = nil, defaults: NoteTraits, now: Date) {
        // The same label again does not postpone its alarm.
        let alarmToKeep = label?.id == self.label ? labelChange?.alarm : nil
        if alarmToKeep != nil { labelChange?.alarm = nil }
        takeBack(labelChange, of: old, defaults: defaults)
        labelChange = nil
        ruleLabel = nil
        self.label = label?.id
        guard let label else { return }
        let set = label.traits
        var change = LabelChange(set: set, alarm: alarmToKeep)
        if let position = set.position, position != chosenPosition { place(position) }
        if let color = set.color { self.color = color }
        if let group = set.group { self.group = group }
        if let isPinned = set.isPinned { self.isPinned = isPinned }
        if let isFolded = set.isFolded { self.isFolded = isFolded }
        if alarm == nil, let preset = label.alarm {
            setAlarm(preset.date(after: now))
            change.alarm = alarm
        }
        labelChange = change == LabelChange() ? nil : change
    }

    /// Its label was deleted. Done only once: the note still knows which label it was, in case that is restored.
    public mutating func labelWasDeleted(_ label: NoteLabel, defaults: NoteTraits) {
        guard labelChange?.isTakenBack != true else { return }
        let old = traits
        takeBack(labelChange, of: label, defaults: defaults)
        labelChange = LabelChange(isTakenBack: true)
        // These values are not the user's either: they give way when the label from before comes back.
        guard var rule = ruleLabel else { return }
        let now = traits
        if old.position == rule.new.position { rule.new.position = now.position }
        if old.color == rule.new.color { rule.new.color = now.color }
        if old.group == rule.new.group { rule.new.group = now.group }
        if old.isPinned == rule.new.isPinned { rule.new.isPinned = now.isPinned }
        if old.isFolded == rule.new.isFolded { rule.new.isFolded = now.isFolded }
        ruleLabel = rule
    }

    /// Its label exists. It may have been deleted before.
    public mutating func labelExists() {
        if labelChange?.isTakenBack == true { labelChange = nil }
    }

    private mutating func takeBack(_ change: LabelChange?, of label: NoteLabel?, defaults: NoteTraits) {
        let set = (change?.set ?? NoteTraits()).filled(from: label?.traits)
        // Only the user puts a note behind its app, so that stays.
        let isBehindApp = app != nil && position == .desktop
        if !isBehindApp, set.position == chosenPosition { place(defaults.position ?? .desktop) }
        if set.color == color { color = defaults.color ?? .yellow }
        if set.group != nil, set.group == group { group = defaults.group }
        if set.isPinned == isPinned { isPinned = defaults.isPinned ?? false }
        if set.isFolded == isFolded { isFolded = defaults.isFolded ?? false }
        if let set = change?.alarm, set == alarm, snoozedUntil == nil, alarmRepeat == nil { setAlarm(nil) }
    }
}
