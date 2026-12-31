import Foundation

/// What can give a note a label without the user choosing it. Never another label, so rules cannot start each other.
public enum LabelTrigger: String, Codable, CaseIterable, Sendable {
    case allTicked, alarmRings
}

/// A label that a note got for its ticked boxes, and how the note was before.
struct RuleLabel: Codable, Hashable, Sendable {
    let given: String
    let before: String?
    /// Of the label before. Its alarm is gone once the user has set or ended one.
    var change: LabelChange?
    let date: Date
    /// The properties of the note before and after it got the label. What differs now was changed since, and stays.
    let old: NoteTraits
    var new: NoteTraits
}

extension Note {
    private var isAllTicked: Bool { progress.map { $0.done == $0.total } ?? false }

    /// Ticking the last box gives the label for it, and opening one gives the old label back. A label that was chosen by
    /// hand stays.
    mutating func textChanged(from old: String, labels: [NoteLabel], defaults: NoteTraits, now: Date) {
        let label = labels.first { $0.trigger == .allTicked }
        guard label != nil || ruleLabel != nil else { return }
        var before = self
        before.text = old
        guard before.isAllTicked != isAllTicked else { return }
        let current = labels.first { $0.id == self.label }
        if isAllTicked {
            guard let label, label.id != self.label else { return }
            let old = (id: self.label, change: labelChange, traits: traits)
            setLabel(label, replacing: current, defaults: defaults, now: now)
            ruleLabel = RuleLabel(given: label.id, before: old.id, change: old.change, date: now, old: old.traits, new: traits)
        } else if let rule = ruleLabel, rule.given == self.label {
            takeBack(rule, now: now)
            // The label from before may have been deleted since.
            if let id = rule.before, !labels.contains(where: { $0.id == id }) { setLabel(nil, defaults: defaults, now: now) }
        }
    }

    var traits: NoteTraits {
        NoteTraits(position: chosenPosition, color: color, group: group, isPinned: isPinned, isFolded: isFolded)
    }

    private mutating func takeBack(_ rule: RuleLabel, now: Date) {
        let (old, new, current) = (rule.old, rule.new, traits)
        if old.position != new.position, current.position == new.position, let position = old.position { place(position) }
        if current.color == new.color, let color = old.color { self.color = color }
        if current.group == new.group { group = old.group }
        if current.isPinned == new.isPinned, let isPinned = old.isPinned { self.isPinned = isPinned }
        if current.isFolded == new.isFolded, let isFolded = old.isFolded { self.isFolded = isFolded }
        if let set = labelChange?.alarm, set == alarm, snoozedUntil == nil, alarmRepeat == nil { setAlarm(nil) }
        // The alarm of the label before went with it. It comes back at its own time. If that has passed, it
        // rings, but only when the box was ticked by mistake just now.
        var change = rule.change
        let isUndone = now < rule.date + 60
        if let set = change?.alarm, alarm == nil, set > now || isUndone {
            setAlarm(set)
        } else if change?.alarm != alarm {
            change?.alarm = nil
        }
        (label, labelChange, ruleLabel) = (rule.before, change, nil)
    }

    /// Gives the label for a ringing alarm. The alarm goes on, also when the label before it had set it.
    public mutating func alarmRang(labels: [NoteLabel], defaults: NoteTraits, now: Date) {
        guard let label = labels.first(where: { $0.trigger == .alarmRings }), label.id != self.label else { return }
        labelChange?.alarm = nil
        setLabel(label, replacing: labels.first { $0.id == self.label }, defaults: defaults, now: now)
    }
}
