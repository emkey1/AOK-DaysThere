import Foundation
import Testing
@testable import Core

@Suite struct NearbyPhotos {
    /// `metres` north of a point.
    func north(_ p: (Double, Double), _ metres: Double) -> (Double, Double) { (p.0 + metres / 111_195, p.1) }

    @Test func widensWithTheDistanceAndIgnoresDates() {
        let spot = shot("2026-05-23T12:00", london)
        let t = timeline([spot, shot("2019-03-01T12:00", north(london, 40)), shot("2019-03-01T09:00", north(london, -90)),
                          shot("2022-07-04T12:00", north(london, 400)), shot("2024-01-01T12:00", leeds)])
        let near = t.nearby(spot, reach: 1)
        #expect(near.days(within: 0.01).flatMap(\.photos).map(\.id) == [spot.id])
        #expect(near.days(within: 0.05).map(\.day) == [Day(2026, 5, 23), Day(2019, 3, 1)])
        let wide = near.days(within: 0.1)
        #expect(wide.map(\.photos.count) == [1, 2])
        #expect(wide[1].photos[0].id.hasPrefix("2019-03-01T09"))   // in the order taken
        #expect(near.days(within: 1).count == 3)
    }

    @Test func measuresEastAndWestToo() {
        // At 51.5 degrees north, 0.001 degrees of longitude is 69 m.
        let spot = shot("2026-05-23T12:00", london)
        let t = timeline([spot, shot("2025-05-23T12:00", (london.0, london.1 + 0.001))])
        let near = t.nearby(spot, reach: 1)
        #expect(near.days(within: 0.065).count == 1)
        #expect(near.days(within: 0.075).count == 2)
    }
}
