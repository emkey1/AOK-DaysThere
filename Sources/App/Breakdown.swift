import Core
import SwiftUI

/// Every country in the library: the ones in the chosen dates by days, then all the others.
struct CountryList: View {
    let summary: Summary
    let allTime: Summary
    let area: Area
    let stay: StayLimit?
    /// The second value is true when the country only shows up outside the chosen dates.
    let choose: (Area, Bool) -> Void
    let openStay: () -> Void

    var body: some View {
        let here = summary.countries
        let elsewhere = allTime.countries.filter { summary.tally($0.area).total == 0 }
            .sorted { ($0.last ?? allTime.span.first) > ($1.last ?? allTime.span.first) }
        let sea = summary.tally(.sea)
        let most = max(here.first?.total ?? 1, 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Countries").font(.headline)
                Spacer()
                Text("\(here.count) in these dates, \(allTime.countries.count) in all")
                    .font(.caption).foregroundStyle(Color.ink2)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if here.isEmpty { Text("No located photos in these dates.").foregroundStyle(Color.ink2) }
                    ForEach(here, id: \.area) { t in
                        AreaRow(title: "\(flag(t.area.country)) \(t.area.name)", tally: t, most: most,
                                chosen: t.area.country == area.country || area == .schengen && area.contains(t.area)) { choose(t.area, false) }
                    }
                    if sea.total > 0 {
                        AreaRow(title: "\(flag(Area.seaCode)) \(countryName(Area.seaCode))", tally: sea, most: most,
                                chosen: area == .sea) { choose(.sea, false) }
                    }
                    if !elsewhere.isEmpty {
                        Text("Other times").font(.subheadline.weight(.semibold)).padding(.top, 6)
                        ForEach(elsewhere, id: \.area) { t in
                            Button { choose(t.area, true) } label: {
                                HStack {
                                    Text("\(flag(t.area.country)) \(t.area.name)").lineLimit(1)
                                    Spacer()
                                    Text(t.last.map { "last in \($0.monthTitle)" } ?? "")
                                        .font(.caption).foregroundStyle(Color.ink2)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("\(plural(t.total, "day")) in all. Click to see them.")
                        }
                    }
                }
                .padding(.trailing, 10)
            }
            if let stay {
                Divider()
                StayGauge(stay: stay, open: openStay)
            }
        }
    }
}

struct AreaRow: View {
    let title: String
    let tally: Tally
    let most: Int
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).fontWeight(chosen ? .semibold : .regular).lineLimit(1)
                    Spacer()
                    Text(plural(tally.total, "day")).monospacedDigit().foregroundStyle(Color.ink2)
                }
                GeometryReader { g in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(chosen ? Color.accentFill : Color.ink2.opacity(0.45))
                        .frame(width: max(3, g.size.width * CGFloat(tally.total) / CGFloat(most)))
                }
                .frame(height: 6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(tally.confirmed) confirmed, \(tally.likely) likely, \(plural(tally.midnights, "midnight"))")
    }
}

/// States of the chosen country, and counties of the chosen state beside them.
struct RegionList: View {
    let summary: Summary
    let country: String
    let area: Area
    let choose: (Area) -> Void

    var body: some View {
        let states = summary.children(of: Area(country))
        // With a single state there is nothing to pick, so go straight to its counties.
        let open = area.state.map { Area(country, $0) } ?? (states.count == 1 ? states[0].area : nil)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Within \(inCountry(country))").font(.headline)
                Spacer()
                if area.state != nil { Button("Show All of \(inCountry(country))") { choose(Area(country)) } }
            }
            if states.isEmpty {
                Text("No states or counties known for these dates yet. They appear as places are looked up.")
                    .foregroundStyle(Color.ink2)
            } else {
                HStack(alignment: .top, spacing: 32) {
                    column("States and regions", states, vague: summary.vague[Area(country)] ?? 0)
                    if let open {
                        column("Counties and districts in \(open.name)", summary.children(of: open),
                               vague: summary.vague[open] ?? 0)
                    } else {
                        Text("Choose a state or region to see its counties.")
                            .foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text("A day in two places counts for both, so these can add up to more than the total.")
                    .font(.caption).foregroundStyle(Color.ink2)
            }
        }
    }

    private func column(_ title: String, _ rows: [Tally], vague: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink2)
            ForEach(rows, id: \.area) { t in
                AreaRow(title: t.area.name, tally: t, most: max(rows[0].total, 1),
                        chosen: t.area.contains(area)) { choose(t.area) }
            }
            if vague > 0 {
                HStack {
                    Text("Not known which")
                    Spacer()
                    Text(plural(vague, "day")).monospacedDigit()
                }
                .foregroundStyle(Color.ink2)
                .help("Mostly days without photos, where the days before and after were in different places.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One row per year and one cell per month, for spans too long to show day by day.
struct YearsView: View {
    let timeline: Timeline
    let span: DaySpan
    let area: Area
    let open: (Int) -> Void

    var body: some View {
        var counts: [Int: [Int]] = [:]
        for (day, record) in timeline.records where day >= span.first && day <= span.last && record.touches(area) {
            let p = day.parts
            counts[p.year, default: Array(repeating: 0, count: 12)][p.month - 1] += 1
        }
        let years = Array((span.first.parts.year...span.last.parts.year).reversed())
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(area.daysIn), month by month").font(.headline)
                Text("Click a year to see its days.").font(.callout).foregroundStyle(Color.ink2)
            }
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    Text("")
                    ForEach(1...12, id: \.self) { m in
                        Text(Calendar.current.shortMonthSymbols[m - 1])
                    }
                    Text("Total").gridColumnAlignment(.trailing)
                }
                .font(.caption).foregroundStyle(Color.ink2)
                ForEach(years, id: \.self) { year in
                    let row = counts[year] ?? Array(repeating: 0, count: 12)
                    GridRow {
                        Button(String(year)) { open(year) }.buttonStyle(.link).monospacedDigit()
                            .padding(.trailing, 8)
                        ForEach(0..<12, id: \.self) { m in cell(row[m]) }
                        Text(row.reduce(0, +).formatted()).monospacedDigit().padding(.leading, 12)
                    }
                }
            }
        }
    }

    private func cell(_ n: Int) -> some View {
        let strength = n == 0 ? 0 : 0.18 + 0.82 * Double(n) / 31
        return Text(n == 0 ? "" : "\(n)")
            .font(.system(size: 11)).monospacedDigit()
            .foregroundStyle(strength > 0.62 ? Color.white : Color.ink)
            .frame(maxWidth: .infinity).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(n == 0 ? Color.elsewhere.opacity(0.5) : Color.accentFill.opacity(strength)))
    }
}
