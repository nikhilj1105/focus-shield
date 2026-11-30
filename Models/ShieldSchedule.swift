import Foundation

/// A wall-clock time without a date.
struct TimeOfDay: Codable, Hashable, Comparable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    var minutesSinceMidnight: Int { hour * 60 + minute }

    var dateComponents: DateComponents { DateComponents(hour: hour, minute: minute) }

    /// This time on the calendar day that contains `day`.
    func date(on day: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: day))
    }

    var formatted: String {
        guard let today = date(on: Date()) else { return "\(hour):\(minute)" }
        return today.formatted(date: .omitted, time: .shortened)
    }

    static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }
}

/// Raw values match `Calendar.component(.weekday, from:)` in the Gregorian calendar.
enum Weekday: Int, Codable, CaseIterable, Identifiable, Comparable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    var id: Int { rawValue }

    static let everyDay: Set<Weekday> = Set(Weekday.allCases)
    static let workWeek: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let weekend: Set<Weekday> = [.saturday, .sunday]

    var initial: String {
        switch self {
        case .sunday, .saturday: return "S"
        case .monday: return "M"
        case .tuesday, .thursday: return "T"
        case .wednesday: return "W"
        case .friday: return "F"
        }
    }

    var shortName: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }

    static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum ScheduleKind: String, Codable {
    case deepWork
    case bedtime
    case familyDinner
    case custom

    var symbolName: String {
        switch self {
        case .deepWork: return "laptopcomputer"
        case .bedtime: return "moon.stars.fill"
        case .familyDinner: return "fork.knife"
        case .custom: return "calendar.badge.clock"
        }
    }
}

struct ShieldSchedule: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var kind: ScheduleKind
    var start: TimeOfDay
    var end: TimeOfDay
    /// The days on which a window *starts*. An overnight Friday window ends on Saturday.
    var days: Set<Weekday>
    var isEnabled: Bool
    /// While a strict window is running it cannot be edited, paused or unlocked.
    var isStrict: Bool

    init(
        id: UUID = UUID(),
        name: String,
        kind: ScheduleKind = .custom,
        start: TimeOfDay,
        end: TimeOfDay,
        days: Set<Weekday> = Weekday.everyDay,
        isEnabled: Bool = false,
        isStrict: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.start = start
        self.end = end
        self.days = days
        self.isEnabled = isEnabled
        self.isStrict = isStrict
    }

    /// `DeviceActivityCenter` rejects shorter intervals.
    static let minimumDurationMinutes = 15
    /// DeviceActivity allows 20 activities in total; the rest are reserved for passes and limits.
    static let maximumCount = 12

    var crossesMidnight: Bool { end < start }

    var durationMinutes: Int {
        let difference = end.minutesSinceMidnight - start.minutesSinceMidnight
        return difference >= 0 ? difference : difference + 24 * 60
    }

    var validationError: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Give the schedule a name."
        }
        if days.isEmpty {
            return "Choose at least one day."
        }
        if durationMinutes < Self.minimumDurationMinutes {
            return "A schedule must last at least \(Self.minimumDurationMinutes) minutes."
        }
        return nil
    }

    /// The running window that contains `date`, if any. Ignores `isEnabled`.
    func activeInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
        // A window containing `date` started either today or, if overnight, yesterday.
        for offset in [0, -1] {
            guard
                let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)),
                let weekday = Weekday(rawValue: calendar.component(.weekday, from: day)),
                days.contains(weekday),
                let startDate = start.date(on: day, calendar: calendar),
                let endDay = calendar.date(byAdding: .day, value: crossesMidnight ? 1 : 0, to: day),
                let endDate = end.date(on: endDay, calendar: calendar),
                startDate < endDate,
                date >= startDate, date < endDate
            else { continue }
            return DateInterval(start: startDate, end: endDate)
        }
        return nil
    }

    func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        activeInterval(containing: date, calendar: calendar) != nil
    }

    var timeRangeText: String { "\(start.formatted) – \(end.formatted)" }

    var daysText: String {
        if days == Weekday.everyDay { return "Every day" }
        if days == Weekday.workWeek { return "Mon – Fri" }
        if days == Weekday.weekend { return "Weekends" }
        return days.sorted().map(\.shortName).joined(separator: ", ")
    }
}

extension ShieldSchedule {
    static let deepWork = ShieldSchedule(
        id: UUID(uuidString: "6F1C2A10-0001-4B7E-9C3D-000000000001")!,
        name: "Deep Work Sprints",
        kind: .deepWork,
        start: TimeOfDay(hour: 9, minute: 0),
        end: TimeOfDay(hour: 12, minute: 0),
        days: Weekday.workWeek
    )

    static let bedtime = ShieldSchedule(
        id: UUID(uuidString: "6F1C2A10-0002-4B7E-9C3D-000000000002")!,
        name: "Bedtime Lockdown",
        kind: .bedtime,
        start: TimeOfDay(hour: 22, minute: 0),
        end: TimeOfDay(hour: 7, minute: 0)
    )

    static let familyDinner = ShieldSchedule(
        id: UUID(uuidString: "6F1C2A10-0003-4B7E-9C3D-000000000003")!,
        name: "Family Dinner Freeze",
        kind: .familyDinner,
        start: TimeOfDay(hour: 18, minute: 30),
        end: TimeOfDay(hour: 20, minute: 0)
    )

    static let presets: [ShieldSchedule] = [.deepWork, .bedtime, .familyDinner]
}
