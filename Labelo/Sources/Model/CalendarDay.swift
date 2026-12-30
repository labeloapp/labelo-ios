import Foundation

/// A date on the calendar with no time or time zone, so a use-by date never
/// shifts when the phone travels.
struct CalendarDay: Codable, Equatable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Reads the "2027-03-04" form used in the database.
    init?(iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    var date: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    func days(from other: CalendarDay) -> Int {
        Self.calendar.dateComponents([.day], from: other.date, to: date).day ?? 0
    }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

/// How a use-by date stands today, always with words so colour is never the only sign.
struct UseByStatus: Equatable {
    enum Urgency: Equatable { case past, soon, later }

    let day: CalendarDay
    let urgency: Urgency
    private let daysLeft: Int

    init(day: CalendarDay, today: CalendarDay) {
        self.day = day
        daysLeft = day.days(from: today)
        urgency = daysLeft < 0 ? .past : daysLeft <= 7 ? .soon : .later
    }

    var headline: String {
        switch daysLeft {
        case ..<(-1): "Past its date by \(-daysLeft) days"
        case -1: "Past its date since yesterday"
        case 0: "Use today"
        case 1: "Use by tomorrow"
        case 2...7: "Use within \(daysLeft) days"
        default: "Use by \(longDate)"
        }
    }

    var longDate: String { day.date.formatted(date: .long, time: .omitted) }

    var spoken: String {
        urgency == .later ? headline : "\(headline). The date is \(longDate)"
    }

    var symbol: String {
        switch urgency {
        case .past: "exclamationmark.triangle.fill"
        case .soon: "clock.fill"
        case .later: "calendar"
        }
    }
}
