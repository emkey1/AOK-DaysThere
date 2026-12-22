import Testing
@testable import Core

/// Marks days by hand, so that each test says exactly which days were in the zone.
private func stay(_ days: [ClosedRange<Int>], country: String = "FR") -> StayLimit {
    var c: [Day: Correction] = [:]
    for n in days.joined() { c[today - n] = Correction(countries: [country], midnight: country) }
    return StayLimit(timeline([], c, maxGap: 0), asOf: today)
}

@Suite struct Schengen {
    @Test func past180IncludesToday() {
        let span = DaySpan.past180(endingOn: today)
        #expect(span.count == 180)
        #expect(span.last == today)
    }

    @Test func membersCountAndNeighboursDoNot() {
        for code in ["FR", "CH", "NO", "HR", "BG", "RO", "MC"] { #expect(Area.schengen.contains(Area(code, "X"))) }
        for code in ["GB", "IE", "CY", "TR", "GI", "GP", Area.seaCode] { #expect(!Area.schengen.contains(Area(code))) }
    }

    @Test func neverThereLeavesAll90() {
        let s = stay([10...20], country: "GB")
        #expect(s.used == 0 && s.left == 90 && s.level == .fine)
        #expect(s.lastDay == today + 89)
    }

    @Test func onlyTheLast180DaysCount() {
        #expect(stay([179...179]).used == 1)
        #expect(stay([180...200]).used == 0)
    }

    @Test func warnsAsTheLimitNears() {
        #expect(stay([1...74]).level == .fine)
        #expect(stay([1...75]).level == .close)
        #expect(stay([1...90]).level == .close)
        #expect(stay([1...91]).level == .over)
    }

    @Test func lastDayAllowsForOldDaysDroppingOut() {
        // 30 used 150 to 179 days ago. They drop out as fast as new ones are added.
        let s = stay([150...179])
        #expect(s.used == 30)
        #expect(s.lastDay == today + 89)
        // 80 recent ones stay in the window throughout, leaving 10.
        #expect(stay([1...80]).lastDay == today + 9)
    }

    @Test func atTheLimitSaysWhenYouCouldGoBack() {
        let s = stay([1...90])
        #expect(s.left == 0 && s.lastDay == nil)
        #expect(s.nextEntry == today + 90)   // the day 90 days ago is then 180 days back
        let there = stay([0...89])
        #expect(there.lastDay == today)
    }

    @Test func gapBetweenTwoMembersIsInTheZone() {
        let t = timeline([shot("2026-12-01T12:00", paris)], [Day(2026, 12, 5): Correction(countries: ["DE"], midnight: "GB")])
        #expect(t[Day(2026, 12, 3)].basis == .likely)
        #expect(t[Day(2026, 12, 3)].areas == [.schengen])
        let s = StayLimit(t, asOf: today)
        #expect(s.used == 5 && s.likely == 3)
        let sum = Summary(t, span: .past180(endingOn: today))
        #expect(sum.tally(.schengen).total == 5)
        #expect(sum.tally(.schengen).midnights == 4)
        #expect(sum.tally(Area("FR")).total == 1)
        #expect(sum.vague[.schengen] == 3)
        #expect(Set(sum.countries.map(\.area.country)) == ["FR", "DE"])
    }

    @Test func dayInTwoMembersCountsOnce() {
        let t = timeline([], [today: Correction(countries: ["FR", "DE", "GB"], midnight: "GB")])
        #expect(StayLimit(t, asOf: today).used == 1)
        #expect(Summary(t, span: .past180(endingOn: today)).tally(.schengen).total == 1)
    }
}
