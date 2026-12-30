import CoreGraphics
import CryptoKit
import Foundation

/// library.json: everything about the notes except their text.
struct LibraryFile: Codable {
    static let currentVersion = 1

    var version = currentVersion
    var entries: [Entry]

    struct Entry: Codable {
        let id: String
        let created, modified: Date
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
        /// Of the text as it was last saved, to notice changes made while the app was not running.
        let textHash: String?

        init(_ note: Note, savedText: Data?) {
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
            group = note.group?.rawValue
            label = note.label
            labelChange = note.labelChange
            textHash = savedText.map(Self.hash)
        }

        /// `fileDate` is when the file was changed; it counts if the text is not the one we saved.
        func note(text: String, data: Data, fileDate: Date?) -> Note {
            let changedOutside = textHash.map { $0 != Self.hash(data) } ?? false
            let modified = changedOutside ? fileDate ?? modified : modified
            var note = Note(
                id: id, text: text, created: created, modified: modified, state: state, frame: frame, position: position,
                color: color, alarm: alarm)
            note.displays = displays
            note.snoozedUntil = snoozedUntil
            note.alarmRepeat = alarmRepeat.flatMap(AlarmRepeat.init)
            note.alarmMinutes = alarmMinutes.flatMap { (0..<7 * 1440).contains($0) ? $0 : nil }
            note.isFolded = isFolded ?? false
            note.isPinned = isPinned ?? false
            note.app = app
            note.isOnTopForApp = isOnTopForApp ?? false
            note.group = group.flatMap(NoteGroup.init)
            note.label = label
            note.labelChange = labelChange
            return note
        }

        private static func hash(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    struct UnknownVersion: Error {}

    init(entries: [Entry]) { self.entries = entries }

    init(data: Data) throws {
        self = try JSONDecoder().decode(LibraryFile.self, from: data)
        guard version == Self.currentVersion else { throw UnknownVersion() }
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
