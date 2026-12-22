import AppKit
import Core
import SwiftUI

extension Color {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func c(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                    blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(dark) : c(light)
        })
    }
    static let page = pair(0xf9f9f9, 0x0b0b0b)
    static let surface = pair(0xffffff, 0x191919)
    static let ink = pair(0x191919, 0xefefef)
    static let ink2 = pair(0x666666, 0x9c9c9c)
    static let hairline = pair(0xe7e7e7, 0x303030)
    static let accentFill = pair(0x257de0, 0x338ced)
    static let accentText = pair(0x1b64be, 0x84b9f3)
    static let elsewhere = pair(0xe3e3e3, 0x3a3a3a)
    static let warn = pair(0xfbb315, 0xfbb315)
}

func countryName(_ code: String) -> String {
    if code == Area.seaCode { return "At sea or in the air" }
    if code == Area.anywhereCode { return "Any" }
    if code == Area.schengenCode { return "Schengen Area" }
    return Locale.current.localizedString(forRegionCode: code) ?? code
}

/// The name as it reads after "in": "the United Kingdom", but "France".
func inCountry(_ code: String) -> String {
    let takesThe: Set = ["GB", "US", "NL", "AE", "PH", "BS", "MV", "DO", "GM", "KY", "SC", "IM", Area.schengenCode]
    let english = Locale.current.language.languageCode == .english
    return (english && takesThe.contains(code) ? "the " : "") + countryName(code)
}

extension Area {
    var name: String { county ?? state ?? countryName(country) }
    /// "Denver County, Colorado", "Colorado" or "the United States", to follow "in".
    var inName: String {
        if let county, let state { return county == state ? county : "\(county), \(state)" }
        return state ?? inCountry(country)
    }
    /// A heading for the days spent here.
    var daysIn: String {
        switch self {
        case .sea: "Days at sea or in the air"
        case .anywhere: "Days with a known place"
        default: "Days in \(inName)"
        }
    }
    /// A heading for the photos taken here.
    var photosIn: String {
        switch self {
        case .sea: "At sea or in the air"
        case .anywhere: "Photos from everywhere"
        default: "Photos in \(inName)"
        }
    }
}

func flag(_ code: String) -> String {
    if code == Area.seaCode { return "🌊" }
    if code == Area.anywhereCode { return "🌍" }
    if code == Area.schengenCode { return "🇪🇺" }
    guard code.count == 2, code.allSatisfy({ $0.isASCII && $0.isUppercase }) else { return "" }
    return String(String.UnicodeScalarView(code.unicodeScalars.compactMap {
        UnicodeScalar(127397 + $0.value)
    }))
}

func plural(_ n: Int, _ word: String) -> String { "\(n.formatted()) \(word)\(n == 1 ? "" : "s")" }

extension Day {
    private func format(_ style: Date.FormatStyle) -> String {
        var s = style
        s.timeZone = TimeZone(secondsFromGMT: 0)!
        return utcDate.formatted(s)
    }
    var medium: String { format(.dateTime.day().month(.abbreviated).year()) }
    var full: String { format(.dateTime.weekday(.wide).day().month(.wide).year()) }
    var monthTitle: String { format(.dateTime.month(.wide).year()) }

    static var today: Day { Day(.now, in: .current) }

    /// For date pickers, which work in the Mac's own time zone.
    var localNoon: Date {
        let p = parts
        return Calendar.current.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: 12))!
    }
}
