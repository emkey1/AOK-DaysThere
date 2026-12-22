import Foundation
import Testing
@testable import Core

let london = (51.5074, -0.1278)
let leeds = (53.8008, -1.5491)
let edinburgh = (55.9533, -3.1883)
let pier = (51.45, 0.05)   // pretend water about 14 km from London
let paris = (48.8566, 2.3522)
let newYork = (40.7128, -74.0060)
let auckland = (-36.8485, 174.7633)
let atSea = (45.0, -30.0)

let places: [Cell: Place] = [
    cell(london): Place(country: "GB", state: "England", county: "London", city: "London", timeZone: "Europe/London"),
    cell(leeds): Place(country: "GB", state: "England", county: "West Yorkshire", city: "Leeds", timeZone: "Europe/London"),
    cell(edinburgh): Place(country: "GB", state: "Scotland", county: "Edinburgh", city: "Edinburgh", timeZone: "Europe/London"),
    cell(pier): Place(country: nil, city: nil, timeZone: nil),
    cell(paris): Place(country: "FR", city: "Paris", timeZone: "Europe/Paris"),
    cell(newYork): Place(country: "US", city: "New York", timeZone: "America/New_York"),
    cell(auckland): Place(country: "NZ", city: "Auckland", timeZone: "Pacific/Auckland"),
    cell(atSea): Place(country: nil, city: nil, timeZone: nil),
]

func cell(_ p: (Double, Double)) -> Cell { Cell(latitude: p.0, longitude: p.1) }

/// `when` is UTC, e.g. "2026-06-01T12:00".
func shot(_ when: String, _ p: (Double, Double), fix: String? = nil, accuracy: Double? = nil) -> Sighting {
    func utc(_ s: String) -> Date { try! Date(s + ":00Z", strategy: .iso8601) }
    return Sighting(id: when + "\(p)", date: utc(when), latitude: p.0, longitude: p.1,
                    fixDate: fix.map(utc), accuracy: accuracy)
}

let today = Day(2026, 12, 21)

func timeline(_ s: [Sighting], _ c: [Day: Correction] = [:], maxGap: Int = 14) -> Timeline {
    Timeline(sightings: s, places: places, corrections: c, maxGap: maxGap, today: today)
}

@Suite struct Days {
    @Test func past365IsExactly365DaysIncludingToday() {
        let span = DaySpan.past365(endingOn: today)
        #expect(span.count == 365)
        #expect(span.days.count == 365)
        #expect(span.last == today)
        #expect(span.first.iso == "2025-12-22")
    }

    @Test func roundTripsAcrossLeapYearsAndBefore1970() {
        for (y, m, d) in [(2024, 2, 29), (2000, 12, 31), (1969, 12, 31), (1955, 3, 1), (1970, 1, 1)] {
            let p = Day(y, m, d).parts
            #expect(p == (y, m, d))
        }
        #expect(DaySpan(Day(2024, 1, 1), Day(2024, 12, 31)).count == 366)
    }

    @Test func cellCentreStaysInsideItsOwnCell() {
        for p in [london, paris, newYork, auckland] {
            let c = cell(p)
            #expect(Cell(latitude: c.latitude, longitude: c.longitude) == c)
            #expect(Cell(key: c.key) == c)
        }
    }
}

@Suite struct Placing {
    @Test func usesTheLocalDateWhereThePhotoWasTaken() {
        // 03:00 UTC is still the previous evening in New York, and already afternoon in Auckland.
        #expect(timeline([shot("2026-06-02T03:00", newYork)])[Day(2026, 6, 1)].countries == ["US"])
        #expect(timeline([shot("2026-06-01T13:00", auckland)])[Day(2026, 6, 2)].countries == ["NZ"])
    }

    @Test func respectsBritishSummerTime() {
        // 23:30 UTC is 00:30 the next day in summer, but the same day in winter.
        #expect(timeline([shot("2026-07-01T23:30", london)])[Day(2026, 7, 2)].countries == ["GB"])
        #expect(timeline([shot("2026-01-01T23:30", london)])[Day(2026, 1, 1)].countries == ["GB"])
    }

