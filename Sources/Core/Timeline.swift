import Foundation

/// Turns located photos into one record per day.
///
/// A class, equal only to itself, because views hold it: comparing two by content means
/// walking the whole library, and SwiftUI would do that for every view on every update.
public final class Timeline: Sendable, Equatable {
    public let records: [Day: DayRecord]
    public let firstDay: Day?
    public let lastDay: Day?
    public let today: Day
    /// Photos whose place has not been looked up yet.
    public let pending: Int
    /// Photos whose position was set aside as false, by the day they were really taken.
    public let misplaced: [Day: [Sighting]]

    public static func == (a: Timeline, b: Timeline) -> Bool { a === b }

    private struct Located {
        var sighting: Sighting
        /// When the phone was here, which can be hours before the photo was taken.
        let date: Date
        var area: Area
        let city: String?
        let day: Day
    }

    /// Territorial waters, 12 nautical miles. A photo this close to one on land the same
    /// day was taken from a beach, pier or harbour, not on the open sea.
    static let coastal = 22.0   // km

    /// Faster than any airliner, so two photos this far apart cannot both be yours.
    static let maxSpeed = 1100.0   // km/h
    static let minSuspiciousDistance = 150.0   // km
    /// Out of a ship's reach within a day.
    static let far = 1000.0   // km

    /// - Parameter maxGap: longest run of photo-less days to fill in when both sides agree.
    public init(
        sightings: [Sighting], places: [Cell: Place], corrections: [Day: Correction] = [:],
        maxGap: Int = 14, today: Day
    ) {
        self.today = today
        var records: [Day: DayRecord] = [:]
        var pending = 0

        var located: [Located] = []
        var zones: [String: TimeZone] = [:]
        let states = Self.statesByCounty(places.values)
        for s in sightings {
            guard let place = places[s.cell] else { pending += 1; continue }
            var zone = Self.solarZone(s.longitude)
            if let id = place.timeZone {
                if let known = zones[id] { zone = known }
                else if let made = TimeZone(identifier: id) { zones[id] = made; zone = made }
            }
            var s = s
            let there = s.whenThere(in: zone)
            s.staleHours = there.staleHours
            let city = place.city.map(Self.tidy)
            s.city = city
            s.secondsFromGMT = zone.secondsFromGMT(for: s.date)
            let day = Day(there.date, in: zone)
            guard day <= today + 1 else { continue }   // camera clock set in the future
            let area = place.country.map { country in
                Area(country, place.state ?? place.county.flatMap { states[[country, $0]] }, place.county)
            } ?? .sea
            located.append(Located(sighting: s, date: there.date, area: area, city: city, day: day))
        }
        located.sort { $0.date < $1.date }
        var misplaced: [Day: [Sighting]] = [:]
        let wrong = Self.shipWiFi(located)
        for (i, before) in wrong {
            var s = located[i].sighting
            (s.city, s.staleHours, s.secondsFromGMT) = (nil, nil, before.secondsFromGMT)
            let zone = TimeZone(secondsFromGMT: before.secondsFromGMT ?? 0)!
            misplaced[Day(s.date, in: zone), default: []].append(s)
        }
        self.misplaced = misplaced.mapValues { $0.sorted { $0.date < $1.date } }
        located = located.indices.filter { wrong[$0] == nil }.map { located[$0] }

        // A rough position is better than none, but never argues with a good one.
        let wellPlaced = Set(located.lazy.filter { !$0.sighting.isRough }.map(\.day))
        located.removeAll { $0.sighting.isRough && wellPlaced.contains($0.day) }
        Self.bringAshore(&located)
        for i in located.indices { located[i].sighting.area = located[i].area }

        var jumps: [Day: [Jump]] = [:]
        let precise = located.filter { !$0.sighting.isRough }
        for (a, b) in zip(precise, precise.dropFirst()) where a.area.country != b.area.country {
            if !Self.feasible(a, b) {
                let km = a.sighting.kilometres(to: b.sighting)
                // Phones are often a long way out at sea, so there only a huge gap means much.
                if a.area == .sea || b.area == .sea, km < Self.far { continue }
                let hours = b.date.timeIntervalSince(a.date) / 3600
                let jump = Jump(from: a.area.country, to: b.area.country, kilometres: km, hours: hours,
                                photos: [a.sighting.id, b.sighting.id])
                for day in Set([a.day, b.day]) { jumps[day, default: []].append(jump) }
            }
        }

        let byDay = Dictionary(grouping: located, by: \.day)

        // Every day we know something about, with where it started and ended.
        struct Anchor { let day: Day; let opening: Area?; let closing: Area? }
        let anchors: [Anchor] = Set(byDay.keys).union(corrections.keys).sorted().map { day in
            if let c = corrections[day] {
                let end = c.midnight ?? (c.countries.count == 1 ? c.countries[0] : nil)
                return Anchor(day: day, opening: (c.countries.first ?? c.midnight).map { Area($0) },
                              closing: end.map { Area($0) })
            }
            let list = byDay[day]!
            return Anchor(day: day, opening: list.first!.area, closing: list.last!.area)
        }
        firstDay = anchors.first?.day
        lastDay = anchors.last?.day

        for (i, a) in anchors.enumerated() {
            let next = i + 1 < anchors.count ? anchors[i + 1] : nil
            let gap = next.map { $0.day.number - a.day.number - 1 } ?? 0
            // What both sides of the gap agree on, if it is short enough to trust.
            let bridge: Area? = {
                guard let opening = next?.opening, gap <= maxGap else { return nil }
                return a.closing?.common(with: opening)
            }()
            let list = byDay[a.day] ?? []

            if let c = corrections[a.day] {
                // Photos may still say which state, as long as the country was not overruled.
                let seen = list.map(\.area).filter { c.countries.contains($0.country) }
                let bare = c.countries.filter { code in !seen.contains { $0.country == code } }
                records[a.day] = DayRecord(
                    day: a.day, basis: .corrected,
                    visits: c.countries.map { Visit(country: $0, cities: [], photos: 0) },
                    areas: Set(seen).union(bare.map { Area($0) }),
                    midnightArea: c.midnight.map { Area($0) } ?? bridge, jumps: [],
                    sightings: list.map(\.sighting))
            } else {
                records[a.day] = DayRecord(
                    day: a.day, basis: .photos, visits: Self.visits(list), areas: Set(list.map(\.area)),
                    midnightArea: bridge, jumps: jumps[a.day] ?? [],
                    sightings: list.map(\.sighting))
            }

            if let bridge, gap > 0 {
                for n in 1...gap {
                    let day = a.day + n
                    records[day] = DayRecord(
                        day: day, basis: .likely,
                        visits: [Visit(country: bridge.country, cities: [], photos: 0)], areas: [bridge],
                        midnightArea: bridge, jumps: [], sightings: [])
                }
            }
        }
        self.records = records
        self.pending = pending
    }

