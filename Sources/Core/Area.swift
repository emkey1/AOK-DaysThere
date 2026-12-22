import Foundation

/// A country, or a state inside it, or a county inside that.
public struct Area: Hashable, Codable, Sendable {
    public let country: String
    public let state: String?
    public let county: String?

    /// Stands in for a country when a photo was taken over open water.
    public static let seaCode = "SEA"
    public static let sea = Area(seaCode)

    /// Stands in for a country when any known place will do, the open sea included.
    public static let anywhereCode = "ANY"
    public static let anywhere = Area(anywhereCode)

    /// The European countries that share one limit on visits, treated as a single place.
    public static let schengenCode = "SCHENGEN"
    public static let schengen = Area(schengenCode)

    /// The 29 members as of 2026. Cyprus and Ireland are not among them. Åland (AX) is part of
    /// Finland. Monaco, San Marino and the Vatican are not members, but have no border checks,
    /// so days there count in practice. Overseas parts of France, the Netherlands and others
    /// have their own codes and are outside.
    static let schengenMembers: Set = [
        "AT", "BE", "BG", "HR", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IS", "IT", "LV", "LI", "LT",
        "LU", "MT", "NL", "NO", "PL", "PT", "RO", "SK", "SI", "ES", "SE", "CH", "AX", "MC", "SM", "VA",
    ]
    public var isInSchengen: Bool { country == Self.schengenCode || Self.schengenMembers.contains(country) }

    public init(_ country: String, _ state: String? = nil, _ county: String? = nil) {
        self.country = country
        self.state = state
        self.county = state == nil ? nil : county
    }

    /// The most specific area both share, or nil when even the country differs. Two countries
    /// in the Schengen Area still share that.
    public func common(with other: Area) -> Area? {
        guard country == other.country else { return isInSchengen && other.isInSchengen ? .schengen : nil }
        guard let state, state == other.state else { return Area(country) }
        return county == other.county ? self : Area(country, state)
    }

    /// This area and everything it sits inside.
    public var levels: [Area] {
        var out = [Area(country)]
        if let state { out.append(Area(country, state)) }
        if county != nil { out.append(self) }
        return out
    }

    public var parent: Area? {
        if county != nil { return Area(country, state) }
        return state == nil ? nil : Area(country)
    }

    public func contains(_ other: Area) -> Bool {
        switch self {
        case .anywhere: true
        case .schengen: other.isInSchengen
        default: other.levels.contains(self)
        }
    }
}

/// Apple Maps abbreviates states in some countries. These are the full names.
public enum StateNames {
    public static func full(_ name: String?, country: String?) -> String? {
        // City states come back as their own country code, which says nothing extra.
        guard let name, !name.isEmpty, let country, name != country else { return nil }
        return tables[country]?[name] ?? name
    }

    private static let tables: [String: [String: String]] = [
        "US": parse("AL Alabama,AK Alaska,AZ Arizona,AR Arkansas,CA California,CO Colorado,CT Connecticut,DE Delaware,DC District of Columbia,FL Florida,GA Georgia,HI Hawaii,ID Idaho,IL Illinois,IN Indiana,IA Iowa,KS Kansas,KY Kentucky,LA Louisiana,ME Maine,MD Maryland,MA Massachusetts,MI Michigan,MN Minnesota,MS Mississippi,MO Missouri,MT Montana,NE Nebraska,NV Nevada,NH New Hampshire,NJ New Jersey,NM New Mexico,NY New York,NC North Carolina,ND North Dakota,OH Ohio,OK Oklahoma,OR Oregon,PA Pennsylvania,RI Rhode Island,SC South Carolina,SD South Dakota,TN Tennessee,TX Texas,UT Utah,VT Vermont,VA Virginia,WA Washington,WV West Virginia,WI Wisconsin,WY Wyoming"),
        "CA": parse("AB Alberta,BC British Columbia,MB Manitoba,NB New Brunswick,NL Newfoundland and Labrador,NS Nova Scotia,NT Northwest Territories,NU Nunavut,ON Ontario,PE Prince Edward Island,QC Quebec,SK Saskatchewan,YT Yukon"),
        "AU": parse("ACT Australian Capital Territory,NSW New South Wales,NT Northern Territory,QLD Queensland,SA South Australia,TAS Tasmania,VIC Victoria,WA Western Australia"),
    ]

    private static func parse(_ list: String) -> [String: String] {
        Dictionary(uniqueKeysWithValues: list.split(separator: ",").map {
            let p = $0.split(separator: " ", maxSplits: 1)
            return (String(p[0]), String(p[1]))
        })
    }
}
