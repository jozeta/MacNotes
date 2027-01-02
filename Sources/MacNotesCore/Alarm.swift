import Foundation

public enum AlarmPreset: Int, Codable, CaseIterable, Sendable {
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

public enum AlarmRepeat: String, CaseIterable, Sendable {
    case daily, weekdays, weekly

    public var title: String {
        switch self {
        case .daily: "Every Day"
        case .weekdays: "Monday to Friday"
        case .weekly: "Every Week"
        }
    }

    /// The first time after `now`, at the same time of day as `alarm`, or at `minutes` in the week. Missed ones in
    /// between are skipped.
    public func next(after now: Date, from alarm: Date, minutes: Int? = nil, calendar: Calendar = .current) -> Date? {
        var parts = calendar.dateComponents([.hour, .minute], from: alarm)
        if let minutes { (parts.hour, parts.minute) = (minutes / 60 % 24, minutes % 60) }
        if self == .weekly { parts.weekday = minutes.map { $0 / 1440 + 1 } ?? calendar.component(.weekday, from: alarm) }
        var date = max(now, alarm)
        // Two days of the weekend at most, and one time that comes twice, so this always ends.
        for _ in 0..<4 {
            guard let next = calendar.nextDate(after: date, matching: parts, matchingPolicy: .nextTime) else { return nil }
            // In the night when the clocks are set back, an hour comes twice. The alarm has had its time then.
            let isSecond = calendar.nextDate(after: calendar.startOfDay(for: next) - 1, matching: parts, matchingPolicy: .nextTime)
                .map { $0 < next } ?? false
            // Not isDateInWeekend, which differs between regions.
            if !isSecond, self != .weekdays || ![1, 7].contains(calendar.component(.weekday, from: next)) { return next }
            date = next
        }
        return nil
    }
}

public enum AlarmText {
    /// "18:30" today, "Thu 31 Dec 18:30" on another day.
    public static func time(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        text(date, calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "EEE d MMM HH:mm", calendar)
    }

    /// "31 December 2026, 18:30"
    public static func full(_ date: Date, calendar: Calendar = .current) -> String { text(date, "d MMMM yyyy, HH:mm", calendar) }

    private static func text(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

extension Note {
    /// When it rings, or has rung since.
    public var ringsAt: Date? { snoozedUntil ?? alarm }

    /// A new time ends a snooze. Without an alarm nothing repeats.
    public mutating func setAlarm(_ date: Date?, calendar: Calendar = .current) {
        alarm = date
        let parts = date.map { calendar.dateComponents([.weekday, .hour, .minute], from: $0) }
        alarmMinutes = parts.map { (($0.weekday ?? 1) - 1) * 1440 + ($0.hour ?? 0) * 60 + ($0.minute ?? 0) }
        snoozedUntil = nil
        // It is no longer the one of the label.
        labelChange?.alarm = nil
        if date == nil { alarmRepeat = nil }
    }

    /// "Monday to Friday" does not start in the weekend. An alarm that rings goes on until it is dismissed.
    public mutating func setRepeat(_ kind: AlarmRepeat?, now: Date, calendar: Calendar = .current) {
        alarmRepeat = kind
        guard kind == .weekdays, let alarm, alarm > now, [1, 7].contains(calendar.component(.weekday, from: alarm)) else { return }
        setNextRepeat(after: alarm, calendar: calendar)
    }

    /// In another time zone, a repeat rings at the same time of day there. An alarm that rings once stays at its moment.
    mutating func keepAlarmAtItsTime(now: Date, calendar: Calendar) {
        guard alarmRepeat != nil, snoozedUntil == nil, let alarm, alarm > now, let minutes = alarmMinutes else { return }
        let time = DateComponents(hour: minutes / 60 % 24, minute: minutes % 60, weekday: minutes / 1440 + 1)
        // The same day of the week is at most a day away, so the one in the week around the alarm is meant.
        guard calendar.dateComponents([.weekday, .hour, .minute], from: alarm) != time,
              let moved = calendar.nextDate(after: alarm - 3.5 * 86400, matching: time, matchingPolicy: .nextTime) else { return }
        self.alarm = moved
        // That time may be over there.
        if moved <= now { setNextRepeat(after: now, calendar: calendar) }
    }

    /// Ends the alarm if it does not repeat.
    mutating func setNextRepeat(after now: Date, calendar: Calendar = .current) {
        let minutes = alarmMinutes
        setAlarm(
            alarm.flatMap { alarmRepeat?.next(after: now, from: $0, minutes: minutes, calendar: calendar) }, calendar: calendar)
        // In the night when the clocks change, the time can be another one. The next repeat is at the usual time again.
        guard let next = alarmMinutes, let minutes else { return }
        alarmMinutes = alarmRepeat == .weekly ? minutes : next / 1440 * 1440 + minutes % 1440
    }
}

extension NoteStore {
    public static let snoozeMinutes = 10

    public func setAlarm(_ date: Date?, for id: String) { update(id) { $0.setAlarm(date) } }

    public func snoozeAlarm(_ id: String) {
        let time = currentDate + Double(Self.snoozeMinutes) * 60
        update(id) { if $0.alarm != nil { $0.snoozedUntil = time } }
    }

    /// Ends the ringing. An alarm that repeats is set for its next time.
    public func dismissAlarm(_ id: String) {
        let now = currentDate
        update(id) { $0.setNextRepeat(after: now) }
    }

    /// When the alarm rings again after the one that rings now, also if nobody dismisses that.
    public func nextRepeat(of id: String, after now: Date) -> Date? {
        guard var note = notes.first(where: { $0.id == id }), note.alarmRepeat != nil else { return nil }
        note.setNextRepeat(after: now)
        return note.alarm
    }

    /// For when the Mac may be in another time zone.
    public func keepAlarmsAtTheirTime(calendar: Calendar = .current) {
        let now = currentDate
        for note in notes where note.alarmRepeat != nil {
            update(note.id, byUser: false) { $0.keepAlarmAtItsTime(now: now, calendar: calendar) }
        }
    }

    /// Notes whose alarm is ringing: the time has come, and nobody has dismissed it. Notes in the trash never ring.
    public var dueAlarms: [String] { dueAlarms(at: currentDate) }

    public func dueAlarms(at now: Date) -> [String] { alarms.filter { $0.date <= now }.map(\.id) }

    /// When the next alarm rings, apart from those that already do.
    public var nextAlarm: Date? { nextAlarm(after: currentDate) }

    public func nextAlarm(after now: Date) -> Date? { alarms.map(\.date).filter { $0 > now }.min() }

    private var alarms: [(id: String, date: Date)] {
        notes.compactMap { note in
            if case .trashed = note.state { return nil }
            return note.ringsAt.map { (note.id, $0) }
        }
    }
}
