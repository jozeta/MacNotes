import CoreGraphics
import CryptoKit
import Foundation

/// library.json: everything about the notes except their text.
struct LibraryFile: Codable {
    typealias Entry = LibraryEntry
    static let currentVersion = 1

    var version = currentVersion
    var entries: [Entry]
    /// Something in the file could not be read, and has a standard value instead.
    private(set) var isDamaged = false

    private enum CodingKeys: CodingKey { case version, entries }

    struct UnknownVersion: Error {}

    /// nil for an entry that does not say which note it is about.
    private struct ReadableEntry: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) { entry = try? Entry(from: decoder) }
    }

    init(entries: [Entry]) { self.entries = entries }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        guard version == Self.currentVersion else { throw UnknownVersion() }
        let all = try values.decode([ReadableEntry].self, forKey: .entries).map(\.entry)
        entries = all.compactMap(\.self)
        isDamaged = all.contains { $0?.isDamaged ?? true }
    }

    init(data: Data) throws {
        self = try JSONDecoder().decode(LibraryFile.self, from: data)
    }

    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// Everything about one note except its text.
struct LibraryEntry: Codable {
    let id: String
    /// nil if they could not be read.
    let created, modified: Date?
    let state: NoteState
    let frame: CGRect?
    let displays: [CGRect]?
    let position: PositionMode
    let color: RGB
    let alarm: Date?
    // Since 0.3, so missing in older files. Words are kept as text: an unknown one must not make the file unreadable.
    let snoozedUntil: Date?
    let alarmRepeat: String?
    let alarmMinutes: Int?
    let isFolded, isPinned, isOnTopForApp: Bool?
    let app: FollowedApp?
    let group: String?
    let label: String?
    let labelChange: LabelChange?
    // Since 0.5.
    let ruleLabel: RuleLabel?
    let isLocked, isTransparent: Bool?
    // Since 0.6.
    let desktop: String?
    let isFromElsewhere: Bool?
    /// Of the text as it was last saved, to notice changes made while the app was not running.
    let textHash: String?
    /// When its file was first not there at a start. nil in older files.
    var missingSince: Date?
    fileprivate var isDamaged = false

    private enum CodingKeys: CodingKey {
        case id, created, modified, state, frame, displays, position, color, alarm, snoozedUntil, alarmRepeat, alarmMinutes
        case isFolded, isPinned, isOnTopForApp, app, group, label, labelChange, textHash
        case ruleLabel, isLocked, isTransparent, desktop, isFromElsewhere, missingSince
    }

    /// Only the id is needed. One damaged value must not cost a note its others, or other notes theirs.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        var isDamaged = false
        func read<Value: Decodable>(_ key: CodingKeys) -> Value? {
            do {
                return try values.decodeIfPresent(Value.self, forKey: key)
            } catch {
                isDamaged = true
                return nil
            }
        }
        func read<Value: Decodable>(_ key: CodingKeys, or standard: Value) -> Value {
            if let value: Value = read(key) { return value }
            isDamaged = true
            return standard
        }
        id = try values.decode(String.self, forKey: .id)
        created = read(.created)
        modified = read(.modified)
        // It may have been in the trash, but nothing may be deleted because of a guess.
        state = read(.state, or: .hidden)
        frame = read(.frame)
        displays = read(.displays)
        position = read(.position, or: .desktop)
        color = read(.color, or: .yellow)
        alarm = read(.alarm)
        snoozedUntil = read(.snoozedUntil)
        alarmRepeat = read(.alarmRepeat)
        alarmMinutes = read(.alarmMinutes)
        isFolded = read(.isFolded)
        isPinned = read(.isPinned)
        isOnTopForApp = read(.isOnTopForApp)
        app = read(.app)
        group = read(.group)
        label = read(.label)
        labelChange = read(.labelChange)
        ruleLabel = read(.ruleLabel)
        isLocked = read(.isLocked)
        isTransparent = read(.isTransparent)
        desktop = read(.desktop)
        isFromElsewhere = read(.isFromElsewhere)
        textHash = read(.textHash)
        missingSince = read(.missingSince)
        self.isDamaged = isDamaged
    }

    init(_ note: Note, textHash: String?) {
        id = note.id
        created = note.created
        modified = note.modified
        state = note.state
        frame = note.frame
        displays = note.displays
        position = note.position
        color = note.color
        alarm = note.alarm
        snoozedUntil = note.snoozedUntil
        alarmRepeat = note.alarmRepeat?.rawValue
        alarmMinutes = note.alarmMinutes
        isFolded = note.isFolded ? true : nil
        isPinned = note.isPinned ? true : nil
        isOnTopForApp = note.isOnTopForApp ? true : nil
        app = note.app
        group = note.group
        label = note.label
        labelChange = note.labelChange
        ruleLabel = note.ruleLabel
        isLocked = note.isLocked ? true : nil
        isTransparent = note.isTransparent ? true : nil
        desktop = note.desktop
        isFromElsewhere = note.isFromElsewhere ? true : nil
        self.textHash = textHash
    }

    /// `fileDate` is when the file was changed; it counts if the text is not the one we saved.
    func note(text: String, hash: String, fileDate: Date?) -> Note {
        let changedOutside = textHash.map { $0 != hash } ?? false
        let saved = modified ?? fileDate ?? created ?? .now
        let modified = changedOutside ? fileDate ?? saved : saved
        var note = Note(
            id: id, text: text, created: created ?? modified, modified: modified, state: state, frame: frame, position: position,
            color: color, alarm: alarm)
        note.displays = displays
        note.snoozedUntil = snoozedUntil
        note.alarmRepeat = alarmRepeat.flatMap(AlarmRepeat.init)
        note.alarmMinutes = alarmMinutes.flatMap { (0..<7 * 1440).contains($0) ? $0 : nil }
        note.isFolded = isFolded ?? false
        note.isPinned = isPinned ?? false
        note.app = app
        note.isOnTopForApp = isOnTopForApp ?? false
        note.group = group
        note.label = label
        note.labelChange = labelChange
        note.ruleLabel = ruleLabel
        note.isLocked = isLocked ?? false
        note.isTransparent = isTransparent ?? false
        note.desktop = desktop
        note.isFromElsewhere = isFromElsewhere ?? false
        // One of them may have been damaged. A reminder still rings if its time is known from the others.
        if alarm == nil {
            note.alarm = snoozedUntil ?? note.alarmMinutes.flatMap { note.alarmRepeat?.next(after: .now, from: .now, minutes: $0) }
        }
        if note.alarm == nil { (note.snoozedUntil, note.alarmRepeat, note.alarmMinutes) = (nil, nil, nil) }
        if app == nil, note.isOnTopForApp { (note.position, note.isOnTopForApp) = (.desktop, false) }
        return note
    }
}