    @Test func travelDayCountsForBothCountries() {
        let t = timeline([shot("2026-06-01T08:00", london), shot("2026-06-01T18:00", paris),
                          shot("2026-06-02T10:00", paris)])
        let r = t[Day(2026, 6, 1)]
        #expect(r.countries == ["GB", "FR"])
        #expect(r.midnight == "FR")
        #expect(!r.suspicious)
    }

    @Test func countsPhotosStillWaitingForAPlace() {
        let t = timeline([shot("2026-06-01T09:00", (0, 0))])
        #expect(t.records.isEmpty)
        #expect(t.pending == 1)
    }

    @Test func ignoresPhotosDatedInTheFuture() {
        #expect(timeline([shot("2031-06-01T08:00", london)]).records.isEmpty)
    }

    @Test func orderOfInputDoesNotMatter() {
        let s = [shot("2026-06-01T08:00", london), shot("2026-06-01T18:00", paris), shot("2026-06-05T10:00", paris)]
        #expect(timeline(s).records == timeline(s.reversed()).records)
    }
}

@Suite struct Gaps {
    @Test func fillsGapWhenBothSidesAgree() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-05T12:00", london)])
        for n in 2...4 {
            #expect(t[Day(2026, 6, n)].basis == .likely)
            #expect(t[Day(2026, 6, n)].countries == ["GB"])
            #expect(t[Day(2026, 6, n)].midnight == "GB")
        }
        #expect(t[Day(2026, 6, 5)].midnight == nil)   // nothing after it yet
        #expect(t[Day(2026, 6, 6)].basis == .unknown)
    }

    @Test func leavesGapUnknownWhenSidesDisagree() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-04T12:00", paris)])
        #expect(t[Day(2026, 6, 1)].midnight == nil)
        #expect(t[Day(2026, 6, 2)].basis == .unknown)
        #expect(t[Day(2026, 6, 3)].basis == .unknown)
    }

    @Test func gapLimitIsInclusive() {
        let s = [shot("2026-06-01T12:00", london), shot("2026-06-05T12:00", london)]   // 3 empty days
        #expect(timeline(s, maxGap: 3)[Day(2026, 6, 3)].basis == .likely)
        #expect(timeline(s, maxGap: 2)[Day(2026, 6, 3)].basis == .unknown)
        #expect(timeline(s, maxGap: 2)[Day(2026, 6, 1)].midnight == nil)
    }

    @Test func consecutiveDaysAreNotAGap() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-02T12:00", london)], maxGap: 0)
        #expect(t[Day(2026, 6, 1)].midnight == "GB")
    }
}

@Suite struct Doubts {
    @Test func flagsImpossibleTravel() {
        // A friend's New York photo in the middle of a London day.
        let t = timeline([shot("2026-06-01T10:00", london), shot("2026-06-01T11:00", newYork),
                          shot("2026-06-01T12:00", london)])
        #expect(t[Day(2026, 6, 1)].suspicious)
    }

    @Test func acceptsARealFlight() {
        let t = timeline([shot("2026-06-01T08:00", london), shot("2026-06-01T17:00", newYork)])
        #expect(!t[Day(2026, 6, 1)].suspicious)
    }

    @Test func correctionBeatsPhotosAndFeedsGaps() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-05T12:00", paris)],
                         [Day(2026, 6, 3): Correction(countries: ["GB"], midnight: "FR"),
                          Day(2026, 6, 5): Correction(countries: ["FR"], midnight: "FR")])
        #expect(t[Day(2026, 6, 2)].basis == .likely)
        #expect(t[Day(2026, 6, 2)].countries == ["GB"])
        #expect(t[Day(2026, 6, 3)].midnight == "FR")
        #expect(t[Day(2026, 6, 4)].countries == ["FR"])
        #expect(t[Day(2026, 6, 5)].basis == .corrected)
    }
}

