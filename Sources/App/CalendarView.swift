import Core
import SwiftUI

struct CalendarView: View {
    let timeline: Timeline
    let span: DaySpan
    let area: Area
    @Binding var selected: Day?

    private var months: [Day] {
        var out: [Day] = []
        var (y, m, _) = span.first.parts
        while Day(y, m, 1) <= span.last {
            out.append(Day(y, m, 1))
            (y, m) = m == 12 ? (y + 1, 1) : (y, m + 1)
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            legend
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 178, maximum: 230), spacing: 24, alignment: .top)],
                      alignment: .leading, spacing: 24) {
                ForEach(months) { month in
                    MonthView(first: month, timeline: timeline, span: span, area: area, selected: $selected)
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 18) {
            key(area == .sea ? countryName(Area.seaCode) : area == .anywhere ? "Known place" : "In \(area.inName)") {
                DayFill(style: .here)
            }
            key("Likely, no photos that day") { DayFill(style: .likelyHere) }
            if area != .anywhere { key("Somewhere else") { DayFill(style: .elsewhere) } }
            key("Unknown") { DayFill(style: .unknown) }
            key("Worth checking") { Circle().fill(Color.warn).frame(width: 7, height: 7) }
        }
        .font(.caption)
        .foregroundStyle(Color.ink2)
    }

    private func key(_ text: String, @ViewBuilder swatch: () -> some View) -> some View {
        HStack(spacing: 6) {
            swatch().frame(width: 14, height: 14)
            Text(text)
        }
    }
}

enum DayStyle { case here, likelyHere, elsewhere, unknown }

struct DayFill: View {
    let style: DayStyle
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        switch style {
        case .here: shape.fill(Color.accentFill)
        case .likelyHere:
            shape.fill(Color.accentFill.opacity(0.16))
                .overlay(shape.strokeBorder(Color.accentFill, lineWidth: 1.5))
        case .elsewhere: shape.fill(Color.elsewhere)
        case .unknown:
            shape.strokeBorder(Color.ink2.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
        }
    }
}

private struct MonthView: View {
    let first: Day
    let timeline: Timeline
    let span: DaySpan
    let area: Area
    @Binding var selected: Day?

    private var cells: [Day?] {
        let weekday = Day.utc.component(.weekday, from: first.utcDate)
        let lead = (weekday - Calendar.current.firstWeekday + 7) % 7
        let length = Day.utc.range(of: .day, in: .month, for: first.utcDate)!.count
        return Array(repeating: nil, count: lead) + (0..<length).map { first + $0 }
    }

    var body: some View {
        let count = (0..<31).map { first + $0 }
            .filter { $0.parts.month == first.parts.month && $0 >= span.first && $0 <= span.last }
            .filter { timeline[$0].touches(area) }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(first.monthTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                Spacer()
                if count > 0 {
                    Text(plural(count, "day")).font(.caption).monospacedDigit().foregroundStyle(Color.ink2)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 24) }
                }
            }
        }
    }

    private func cell(_ day: Day) -> some View {
        DayCell(record: timeline[day], area: area, inside: day >= span.first && day <= span.last,
                chosen: selected == day) { selected = day }
            .equatable()
    }
}

/// One square. Holds only its own day, so it redraws only when that day changes.
private struct DayCell: View, Equatable {
    let record: DayRecord
    let area: Area
    let inside: Bool
    let chosen: Bool
    let action: () -> Void

    nonisolated static func == (a: DayCell, b: DayCell) -> Bool {
        a.chosen == b.chosen && a.inside == b.inside && a.area == b.area && a.record == b.record
    }

    var body: some View {
        let style: DayStyle = switch record.basis {
        case .unknown: .unknown
        case .likely where record.touches(area): .likelyHere
        // Somewhere in the zone, which could have been this country.
        case .likely: record.areas == [.schengen] && area.isInSchengen ? .unknown : .elsewhere
        default: record.touches(area) ? .here : .elsewhere
        }
        Button(action: action) {
            Text("\(record.day.parts.day)")
                .font(.system(size: 11)).monospacedDigit()
                .foregroundStyle(style == .here ? Color.white : style == .likelyHere ? Color.ink : Color.ink2)
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(DayFill(style: style))
                .overlay(alignment: .topTrailing) {
                    if record.suspicious {
                        Circle().fill(Color.warn).stroke(Color.surface, lineWidth: 1.5)
                            .frame(width: 8, height: 8).offset(x: 2, y: -2)
                    }
                }
                .overlay {
                    if chosen {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(Color.ink, lineWidth: 2).padding(-2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!inside)
        .opacity(inside ? 1 : 0.18)
        .help(tooltip(record))
        .accessibilityLabel(tooltip(record))
    }

    private func tooltip(_ r: DayRecord) -> String {
        let place = r.basis == .likely ? r.areas.map(\.name).joined(separator: ", ") : r.visits.map { v in
            v.cities.isEmpty ? countryName(v.country) : "\(v.cities.joined(separator: ", ")), \(countryName(v.country))"
        }.joined(separator: " and ")
        return switch r.basis {
        case .unknown: "\(r.day.medium): unknown"
        case .likely: "\(r.day.medium): likely \(place)"
        case .corrected: "\(r.day.medium): \(place) (set by you)"
        case .photos: "\(r.day.medium): \(place)" + (r.suspicious ? " (worth checking)" : "")
        }
    }
}
