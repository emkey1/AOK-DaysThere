/// The photos around one spot, ready to be narrowed or widened quickly.
public struct Nearby: Sendable {
    /// Nearest first.
    private let found: [(km: Double, day: Day, photo: Sighting)]

    init(_ found: [(km: Double, day: Day, photo: Sighting)]) {
        self.found = found.sorted { $0.km < $1.km }
    }

    /// Photos no further than `km` from the spot, newest day first.
    public func days(within km: Double) -> [PhotoDay] {
        Dictionary(grouping: found.prefix { $0.km <= km }, by: \.day)
            .map { PhotoDay(day: $0.key, photos: $0.value.map(\.photo).sorted { $0.date < $1.date }) }
            .sorted { $0.day > $1.day }
    }
}

extension Timeline {
    /// Every photo within `reach` km of where `spot` was taken, whatever the date. Photos set
    /// aside as not yours or as falsely placed are left out.
    public func nearby(_ spot: Sighting, reach: Double) -> Nearby {
        // A degree of latitude is 111 km everywhere, which rules most photos out cheaply.
        let band = reach / 110
        var found: [(km: Double, day: Day, photo: Sighting)] = []
        for r in records.values {
            for s in r.sightings where abs(s.latitude - spot.latitude) <= band {
                let km = s.kilometres(to: spot)
                if km <= reach { found.append((km, r.day, s)) }
            }
        }
        return Nearby(found)
    }
}
