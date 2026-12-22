import Foundation

/// A calendar date with no time zone attached, stored as days since 1970-01-01.
public struct Day: Hashable, Comparable, Codable, Sendable, Identifiable {
    public let number: Int
    public var id: Int { number }

    public init(number: Int) { self.number = number }

    public init(_ year: Int, _ month: Int, _ day: Int) {
        let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day))!
        number = Int((date.timeIntervalSince1970 / 86400).rounded(.down))
    }

    /// The date a clock on the wall showed at `instant` in `zone`.
    public init(_ instant: Date, in zone: TimeZone) {
        let local = instant.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: instant))
        number = Int((local / 86400).rounded(.down))
    }

    /// Midnight UTC on this date. Only for formatting with a UTC formatter.
    public var utcDate: Date { Date(timeIntervalSince1970: Double(number) * 86400) }

    public var parts: (year: Int, month: Int, day: Int) {
        let c = Self.utc.dateComponents([.year, .month, .day], from: utcDate)
        return (c.year!, c.month!, c.day!)
    }

    public var iso: String {
        let p = parts
        return String(format: "%04d-%02d-%02d", p.year, p.month, p.day)
    }

    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    public static func + (a: Day, n: Int) -> Day { Day(number: a.number + n) }
    public static func - (a: Day, n: Int) -> Day { Day(number: a.number - n) }

    public static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()
}

/// An inclusive span of days.
public struct DaySpan: Hashable, Sendable {
    public let first: Day
    public let last: Day
    public init(_ first: Day, _ last: Day) {
        self.first = min(first, last)
        self.last = max(first, last)
    }
    public var count: Int { last.number - first.number + 1 }
    public var days: [Day] { (first.number...last.number).map(Day.init(number:)) }

    /// The 180 days ending on, and including, `today`.
    public static func past180(endingOn today: Day) -> DaySpan { DaySpan(today - 179, today) }

    /// The 365 days ending on, and including, `today`.
    public static func past365(endingOn today: Day) -> DaySpan { DaySpan(today - 364, today) }
}
