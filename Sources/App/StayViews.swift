import Core
import SwiftUI

extension StayLimit {
    var tint: Color {
        switch level {
        case .fine: .accentFill
        case .close: .warn
        case .over: .red
        }
    }

    /// "47 days left", or how far over.
    var headline: String {
        if level == .over { return "\(plural(used - Self.allowed, "day")) over the limit" }
        if left == 0 { return "No days left" }
        return "\(plural(left, "day")) left"
    }

    /// What it means for the days ahead.
    var advice: String {
        guard let lastDay else { return "The first day you could go back is \(nextEntry.medium)." }
        return lastDay == today ? "Today is the last day you can be there. You could go back on \(nextEntry.medium)."
            : "If you're there every day from today, your last day is \(lastDay.medium)."
    }
}

/// Days used out of 90, as a bar that changes color near the limit.
private struct StayBar: View {
    let stay: StayLimit
    var body: some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: 3).fill(Color.elsewhere)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(stay.tint)
                        .frame(width: g.size.width * min(1, CGFloat(stay.used) / CGFloat(StayLimit.allowed)))
                }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct StayHeadline: View {
    let stay: StayLimit
    var body: some View {
        HStack(spacing: 5) {
            if stay.level != .fine {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(stay.tint)
            }
            Text(stay.headline)
        }
    }
}

/// Always in view under the list of countries, whatever country and dates are chosen.
struct StayGauge: View {
    let stay: StayLimit
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("\(flag(Area.schengenCode)) Schengen 90/180").fontWeight(.semibold)
                    Spacer()
                    Text("\(stay.used) of \(StayLimit.allowed)").monospacedDigit().foregroundStyle(Color.ink2)
                }
                StayBar(stay: stay)
                StayHeadline(stay: stay).font(.caption)
                    .foregroundStyle(stay.level == .fine ? Color.ink2 : Color.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Days in the Schengen Area in the past 180. \(stay.advice)")
    }
}

/// The limit in full, with the countries the days were spent in.
struct StayCard: View {
    let stay: StayLimit
    let summary: Summary
    let choose: (Area) -> Void

    var body: some View {
        let countries = summary.countries.filter { Area.schengen.contains($0.area) }
        VStack(alignment: .leading, spacing: 14) {
            Text("90 days in any 180").font(.headline)
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        StayHeadline(stay: stay).font(.title3.weight(.semibold))
                        Spacer()
                        Text("\(stay.used) of \(StayLimit.allowed) used, as of today").foregroundStyle(Color.ink2)
                    }
                    StayBar(stay: stay)
                    Text(stay.advice)
                    if stay.likely > 0 {
                        Text("\(plural(stay.likely, "day")) of the \(stay.used) had no photos and \(stay.likely == 1 ? "is" : "are") only likely.")
                            .foregroundStyle(Color.ink2)
                    }
                    if stay.unknown > 0 {
                        Text("\(plural(stay.unknown, "day")) in the past 180 \(stay.unknown == 1 ? "has" : "have") no answer and \(stay.unknown == 1 ? "isn't" : "aren't") counted. Set any that were in the zone.")
                            .foregroundStyle(Color.ink2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Countries in the dates above").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink2)
                    if countries.isEmpty { Text("None.").foregroundStyle(Color.ink2) }
                    ForEach(countries, id: \.area) { t in
                        AreaRow(title: "\(flag(t.area.country)) \(t.area.name)", tally: t,
                                most: max(countries[0].total, 1), chosen: false) { choose(t.area) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 4) {
                Text("Days of arrival and departure both count. The limit is for visitors: it doesn't apply to EU citizens, and days on a residence permit or long-stay visa don't count.")
                Link("Official calculator", destination: URL(string: "https://home-affairs.ec.europa.eu/policies/schengen/border-crossing/short-stay-calculator_en")!)
            }
            .font(.caption).foregroundStyle(Color.ink2)
        }
    }
}