@Suite struct Counting {
    @Test func tallySeparatesConfirmedLikelyAndUnknown() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-04T12:00", london),
                          shot("2026-06-04T20:00", paris), shot("2026-06-05T12:00", paris)])
        let s = Summary(t, span: DaySpan(Day(2026, 6, 1), Day(2026, 6, 7)))
        #expect(s.tally(Area("GB")).confirmed == 2)
        #expect(s.tally(Area("GB")).likely == 2)
        #expect(s.tally(Area("GB")).total == 4)
        #expect(s.tally(Area("GB")).midnights == 3)   // the 4th ended in Paris
        #expect(s.tally(Area("FR")).total == 2)
        #expect(s.unknown == [Day(2026, 6, 6), Day(2026, 6, 7)])
        #expect(s.countries.map(\.area.country) == ["GB", "FR"])
    }

    @Test func manyPhotosInOneDayCountOnce() {
        let t = timeline((10...19).map { shot("2026-06-01T\($0):00", london) })
        #expect(Summary(t, span: .past365(endingOn: today)).tally(Area("GB")).total == 1)
    }

    @Test func daysOutsideTheSpanAreNotCounted() {
        let t = timeline([shot("2025-12-21T12:00", london), shot("2025-12-22T12:00", london)])
        #expect(Summary(t, span: .past365(endingOn: today)).tally(Area("GB")).confirmed == 1)
    }

    @Test func csvHasOneRowPerDayAndQuotesCommas() {
        let t = timeline([shot("2026-06-01T12:00", london)])
        let csv = CSV.export(t, span: DaySpan(Day(2026, 6, 1), Day(2026, 6, 3))) { _ in "Britain, Great" }
        #expect(csv.split(separator: "\n").count == 4)
        #expect(csv.contains("2026-06-01,\"Britain, Great\",England,London,London,"))
    }
}

