import Foundation

/// What can give a note a label without the user choosing it. Never another label, so rules cannot start each other.
public enum LabelTrigger: String, Codable, CaseIterable, Sendable {
    case allTicked, alarmRings
}

/// A label that a note got for its ticked boxes, and the one it had before.
struct RuleLabel: Codable, Hashable, Sendable {
    let given: String
    let before: String?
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
            let rule = RuleLabel(given: label.id, before: self.label)
            setLabel(label, replacing: current, defaults: defaults, now: now)
            ruleLabel = rule
        } else if let rule = ruleLabel, rule.given == self.label {
            setLabel(labels.first { $0.id == rule.before }, replacing: current, defaults: defaults, now: now)
        }
    }

    /// Gives the label for a ringing alarm. The alarm goes on, also when the label before it had set it.
    public mutating func alarmRang(labels: [NoteLabel], defaults: NoteTraits, now: Date) {
        guard let label = labels.first(where: { $0.trigger == .alarmRings }), label.id != self.label else { return }
        labelChange?.alarm = nil
        setLabel(label, replacing: labels.first { $0.id == self.label }, defaults: defaults, now: now)
    }
}
