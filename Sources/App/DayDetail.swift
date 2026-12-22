import Core
import SwiftUI

struct DayDetail: View {
    let store: Store
    let day: Day
    let countries: [String]
    @State private var editing = false

    var body: some View {
        let record = store.timeline[day]
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(day.full).font(.title3.weight(.semibold))
                    Text(explanation(record)).font(.callout).foregroundStyle(Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if record.suspicious {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Impossible travel", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline).symbolRenderingMode(.multicolor)
                        ForEach(record.jumps, id: \.self) { Text(describe($0)) }
                        Text(record.jumps.contains { [$0.from, $0.to].contains(Area.seaCode) }
                             ? "Time zones are already allowed for. If you were on a ship, its Wi-Fi may have given your phone a false position, often the ship's home port. Otherwise one photo is probably somebody else's. Right-click the wrong one and choose Not Mine. The photos involved have a yellow outline, and one may be on the day before or after."
                             : "Time zones are already allowed for. One photo is probably somebody else's. Right-click it and choose Not Mine. The photos involved have a yellow outline, and one may be on the day before or after.")
                            .foregroundStyle(Color.ink2)
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }

                ForEach(record.visits, id: \.country) { visit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(flag(visit.country)) \(countryName(visit.country))").font(.headline)
                        ForEach(regions(record, visit.country), id: \.self) { Text($0) }
                        if !visit.cities.isEmpty {
                            Text(visit.cities.joined(separator: ", ")).foregroundStyle(Color.ink2)
                        }
                    }
                }

                LabeledContent("At midnight that night") {
                    Text(record.midnightArea.map { $0.state == nil ? $0.name : "\($0.inName), \($0.country)" } ?? "Unknown")
                        .multilineTextAlignment(.trailing)
                }

                HStack {
                    Button(record.basis == .corrected ? "Edit Correction…" : "Correct This Day…") { editing = true }
                    if record.basis == .corrected {
                        Button("Undo Correction") { store.correct(day, nil) }
                    }
                }

                if !record.sightings.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(plural(record.sightings.count, "photo") + " with a location").font(.headline)
                        PhotoGrid(photos: record.sightings, size: 76, flagged: Set(record.jumps.flatMap(\.photos)),
                                  store: store) { record.sightings }
                    }
                }

                if let wrong = store.timeline.misplaced[day] {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(plural(wrong.count, "photo") + " with a false position").font(.headline)
                        Text("Not counted. The position is too far from the photos before and after, which fits a ship's Wi-Fi reporting its home port.")
                            .font(.callout).foregroundStyle(Color.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        PhotoGrid(photos: wrong, size: 76, flagged: [], store: store) { wrong }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $editing) {
            CorrectionSheet(store: store, day: day, record: record, countries: countries)
        }
    }

    /// "West Yorkshire, England" for each county, or just the state where that is all we know.
    private func regions(_ r: DayRecord, _ country: String) -> [String] {
        r.areas.filter { $0.country == country && $0.state != nil }.map(\.inName).sorted()
    }

    private func describe(_ j: Jump) -> String {
        let distance = Measurement(value: j.kilometres, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        let minutes = Int((j.hours * 60).rounded())
        let time = minutes < 60 ? plural(minutes, "minute") : String(format: "%.1f hours", j.hours)
        return "\(countryName(j.from)) to \(countryName(j.to)): \(distance) in \(time)."
    }

    private func explanation(_ r: DayRecord) -> String {
        switch r.basis {
        case .photos: "Based on your photos."
        case .corrected: "Set by you."
        case .likely: "No located photos this day. The ones before and after are both from here."
        case .unknown: "No located photos, and the days around it don't settle it."
        }
    }
}

private struct CorrectionSheet: View {
    let store: Store
    let day: Day
    let record: DayRecord
    let countries: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [String] = []
    @State private var midnight = ""

    /// Countries already in the photos first, then every other one by name. The sea has its
    /// own entry above them.
    private var options: [String] {
        let known = countries.filter { $0 != Area.seaCode }
        let rest = Locale.Region.isoRegions.map(\.identifier)
            .filter { $0.count == 2 && !known.contains($0) }
            .sorted { countryName($0).localizedCompare(countryName($1)) == .orderedAscending }
        return known + rest
    }

    private func add(_ code: String) {
        chosen.append(code)
        midnight = code
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Where were you on \(day.medium)?").font(.title3.weight(.semibold))
            ForEach(chosen, id: \.self) { code in
                HStack {
                    Text("\(flag(code)) \(countryName(code))")
                    Spacer()
                    Button("Remove", systemImage: "minus.circle") {
                        chosen.removeAll { $0 == code }
                        if midnight == code { midnight = chosen.last ?? "" }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            Menu(chosen.isEmpty ? "Choose a Country or At Sea" : "Add Another") {
                if !chosen.contains(Area.seaCode) {
                    Button("\(flag(Area.seaCode)) \(countryName(Area.seaCode))") { add(Area.seaCode) }
                    Divider()
                }
                ForEach(options.filter { !chosen.contains($0) }, id: \.self) { code in
                    Button("\(flag(code)) \(countryName(code))") { add(code) }
                }
            }
            Picker("At midnight that night", selection: $midnight) {
                Text("Not sure").tag("")
                ForEach(chosen, id: \.self) { Text(countryName($0)).tag($0) }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.correct(day, Correction(countries: chosen, midnight: midnight.isEmpty ? nil : midnight))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            // Someone correcting a guess wants to replace it, not add to it.
            guard record.basis != .likely else { return }
            chosen = record.countries
            if let m = record.midnight, chosen.contains(m) { midnight = m }
        }
    }
}