    private static func feasible(_ a: Located, _ b: Located) -> Bool {
        let km = a.sighting.kilometres(to: b.sighting)
        return km <= minSuspiciousDistance || km <= abs(b.date.timeIntervalSince(a.date)) / 3600 * maxSpeed
    }

    /// Finds positions that came from a ship's Wi-Fi rather than from where the ship was.
    ///
    /// Phones look up the Wi-Fi routers around them, and a ship's may be on record at its home
    /// port. Such photos are a sudden visit to somewhere far off, between two positions a ship
    /// could easily have sailed between, at least one of them on the water. Someone else's
    /// photos can look similar, so the photos either side have to make sense with their own
    /// neighbours too. Once a position is known to be false, it need not be beside the water
    /// again: ships go from port to port.
    ///
    /// - Returns: indices of the false positions, each with the last photo before it.
    private static func shipWiFi(_ list: [Located]) -> [Int: Sighting] {
        let first = shipWiFi(list, known: [])
        return first.isEmpty ? first : shipWiFi(list, known: first.keys.map { list[$0].sighting })
    }

    private static func shipWiFi(_ list: [Located], known: [Sighting]) -> [Int: Sighting] {
        let shipSpeed = 60.0, flyingNonStop = 400.0   // km/h
        let precise = list.indices.filter { !list[$0].sighting.isRough }
        func hours(_ a: Located, _ b: Located) -> Double { b.date.timeIntervalSince(a.date) / 3600 }
        func km(_ a: Located, _ b: Located) -> Double { a.sighting.kilometres(to: b.sighting) }

        var found: [Int: Sighting] = [:]
        var previous: Located?
        var k = 0
        while k + 2 < precise.count {
            let a = list[precise[k]], odd = list[precise[k + 1]]
            var next = k + 1
            if km(a, odd) > far {
                var m = k + 2
                while m < precise.count, hours(a, list[precise[m]]) <= 72 {
                    let b = list[precise[m]]
                    if km(a, b) <= 50 + shipSpeed * hours(a, b) {
                        let between = precise[(k + 1)..<m]
                        let after = precise[(m + 1)...].lazy.map { list[$0] }.first { km($0, odd) > 100 }
                        let seen = !known.isEmpty && between.allSatisfy { i in
                            known.contains { $0.kilometres(to: list[i].sighting) < 1 }
                        }
                        if a.area == .sea || b.area == .sea || seen,
                           between.allSatisfy({ i in
                               let x = list[i]
                               return km(a, x) > far && km(x, b) > far
                                   && km(a, x) + km(x, b) > flyingNonStop * hours(a, b)
                           }),
                           previous.map({ feasible($0, a) }) ?? true, after.map({ feasible(b, $0) }) ?? true {
                            for i in between { found[i] = a.sighting }
                            next = m
                        }
                        break
                    }
                    m += 1
                }
            }
            previous = a
            k = next
        }
        return found
    }

