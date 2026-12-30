import Foundation

public enum AlarmPreset: Int, CaseIterable, Sendable {
    case in15Minutes, in1Hour, tomorrowMorning

    public var title: String {
        switch self {
        case .in15Minutes: "In 15 Minutes"
        case .in1Hour: "In 1 Hour"
        case .tomorrowMorning: "Tomorrow at 09:00"
        }
    }

    public func date(after now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .in15Minutes: return now + 15 * 60
        case .in1Hour: return now + 60 * 60
        case .tomorrowMorning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now + 86400
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }
}

public enum AlarmText {
    /// "18:30" today, "Thu 31 Dec 18:30" on another day.
    public static func time(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "EEE d MMM HH:mm"
        return formatter.string(from: date)
    }
}

extension NoteStore {
    public func setAlarm(_ date: Date?, for id: String) { update(id) { $0.alarm = date } }

    /// Notes whose alarm is ringing: the time has come, and nobody has dismissed it. Notes in the trash never ring.
    public var dueAlarms: [String] { alarms.filter { $0.date <= currentDate }.map(\.id) }

    /// When the next alarm rings, apart from those that already do.
    public var nextAlarm: Date? { alarms.map(\.date).filter { $0 > currentDate }.min() }

    private var alarms: [(id: String, date: Date)] {
        notes.compactMap { note in
            if case .trashed = note.state { return nil }
            return note.alarm.map { (note.id, $0) }
        }
    }
}