@Suite struct Sea {
    @Test func seaDaysBetweenUKDaysAreNotUKDays() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-03T12:00", atSea),
                          shot("2026-06-05T12:00", london)])
        let s = Summary(t, span: DaySpan(Day(2026, 6, 1), Day(2026, 6, 5)))
        #expect(s.tally(Area("GB")).total == 2)
        #expect(s.tally(.sea).total == 1)
        #expect(s.unknown.count == 2)
        #expect(s.countries.map(\.area) == [Area("GB")])
    }

    @Test func photoJustOffshoreBelongsToTheCoast() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-01T15:00", pier),
                          shot("2026-06-02T12:00", london)])
        #expect(t[Day(2026, 6, 1)].countries == ["GB"])
        #expect(t[Day(2026, 6, 1)].midnight == "GB")
    }

    /// Off New York, then a UK position from the ship's Wi-Fi, then New York.
    @Test func shipWiFiPositionIsSetAside() {
        let offNewYork = (39.5, -70.0)
        var all = places
        all[cell(offNewYork)] = Place(country: nil, city: nil, timeZone: nil)
        let wifi = [shot("2026-06-02T18:00", london), shot("2026-06-03T05:00", london, fix: "2026-06-02T18:00")]
        let t = Timeline(sightings: [shot("2026-06-02T12:00", offNewYork), shot("2026-06-03T12:00", newYork)] + wifi,
                         places: all, today: today)
        #expect(t[Day(2026, 6, 2)].countries == [Area.seaCode])
        #expect(t[Day(2026, 6, 3)].countries == ["US"])
        #expect(!t.records.values.contains { $0.suspicious })
        // Filed under the ship's own dates: 05:00 UTC is midnight there, the start of the 3rd.
        #expect(t.misplaced[Day(2026, 6, 2)]?.count == 1)
        #expect(t.misplaced[Day(2026, 6, 3)]?.count == 1)
    }

    /// The same false position between two ports, with no photo at sea beside it.
    @Test func knownShipWiFiPositionIsSetAsideInPortToo() {
        let offNewYork = (39.5, -70.0)
        var all = places
        all[cell(offNewYork)] = Place(country: nil, city: nil, timeZone: nil)
        let port = [shot("2026-06-05T12:00", newYork), shot("2026-06-05T20:00", london), shot("2026-06-06T12:00", newYork)]
        let sea = [shot("2026-06-02T12:00", offNewYork), shot("2026-06-02T18:00", london), shot("2026-06-03T12:00", newYork)]
        #expect(Timeline(sightings: port, places: all, today: today).misplaced.isEmpty)
        let t = Timeline(sightings: sea + port, places: all, today: today)
        #expect(t.misplaced.count == 2)
        #expect(!t.records.values.contains { $0.countries.contains("GB") })
    }

    @Test func vaguePositionAtSeaIsNotImpossibleTravel() {
        let channel = (49.7, 0.0)   // about 190 km from Paris
        var all = places
        all[cell(channel)] = Place(country: nil, city: nil, timeZone: nil)
        let near = Timeline(sightings: [shot("2026-06-02T12:00", channel), shot("2026-06-02T12:05", paris)],
                            places: all, today: today)
        #expect(!near[Day(2026, 6, 2)].suspicious)
        #expect(timeline([shot("2026-06-02T12:00", atSea), shot("2026-06-02T12:05", paris)])[Day(2026, 6, 2)].suspicious)
    }

    /// Two photos from a friend's cruise must not remove your own from between them.
    @Test func friendsCruisePhotosDoNotRemoveYourOwn() {
        let t = timeline([shot("2026-06-02T09:00", newYork), shot("2026-06-02T10:00", atSea), shot("2026-06-02T11:00", newYork),
                          shot("2026-06-02T12:00", atSea), shot("2026-06-02T13:00", newYork)])
        #expect(t.misplaced.isEmpty)
        #expect(t[Day(2026, 6, 2)].countries.contains("US"))
        #expect(t[Day(2026, 6, 2)].suspicious)
    }

    /// Photos from the plane each way, with a night in New York between, are all real.
    @Test func realTripBetweenFlightsIsKept() {
        let t = timeline([shot("2026-06-02T12:00", atSea), shot("2026-06-02T17:00", newYork),
                          shot("2026-06-03T20:00", newYork), shot("2026-06-04T01:00", atSea)])
        #expect(t.misplaced.isEmpty)
        #expect(t[Day(2026, 6, 2)].countries.contains("US"))
    }

    @Test func anywhereCountsEveryKnownDayOnce() {
        let t = timeline([shot("2026-06-01T08:00", london), shot("2026-06-01T17:00", paris),
                          shot("2026-06-03T12:00", atSea), shot("2026-06-05T12:00", newYork)])
        let s = Summary(t, span: .past365(endingOn: today))
        #expect(s.tally(.anywhere).total == 3)
        #expect(!s.countries.contains { $0.area == .anywhere })
        #expect(t.photos(in: .anywhere, span: s.span).reduce(0) { $0 + $1.photos.count } == 4)
    }

    @Test func daysSetToSeaByHandAreNotUKDays() {
        let sea = Correction(countries: [Area.seaCode], midnight: Area.seaCode)
        let t = timeline([shot("2026-12-09T12:00", london), shot("2026-12-12T12:00", london)],
                         [Day(2026, 12, 10): sea, Day(2026, 12, 11): sea])
        let s = Summary(t, span: .past365(endingOn: today))
        #expect(t[Day(2026, 12, 10)].basis == .corrected)
        #expect(s.tally(.sea).total == 2)
        #expect(s.tally(.sea).midnights == 2)
        #expect(s.tally(Area("GB")).total == 2)
        #expect(s.countries.map(\.area.country) == ["GB"])
        // It sailed some time after the last UK photo, so that midnight could be either.
        #expect(t[Day(2026, 12, 9)].midnight == nil)
    }

    @Test func offshorePhotoDaysAwayFromLandStaysAtSea() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-04T15:00", pier)])
        #expect(t[Day(2026, 6, 4)].countries == [Area.seaCode])
    }
}

@Suite struct Regions {
    let june = DaySpan(Day(2026, 6, 1), Day(2026, 6, 30))