    /// Apple Maps sometimes names a county but not its state. Other places in the same county
    /// supply it, unless two states share that county name.
    private static func statesByCounty(_ places: some Sequence<Place>) -> [[String]: String] {
        var found: [[String]: Set<String>] = [:]
        for p in places {
            if let country = p.country, let county = p.county, let state = p.state {
                found[[country, county], default: []].insert(state)
            }
        }
        return found.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// Gives photos taken just offshore to the country, but not the county, they were beside.
    private static func bringAshore(_ list: inout [Located]) {
        func nearest(_ i: Int, _ step: Int, _ land: [Located]) -> (km: Double, country: String)? {
            var j = i + step
            while land.indices.contains(j) {
                let gap = abs(land[j].date.timeIntervalSince(land[i].date))
                if gap > 86400 { return nil }
                if land[j].area != .sea {
                    return (land[i].sighting.kilometres(to: land[j].sighting), land[j].area.country)
                }
                j += step
            }
            return nil
        }
        let original = list
        for i in list.indices where original[i].area == .sea {
            let sides = [nearest(i, -1, original), nearest(i, 1, original)].compactMap { $0 }
            if let best = sides.min(by: { $0.km < $1.km }), best.km <= coastal {
                list[i].area = Area(best.country)
            }
        }
    }

    public subscript(day: Day) -> DayRecord {
        records[day] ?? DayRecord(day: day, basis: .unknown, visits: [], areas: [], midnightArea: nil,
                                  jumps: [], sightings: [])
    }

    private static func visits(_ list: [Located]) -> [Visit] {
        var order: [String] = []
        for l in list where !order.contains(l.area.country) { order.append(l.area.country) }
        return order.map { country in
            let mine = list.filter { $0.area.country == country }
            var cities: [String] = []
            for c in mine.compactMap(\.city) where !cities.contains(c) { cities.append(c) }
            return Visit(country: country, cities: cities, photos: mine.count)
        }
    }

    /// Apple Maps sometimes repeats itself, as in "Chichester, Chichester".
    static func tidy(_ city: String) -> String {
        var parts: [String] = []
        for part in city.components(separatedBy: ", ") where !parts.contains(part) { parts.append(part) }
        return parts.joined(separator: ", ")
    }

    /// Good to about an hour when Apple Maps gives no time zone.
    static func solarZone(_ longitude: Double) -> TimeZone {
        TimeZone(secondsFromGMT: Int((longitude / 15).rounded()) * 3600)!
    }
}

/// The photos from one area on one day, in the order they were taken.
public struct PhotoDay: Hashable, Sendable, Identifiable {
    public let day: Day
    public let photos: [Sighting]
    public var id: Int { day.number }

    /// Countries in the order they were visited.
    public var countries: [String] {
        var out: [String] = []
        for p in photos { if let c = p.area?.country, !out.contains(c) { out.append(c) } }
        return out
    }

    /// Cities, most photographed first.
    public var cities: [String] {
        var counts: [String: Int] = [:]
        for p in photos { if let c = p.city { counts[c, default: 0] += 1 } }
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }
}

extension Timeline {
    /// Every photo in an area, newest day first. Days with none are left out.
    public func photos(in area: Area, span: DaySpan) -> [PhotoDay] {
        records.values.compactMap { r in
            guard r.day >= span.first, r.day <= span.last else { return nil }
            let mine = r.sightings.filter { $0.area.map(area.contains) ?? false }
            return mine.isEmpty ? nil : PhotoDay(day: r.day, photos: mine.sorted { $0.date < $1.date })
        }
        .sorted { $0.day > $1.day }
    }
}

/// Day counts for one area over a span.
public struct Tally: Hashable, Sendable {
    public let area: Area
    /// Days shown by photos or by the user's own corrections.
    public var confirmed = 0
    /// Photo-less days with the same area on both sides.
    public var likely = 0
    /// Days that ended (midnight) in the area.
    public var midnights = 0
    public var first: Day?
    public var last: Day?
    public var total: Int { confirmed + likely }
    public init(area: Area) { self.area = area }
}

/// Counts over a span. Equal only to itself, for the same reason as `Timeline`.
public final class Summary: Sendable, Equatable {
    public static func == (a: Summary, b: Summary) -> Bool { a === b }

