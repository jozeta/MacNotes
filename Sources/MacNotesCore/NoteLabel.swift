import Foundation

/// A ribbon across the corner of a note. The user can change them all; notes only know their ids.
public struct NoteLabel: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var color: RGB
    /// Set on a note when it gets this label.
    public var traits = NoteTraits()
    /// For a note without an alarm.
    public var alarm: AlarmPreset?
    /// When a note gets this label by itself.
    public var trigger: LabelTrigger?

    public init(id: String = UUID().uuidString, name: String, color: RGB) {
        self.id = id
        self.name = name
        self.color = color
    }

    /// The last ones are missing in older versions.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        color = try values.decode(RGB.self, forKey: .color)
        traits = (try? values.decode(NoteTraits.self, forKey: .traits)) ?? NoteTraits()
        alarm = try? values.decode(AlarmPreset.self, forKey: .alarm)
        trigger = try? values.decode(LabelTrigger.self, forKey: .trigger)
    }

    /// More than this does not fit in the settings, and makes no sense on a ribbon.
    public static let maximumCount = 12

    public static let standard = [
        NoteLabel(id: "urgent", name: "Urgent", color: RGB(hex: 0xC4161C)),
        NoteLabel(id: "important", name: "Important", color: RGB(hex: 0xF08A1D)),
        NoteLabel(id: "progress", name: "In Progress", color: RGB(hex: 0x1C63C9)),
        NoteLabel(id: "waiting", name: "Waiting", color: RGB(hex: 0x7443B5)),
        NoteLabel(id: "done", name: "Done", color: RGB(hex: 0x23803A)),
    ]

    /// Of a ribbon that shows only an alarm.
    public static let alarmColor = RGB(hex: 0x0B6E7A)
    public static let ringingColor = RGB(hex: 0xC4161C)

    public var title: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Label" : String(name.prefix(40))
    }

    /// Each id once, and not too many.
    public static func valid(_ labels: [NoteLabel]) -> [NoteLabel] {
        var seen: Set<String> = []
        return Array(labels.filter { seen.insert($0.id).inserted }.prefix(maximumCount))
    }
}