    @Test func countsStatesAndCountiesSeparately() {
        let t = timeline([shot("2026-06-01T09:00", london), shot("2026-06-01T18:00", leeds),
                          shot("2026-06-02T09:00", edinburgh)])
        let s = Summary(t, span: june)
        #expect(s.tally(Area("GB")).total == 2)
        #expect(s.tally(Area("GB", "England")).total == 1)   // two counties, still one day
        #expect(s.tally(Area("GB", "England", "London")).total == 1)
        #expect(s.tally(Area("GB", "England", "West Yorkshire")).total == 1)
        #expect(s.children(of: Area("GB")).map(\.area.state) == ["England", "Scotland"])
        #expect(s.children(of: Area("GB", "England")).count == 2)
        #expect(s.vague[Area("GB")] == nil)
    }

    @Test func gapIsFilledOnlyAsPreciselyAsBothSidesAgree() {
        let counties = timeline([shot("2026-06-01T12:00", london), shot("2026-06-03T12:00", leeds)])
        #expect(counties[Day(2026, 6, 2)].areas == [Area("GB", "England")])
        let states = timeline([shot("2026-06-01T12:00", london), shot("2026-06-03T12:00", edinburgh)])
        #expect(states[Day(2026, 6, 2)].areas == [Area("GB")])
        let s = Summary(states, span: june)
        #expect(s.tally(Area("GB")).total == 3)
        #expect(s.vague[Area("GB")] == 1)
        #expect(Summary(counties, span: june).vague[Area("GB", "England")] == 1)
    }

    @Test func midnightsWorkForRegions() {
        let t = timeline([shot("2026-06-01T12:00", london), shot("2026-06-02T12:00", london),
                          shot("2026-06-03T12:00", leeds)])
        let s = Summary(t, span: june)
        #expect(s.tally(Area("GB", "England", "London")).midnights == 1)
        #expect(s.tally(Area("GB", "England")).midnights == 2)
    }

    @Test func correctionKeepsStateOnlyWhenCountryAgrees() {
        let d = Day(2026, 6, 1)
        let kept = timeline([shot("2026-06-01T12:00", london)], [d: Correction(countries: ["GB", "FR"], midnight: "FR")])
        #expect(kept[d].areas == [Area("GB", "England", "London"), Area("FR")])
        let overruled = timeline([shot("2026-06-01T12:00", london)], [d: Correction(countries: ["FR"], midnight: nil)])
        #expect(overruled[d].areas == [Area("FR")])
    }

    @Test func namesAreSpelledOut() {
        #expect(StateNames.full("CO", country: "US") == "Colorado")
        #expect(StateNames.full("WA", country: "US") == "Washington")
        #expect(StateNames.full("WA", country: "AU") == "Western Australia")
        #expect(StateNames.full("England", country: "GB") == "England")
        #expect(StateNames.full("SG", country: "SG") == nil)
    }

    @Test func placesSavedByTheFirstVersionStillLoad() throws {
        let old = Data(#"{"country":"GB","city":"London","timeZone":"Europe/London"}"#.utf8)
        let p = try JSONDecoder().decode(Place.self, from: old)
        #expect(p.country == "GB")
        #expect(!p.isCurrent)
    }

    @Test func missingStateIsFilledFromTheSameCountyWhenUnambiguous() {
        func state(_ others: [Place]) -> String? {
            var known = [cell(leeds): Place(country: "US", county: "Orange County", city: nil, timeZone: nil)]
            for (n, p) in others.enumerated() { known[Cell(latitude: 10, longitude: Double(n))] = p }
            let t = Timeline(sightings: [shot("2026-06-01T12:00", leeds)], places: known, today: today)
            return t[Day(2026, 6, 1)].areas.first?.state
        }
        let california = Place(country: "US", state: "California", county: "Orange County", city: nil, timeZone: nil)
        let florida = Place(country: "US", state: "Florida", county: "Orange County", city: nil, timeZone: nil)
        #expect(state([california]) == "California")
        #expect(state([california, florida]) == nil)
        #expect(state([]) == nil)
    }
}

@Suite struct PositionAge {
    @Test func stalePositionCountsForWhenThePhoneWasThere() {
        // Airplane mode: a photo in New York still stamped with last night's London position.
        let t = timeline([shot("2026-06-02T14:00", london, fix: "2026-06-01T20:00"),
                          shot("2026-06-02T14:30", newYork, fix: "2026-06-02T14:30")])
        #expect(t[Day(2026, 6, 1)].countries == ["GB"])
        #expect(t[Day(2026, 6, 2)].countries == ["US"])
        #expect(!t[Day(2026, 6, 1)].suspicious)
        #expect(!t[Day(2026, 6, 2)].suspicious)
        #expect(t[Day(2026, 6, 1)].sightings.first?.staleHours == 18)
    }