    public let span: DaySpan
    public let tallies: [Area: Tally]
    /// Days in an area with nothing more precise known, such as a country but no state.
    public let vague: [Area: Int]
    /// Days with no usable evidence at all.
    public let unknown: [Day]
    public let unknownMidnights: Int
    public let suspicious: [Day]

    public init(_ timeline: Timeline, span: DaySpan) {
        self.span = span
        var tallies: [Area: Tally] = [:]
        var vague: [Area: Int] = [:]
        var unknown: [Day] = []
        var unknownMidnights = 0
        var suspicious: [Day] = []
        for number in span.first.number...span.last.number {
            let day = Day(number: number)
            guard let r = timeline.records[day] else {
                unknown.append(day)
                unknownMidnights += 1
                continue
            }
            if r.suspicious { suspicious.append(day) }
            var touched = Set(r.areas.flatMap(\.levels))
            if r.touches(.schengen) { touched.insert(.schengen) }
            for area in touched {
                var t = tallies[area] ?? Tally(area: area)
                if r.basis == .likely { t.likely += 1 } else { t.confirmed += 1 }
                if t.first == nil { t.first = day }
                t.last = day
                tallies[area] = t
                if area == .schengen ? r.areas.contains(.schengen)
                    : area.county == nil && !touched.contains(where: { $0.parent == area }) {
                    vague[area, default: 0] += 1
                }
            }
            if !touched.isEmpty {
                var t = tallies[.anywhere] ?? Tally(area: .anywhere)
                if r.basis == .likely { t.likely += 1 } else { t.confirmed += 1 }
                if t.first == nil { t.first = day }
                t.last = day
                tallies[.anywhere] = t
            }
            if let m = r.midnightArea {
                for area in Set(m.levels + [.anywhere] + (m.isInSchengen ? [.schengen] : [])) { tallies[area, default: Tally(area: area)].midnights += 1 }
            } else {
                unknownMidnights += 1
            }
        }
        (self.tallies, self.vague, self.unknown) = (tallies, vague, unknown)
        (self.unknownMidnights, self.suspicious) = (unknownMidnights, suspicious)
    }

    public func tally(_ area: Area) -> Tally { tallies[area] ?? Tally(area: area) }

    /// Countries with at least one day, most days first. The open sea is not among them.
    public var countries: [Tally] {
        Self.ranked(tallies.values.filter {
            $0.area.parent == nil && $0.total > 0
                && ![.sea, .anywhere, .schengen].contains($0.area)
        })
    }

    /// States of a country, or counties of a state, most days first.
    public func children(of area: Area) -> [Tally] {
        Self.ranked(tallies.values.filter { $0.area.parent == area && $0.total > 0 })
    }

    private static func ranked(_ list: [Tally]) -> [Tally] {
        func name(_ a: Area) -> String { a.county ?? a.state ?? a.country }
        return list.sorted { $0.total != $1.total ? $0.total > $1.total : name($0.area) < name($1.area) }
    }
}

public enum CSV {
    public static func export(_ timeline: Timeline, span: DaySpan, name: (String) -> String) -> String {
        var out = "Date,Countries,States,Counties,Cities,Midnight,Basis,Photos,Check\n"
        for day in span.days {
            let r = timeline[day]
            let basis = switch r.basis {
            case .photos: "photos"
            case .corrected: "corrected by hand"
            case .likely: "likely (no photos)"
            case .unknown: "unknown"
            }
            out += [
                day.iso,
                r.countries.map(name).joined(separator: "; "),
                Set(r.areas.compactMap(\.state)).sorted().joined(separator: "; "),
                Set(r.areas.compactMap(\.county)).sorted().joined(separator: "; "),
                r.visits.flatMap(\.cities).joined(separator: "; "),
                r.midnight.map(name) ?? "",
                basis,
                String(r.sightings.count),
                r.suspicious ? "impossible travel" : "",
            ].map(quote).joined(separator: ",") + "\n"
        }
        return out
    }

    private static func quote(_ s: String) -> String {
        s.contains(where: { ",\"\n".contains($0) })
            ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
