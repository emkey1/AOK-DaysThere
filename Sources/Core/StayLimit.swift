/// Where someone stands against the Schengen limit: 90 days in any 180, counted backwards
/// from each day. Days of arrival and departure both count.
public struct StayLimit: Hashable, Sendable {
    public static let allowed = 90
    public static let window = 180
    /// With this many days left or fewer, it is time to pay attention.
    public static let closeToLimit = 15

    public enum Level: Hashable, Sendable { case fine, close, over }

    public let today: Day
    /// Days in the zone in the 180 ending today, likely ones included.
    public let used: Int
    public let likely: Int
    /// Days in those 180 with no usable evidence, which may or may not have been in the zone.
    public let unknown: Int
    /// The last day allowed for someone in the zone every day from today, or nil if today
    /// would already be too many.
    public let lastDay: Day?
    /// The first day after today that someone who stays away could go back.
    public let nextEntry: Day

    public var left: Int { max(0, Self.allowed - used) }
    public var level: Level {
        used > Self.allowed ? .over : left <= Self.closeToLimit ? .close : .fine
    }

    public init(_ timeline: Timeline, asOf today: Day) {
        self.today = today
        var inZone: Set<Int> = []
        var (likely, unknown) = (0, 0)
        for day in DaySpan.past180(endingOn: today).days {
            let r = timeline[day]
            if r.touches(.schengen) {
                inZone.insert(day.number)
                if r.basis == .likely { likely += 1 }
            } else if r.areas.isEmpty {
                unknown += 1
            }
        }
        (self.used, self.likely, self.unknown) = (inZone.count, likely, unknown)

        func count(_ days: Set<Int>, endingOn end: Int) -> Int {
            days.count { $0 > end - Self.window && $0 <= end }
        }
        var staying = inZone
        var last: Day?
        for n in today.number..<(today.number + Self.window) {
            staying.insert(n)
            if count(staying, endingOn: n) > Self.allowed { break }
            last = Day(number: n)
        }
        lastDay = last
        // Every past day has dropped out of the window after 180, so one always fits.
        let next = (1...Self.window).first { count(inZone, endingOn: today.number + $0) < Self.allowed }
        nextEntry = today + (next ?? Self.window)
    }
}
