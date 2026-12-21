import Foundation

/// One photo or video that carries a location.
public struct Sighting: Hashable, Sendable, Identifiable {
    public let id: String
    public let date: Date
    public let latitude: Double
    public let longitude: Double
    /// When the phone actually got this position. Without a signal, phones reuse an old one.
    public let fixDate: Date?
    /// Radius in metres the position is good to.
    public let accuracy: Double?
    /// Set by `Timeline` when the position was older than the photo.
    public internal(set) var staleHours: Double?
    /// Where this was, filled in by `Timeline`.
    public internal(set) var area: Area?
    public internal(set) var city: String?
    /// Offset of the local clock there, to show the time as it was on the day.
    public internal(set) var secondsFromGMT: Int?

    public init(id: String, date: Date, latitude: Double, longitude: Double,
                fixDate: Date? = nil, accuracy: Double? = nil) {
        self.id = id
        self.fixDate = fixDate
        self.accuracy = accuracy
        self.date = date
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Only a phone mast or a guess, often in the wrong country near coasts and borders.
    public var isRough: Bool { (accuracy ?? 0) > 10_000 }

    /// When the phone was at this position, given the time zone there.
    ///
    /// Photos sometimes stores one of the two times as local time labelled UTC, which shows
    /// up as a difference of exactly the zone's offset. That is not an old position.
    func whenThere(in zone: TimeZone) -> (date: Date, staleHours: Double?) {
        guard let fixDate else { return (date, nil) }
        let age = date.timeIntervalSince(fixDate)
        let offset = Double(zone.secondsFromGMT(for: date))
        let slack = 120.0
        if offset != 0 {
            if abs(age + offset) < slack { return (date, nil) }      // position time is local time
            if abs(age - offset) < slack { return (fixDate, nil) }   // photo time is local time
        }
        return age > 600 ? (fixDate, age / 3600) : (date, nil)
    }

    public var cell: Cell { Cell(latitude: latitude, longitude: longitude) }

    public func kilometres(to other: Sighting) -> Double {
        let rad = Double.pi / 180
        let dLat = (other.latitude - latitude) * rad
        let dLon = (other.longitude - longitude) * rad
        let h = pow(sin(dLat / 2), 2)
            + cos(latitude * rad) * cos(other.latitude * rad) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(min(1, sqrt(h)))
    }
}

/// A square of roughly 1-2 km. All photos in one share a single place lookup, made
/// for the centre of the square rather than for the exact spot of any photo.
public struct Cell: Hashable, Codable, Sendable {
    public static let size = 0.02
    public let row: Int
    public let column: Int

    public init(latitude: Double, longitude: Double) {
        row = Int((latitude / Self.size).rounded(.down))
        column = Int((longitude / Self.size).rounded(.down))
    }

    public init?(key: String) {
        let p = key.split(separator: ",").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        row = p[0]
        column = p[1]
    }

    public var key: String { "\(row),\(column)" }
    public var latitude: Double { min(90, max(-90, (Double(row) + 0.5) * Self.size)) }
    public var longitude: Double { min(180, max(-180, (Double(column) + 0.5) * Self.size)) }
}

public struct Place: Hashable, Codable, Sendable {
    public var country: String?      // ISO code, nil at sea
    public var state: String?
    public var county: String?
    public var city: String?
    public var timeZone: String?
    /// Which fields the lookup asked for. Older saved places lack regions, wholly or on coasts.
    public var version: Int?

    public static let currentVersion = 3
    public var isCurrent: Bool { version == Self.currentVersion }

    public init(country: String?, state: String? = nil, county: String? = nil, city: String?, timeZone: String?) {
        self.country = country
        self.state = state
        self.county = county
        self.city = city
        self.timeZone = timeZone
        version = Self.currentVersion
    }
}

/// What the user says about a day, which always beats the photos.
public struct Correction: Hashable, Codable, Sendable {
    /// Countries set foot in that day.
    public var countries: [String]
    /// Where the user was at the midnight that ended the day.
    public var midnight: String?
    public init(countries: [String], midnight: String?) {
        self.countries = countries
        self.midnight = midnight
    }
}

public struct Visit: Hashable, Sendable {
    public let country: String
    public let cities: [String]
    public let photos: Int
}

/// Two photos in a row, too far apart for anyone to have taken both.
public struct Jump: Hashable, Sendable {
    public let from: String
    public let to: String
    public let kilometres: Double
    /// Real time elapsed, so time zones are already allowed for.
    public let hours: Double
    public let photos: Set<String>
}

public enum Basis: Hashable, Sendable {
    case photos
    case corrected
    /// No photos, but the photos on both sides agree on the country.
    case likely
    /// No photos, and nothing safe to infer.
    case unknown
}

public struct DayRecord: Hashable, Sendable, Identifiable {
    public let day: Day
    public let basis: Basis
    public let visits: [Visit]
    /// Everywhere the day touched, each as precisely as the evidence allows.
    public let areas: Set<Area>
    /// Where the midnight ending this day was spent, nil when the evidence disagrees or is missing.
    public let midnightArea: Area?
    /// Impossibly fast travel to or from this day, usually a photo someone else took.
    public let jumps: [Jump]
    public let sightings: [Sighting]

    public var id: Int { day.number }
    public var countries: [String] { visits.map(\.country) }
    public var midnight: String? { midnightArea?.country }
    public var suspicious: Bool { !jumps.isEmpty }
    public func touches(_ area: Area) -> Bool { areas.contains { area.contains($0) } }
}