    @Test func positionTimeStoredAsLocalTimeIsNotStale() {
        // New York is UTC-4 in June, so 14:00 UTC is written as 10:00.
        let t = timeline([shot("2026-06-02T01:00", newYork, fix: "2026-06-01T21:00"),
                          shot("2026-06-02T14:00", newYork, fix: "2026-06-02T10:00")])
        #expect(t[Day(2026, 6, 1)].sightings.first?.staleHours == nil)
        #expect(t[Day(2026, 6, 2)].sightings.first?.staleHours == nil)
        #expect(t[Day(2026, 6, 2)].countries == ["US"])
    }

    @Test func photoTimeStoredAsLocalTimeIsCorrected() {
        // Really 15:00 UTC, after a flight that left London at 07:00, but labelled 11:00.
        let t = timeline([shot("2026-06-02T07:00", london, fix: "2026-06-02T07:00"),
                          shot("2026-06-02T11:00", newYork, fix: "2026-06-02T15:00")])
        #expect(!t[Day(2026, 6, 2)].suspicious)
    }

    @Test func somebodyElsesFreshPhotoIsStillFlagged() {
        let t = timeline([shot("2026-06-02T12:00", london, fix: "2026-06-02T12:00"),
                          shot("2026-06-02T13:00", newYork, fix: "2026-06-02T13:00")])
        let r = t[Day(2026, 6, 2)]
        #expect(r.jumps.count == 1)
        #expect(r.jumps.first?.hours == 1)
        #expect(r.jumps.first?.from == "GB")
    }

    @Test func roughPositionIsUsedOnlyWithoutABetterOne() {
        let mast = shot("2026-06-01T12:00", paris, accuracy: 60_000)
        #expect(timeline([mast])[Day(2026, 6, 1)].countries == ["FR"])
        let t = timeline([mast, shot("2026-06-01T12:05", london, accuracy: 10)])
        #expect(t[Day(2026, 6, 1)].countries == ["GB"])
        #expect(!t[Day(2026, 6, 1)].suspicious)
    }
}

@Suite struct Photos {
    let june = DaySpan(Day(2026, 6, 1), Day(2026, 6, 30))

    @Test func listsOnlyPhotosFromTheAreaNewestDayFirst() {
        let t = timeline([shot("2026-06-01T18:00", paris), shot("2026-06-01T09:00", london),
                          shot("2026-06-01T08:00", leeds), shot("2026-06-03T09:00", london),
                          shot("2026-07-03T09:00", london)])
        let uk = t.photos(in: Area("GB"), span: june)
        #expect(uk.map(\.day) == [Day(2026, 6, 3), Day(2026, 6, 1)])
        #expect(uk.last?.photos.map(\.city) == ["Leeds", "London"])
        #expect(t.photos(in: Area("GB", "England", "London"), span: june).flatMap(\.photos).count == 2)
        #expect(t.photos(in: Area("FR"), span: june).flatMap(\.photos).count == 1)
        #expect(t.photos(in: Area("US"), span: june).isEmpty)
    }

    @Test func remembersTheLocalClock() {
        let t = timeline([shot("2026-06-01T18:00", newYork)])
        #expect(t[Day(2026, 6, 1)].sightings.first?.secondsFromGMT == -4 * 3600)
    }

    @Test func repeatedCityNamesAreShownOnce() {
        #expect(Timeline.tidy("Chichester, Chichester") == "Chichester")
        #expect(Timeline.tidy("City of Westminster, London") == "City of Westminster, London")
    }
}
