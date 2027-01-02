import Foundation
import MacNotesCore
import Observation

enum NoteTransparency: String, Codable, CaseIterable {
    case light, medium, strong, extraStrong

    /// A note is solid again under the pointer, so it can be faint until then.
    var opacity: CGFloat {
        switch self {
        case .light: 0.85
        case .medium: 0.7
        case .strong: 0.5
        case .extraStrong: 0.35
        }
    }
}

/// The app's settings. Values that make no sense are replaced by the defaults.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    var showDockIcon: Bool { didSet { save(showDockIcon, "showDockIcon") } }
    /// nil keeps notes in the trash until they are deleted by hand.
    var trashDays: Int? { didSet { save(trashDays ?? 0, "trashDays") } }
    /// Looks for a new version when the app starts.
    var checksForUpdates: Bool { didSet { save(checksForUpdates, "checksForUpdates") } }
    /// A version the user does not want to be asked about again.
    var skippedVersion: String? { didSet { save(skippedVersion, "skippedVersion") } }
    var noteStyle: NoteStyle { didSet { save(noteStyle, "noteStyle") } }
    var newNoteColor: RGB { didSet { save(newNoteColor, "newNoteColor") } }
    var labels: [NoteLabel] {
        didSet {
            let deleted = Self.without(labels, in: deletedLabels + oldValue)
            if deleted != deletedLabels { deletedLabels = deleted }
            save(labels, "labels")
        }
    }
    /// As they were. A label can also be missing because the settings could not be read, or are those of another Mac.
    private(set) var deletedLabels: [NoteLabel] { didSet { write(deletedLabels, "deletedLabels") } }
    /// Only this group and the notes without one are shown; nil shows all.
    var shownGroup: String? { didSet { save(shownGroup, "shownGroup") } }
    var groups: [NoteGroup] {
        didSet {
            save(groups, "groups")
            if let shownGroup, !groups.contains(where: { $0.id == shownGroup }) { self.shownGroup = nil }
        }
    }
    /// How much transparent notes let through.
    var transparency: NoteTransparency { didSet { save(transparency, "transparency") } }
    var allNotesAreTransparent: Bool { didSet { save(allNotesAreTransparent, "allNotesAreTransparent") } }
    /// Shows a button for a date in the line that is being written.
    var offersAlarms: Bool { didSet { save(offersAlarms, "offersAlarms") } }
    var newNotePosition: PositionMode { didSet { save(newNotePosition, "newNotePosition") } }
    /// New notes are only on the desktop they are made on, and not on all.
    var newNotesStayOnDesktop: Bool { didSet { save(newNotesStayOnDesktop, "newNotesStayOnDesktop") } }
    /// Global shortcuts. One that is missing is turned off.
    var shortcuts: [ShortcutAction: Shortcut] {
        didSet { save(Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) }), "shortcuts") }
    }

    init(defaults: UserDefaults) {
        func load<Value: Decodable>(_ key: String) -> Value? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        self.defaults = defaults
        showDockIcon = load("showDockIcon") ?? false
        let days: Int = load("trashDays") ?? 30
        trashDays = days == 0 ? nil : days > 0 ? days : 30
        checksForUpdates = load("checksForUpdates") ?? true
        skippedVersion = load("skippedVersion")
        noteStyle = load("noteStyle") ?? .standard
        newNoteColor = load("newNoteColor") ?? .yellow
        let known = NoteLabel.valid(load("labels") ?? NoteLabel.standard)
        labels = known
        let deleted: [NoteLabel] = load("deletedLabels") ?? []
        // An earlier version may have restored some of them.
        deletedLabels = Self.without(known, in: deleted)
        let group: String? = load("shownGroup")
        let existing = NoteGroup.valid(load("groups") ?? NoteGroup.standard)
        groups = existing
        shownGroup = existing.contains { $0.id == group } ? group : nil
        transparency = load("transparency") ?? .medium
        allNotesAreTransparent = load("allNotesAreTransparent") ?? false
        offersAlarms = load("offersAlarms") ?? true
        newNotePosition = load("newNotePosition") ?? .desktop
        newNotesStayOnDesktop = load("newNotesStayOnDesktop") ?? false
        let stored: [String: Shortcut]? = load("shortcuts")
        shortcuts = stored.flatMap(Self.valid) ?? ShortcutAction.defaults
    }

    private static func without(_ labels: [NoteLabel], in all: [NoteLabel]) -> [NoteLabel] {
        all.filter { label in !labels.contains { $0.id == label.id } }
    }

    private static func valid(_ stored: [String: Shortcut]) -> [ShortcutAction: Shortcut]? {
        guard stored.values.allSatisfy(\.hasModifier) else { return nil }
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in ShortcutAction(rawValue: key).map { ($0, value) } })
    }

    private func save(_ value: some Encodable, _ key: String) {
        write(value, key)
        onChange?()
    }

    private func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
