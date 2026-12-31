import Core
import SwiftUI
import UniformTypeIdentifiers

enum Period: Hashable {
    case past365, past180, all, year(Int), taxYear(Int), usTaxYear(Int), custom

    var label: String {
        switch self {
        case .past365: "Past 365 days"
        case .past180: "Past 180 days"
        case .all: "All photos"
        case .year(let y): String(y)
        case .taxYear(let y): "UK tax year \(y)/\(String(format: "%02d", (y + 1) % 100))"
        case .usTaxYear(let y): "US tax year \(y)"
        case .custom: "Custom dates"
        }
    }
}

/// Sample data keeps its own, so trying it never changes the real app's.
@MainActor let savedChoices = CommandLine.arguments.contains("--demo")
    ? UserDefaults(suiteName: "local.wherewasi.demo") : .standard

struct ContentView: View {
    @Bindable var store: Store
    @AppStorage("country", store: savedChoices) private var country = "GB"
    /// A state or county inside `country`, or nil for all of it.
    @State private var region: Area?
    @State private var period = Period.past365
    @State private var from = (Day.today - 364).localNoon
    @State private var to = Date.now
    @State private var selected: Day?
    @State private var goTo = Date.now
    @State private var goingTo = false
    @State private var exporting = false
    @State private var showingPhotos = false
    @Environment(\.openWindow) private var openWindow

    private var area: Area { region ?? Area(country) }

    private func choose(_ new: Area) {
        country = new.country
        region = new.state == nil ? nil : new
    }

    private var span: DaySpan {
        switch period {
        case .all: store.allTime.span
        case .past365: .past365(endingOn: store.timeline.today)
        case .past180: .past180(endingOn: store.timeline.today)
        case .year(let y), .usTaxYear(let y): DaySpan(Day(y, 1, 1), min(Day(y, 12, 31), store.timeline.today))
        case .taxYear(let y): DaySpan(Day(y, 4, 6), min(Day(y + 1, 4, 5), store.timeline.today))
        case .custom: DaySpan(Day(from, in: .current), Day(to, in: .current))
        }
    }

    private var countries: [String] {
        Set(store.allTime.countries.map(\.area.country)).union(["GB", country])
            .subtracting([Area.anywhereCode, Area.schengenCode])
            .sorted { countryName($0).localizedCompare(countryName($1)) == .orderedAscending }
    }

    var body: some View {
        Group {
            switch store.phase {
            case .welcome: Welcome(start: store.startScan)
            case .denied: Denied(retry: store.startScan)
            case .reading: ProgressView("Reading dates and locations from Photos…").controlSize(.large)
            case .ready: main
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .navigationTitle("AOK-DaysThere")
        .onAppear {
            guard store.isDemo else { return }
            let args = CommandLine.arguments
            // These choose what scripts/screenshots.sh takes pictures of.
            if args.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
            if args.contains("--clean") { choose(Area("GB")) }
            if args.contains("--all") { period = .all }
            if args.contains("--region") { choose(Area("GB", "England")) }
            if args.contains("--photos") { showingPhotos = true }
            if args.contains("--day") { selected = Day.today - 70 }
            if args.contains("--schengen") { openStay() }
            if let code = args.first(where: { $0.hasPrefix("--country=") })?.dropFirst(10) { choose(Area(String(code))) }
            if args.contains("--nearby"), let spot = store.sightings.last(where: { $0.id.hasPrefix("demo-London") }) {
                store.spot = spot
                openWindow(id: "nearby")
            }
        }
    }

    private var main: some View {
        let summary = store.summary(for: span)
        return Group {
            if showingPhotos {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        filters
                        Status(store: store)
                    }
                    .padding(.horizontal, 24).padding(.vertical, 16)
                    Divider()
                    PhotosView(store: store, summary: summary, area: area, span: span, selected: $selected, choose: pick,
                               openStay: openStay)
                }
            } else {
                overview(summary)
            }
        }
        .copiesChosenPhoto(store, in: [AnyHashable(area), span, showingPhotos, selected])
        .inspector(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let selected {
                DayDetail(store: store, day: selected, countries: countries)
                    .inspectorColumnWidth(min: 270, ideal: 300, max: 400)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $showingPhotos) {
                    Text("Calendar").tag(false)
                    Text("Photos").tag(true)
                }
                .pickerStyle(.segmented)
            }
            ToolbarItemGroup {
                Button("Go to Date", systemImage: "calendar") { goingTo = true }
                    .help("See where you were on one date")
                    .popover(isPresented: $goingTo) { goToPopover }
                Button("Export", systemImage: "square.and.arrow.up") { exporting = true }
                    .help("Save one row per day as a CSV file")
                Button("Rescan", systemImage: "arrow.clockwise") { store.startScan() }
                    .help("New photos are added by themselves. Click to read the whole library again (⌘R).")
                    .disabled(store.isDemo)
            }
        }
        .fileExporter(isPresented: $exporting, document: exporting ? CSVFile(text: CSV.export(store.timeline, span: span, name: countryName)) : nil,
                      contentType: .commaSeparatedText,
                      defaultFilename: "Where I was \(span.first.iso) to \(span.last.iso)") { _ in }
    }

    /// Choosing a country outside the dates on screen widens them to everything.
    private func pick(_ new: Area, everywhere: Bool) {
        choose(new)
        if everywhere { period = .all }
    }

    private func openStay() {
        choose(.schengen)
        period = .past180
    }

    private func overview(_ summary: Summary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                filters
                Status(store: store)
                HStack(alignment: .top, spacing: 16) {
                    headline(summary)
                    card { CountryList(summary: summary, allTime: store.allTime, area: area, stay: store.stay, choose: pick,
                                       openStay: openStay) }
                    .frame(width: 310)
                }
                .frame(height: 440)
                if area == .schengen {
                    if let stay = store.stay { card { StayCard(stay: stay, summary: summary, choose: choose) } }
                } else if area != .sea, area != .anywhere {
                    card { RegionList(summary: summary, country: country, area: area, choose: choose) }
                }
                card {
                    if span.count > 800 {
                        YearsView(timeline: store.timeline, span: span, area: area) { period = .year($0) }
                    } else {
                        CalendarView(timeline: store.timeline, span: span, area: area, selected: $selected)
                    }
                }
            }
            .padding(24)
        }
    }

    private var filters: some View {
        HStack(spacing: 12) {
            Picker("Country", selection: Binding(get: { country }, set: { choose(Area($0)) })) {
                Text("\(flag(Area.anywhereCode)) \(countryName(Area.anywhereCode))").tag(Area.anywhereCode)
                Text("\(flag(Area.schengenCode)) \(countryName(Area.schengenCode))").tag(Area.schengenCode)
                Divider()
                ForEach(countries, id: \.self) { Text("\(flag($0)) \(countryName($0))").tag($0) }
            }
            .fixedSize()
            Picker("Dates", selection: $period) {
                Text(Period.past365.label).tag(Period.past365)
                Text(Period.past180.label).tag(Period.past180)
                Text(Period.all.label).tag(Period.all)
                Divider()
                ForEach(years, id: \.self) { Text(Period.year($0).label).tag(Period.year($0)) }
                Divider()
                ForEach(taxYears, id: \.self) { Text(Period.taxYear($0).label).tag(Period.taxYear($0)) }
                Divider()
                ForEach(years.prefix(6), id: \.self) { Text(Period.usTaxYear($0).label).tag(Period.usTaxYear($0)) }
                Divider()
                Text(Period.custom.label).tag(Period.custom)
            }
            .fixedSize()
            if period == .custom {
                DatePicker("From", selection: $from, displayedComponents: .date).fixedSize()
                DatePicker("To", selection: $to, displayedComponents: .date).fixedSize()
            }
            Spacer()
            Picker("Fill gaps up to", selection: $store.maxGap) {
                ForEach([0, 3, 7, 14, 30, 60], id: \.self) { Text($0 == 0 ? "Never" : "\($0) days").tag($0) }
            }
            .fixedSize()
            .help("When you took no photos for a while but were in the same country before and after, count the days between as likely.")
        }
    }

    private var years: [Int] {
        let last = store.timeline.today.parts.year
        let first = max(1990, min(store.timeline.firstDay?.parts.year ?? last, last))
        return Array((first...last).reversed())
    }

    private var taxYears: [Int] {
        let current = store.timeline.today < Day(store.timeline.today.parts.year, 4, 6)
            ? store.timeline.today.parts.year - 1 : store.timeline.today.parts.year
        return Array(((current - 5)...current).reversed())
    }

    private func headline(_ s: Summary) -> some View {
        let t = s.tally(area)
        // Days somewhere in the zone could have been in this country, so they are no answer here.
        let unclear = area.isInSchengen && area != .schengen ? s.vague[.schengen] ?? 0 : 0
        return card {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(area.daysIn).font(.headline)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(t.total.formatted()).font(.system(size: 60, weight: .semibold))
                        Text("of \(s.span.count.formatted())").font(.title3).foregroundStyle(Color.ink2)
                    }
                    Text("\(s.span.first.medium) to \(s.span.last.medium). Any part of a day counts.")
                        .foregroundStyle(Color.ink2)
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 8) {
                    row(t.confirmed, "shown by photos or set by you")
                    row(t.likely, area == .anywhere ? "likely: no photos, but the same place before and after"
                        : "likely: no photos, but you were there before and after")
                    row(t.midnights, (area == .anywhere ? "midnights with a known place" : "midnights there") + (s.unknownMidnights > 0 ? " (\(s.unknownMidnights) unknown)" : ""))
                    row(s.unknown.count + unclear, "days with no answer, not counted above")
                }
                Button("See Photos by Day", systemImage: "photo.on.rectangle") { showingPhotos = true }
                if let next = s.suspicious.first {
                    Button("Check \(plural(s.suspicious.count, "day")) with impossible travel") { selected = next }
                }
                Spacer(minLength: 0)
                Text("\(store.sightings.count.formatted()) of \(store.examined.formatted()) photos have a location.")
                    .font(.caption).foregroundStyle(Color.ink2)
                if store.ignoredCount > 0 {
                    Button("Restore \(plural(store.ignoredCount, "ignored photo"))") { store.restoreIgnored() }
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
    }

    private func row(_ n: Int, _ label: String) -> some View {
        GridRow {
            Text(n.formatted()).font(.title3.weight(.semibold)).monospacedDigit().gridColumnAlignment(.trailing)
            Text(label).foregroundStyle(Color.ink2)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.hairline))
    }

    private var goToPopover: some View {
        VStack(spacing: 12) {
            DatePicker("Date", selection: $goTo, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
            Button("Show This Day") {
                let day = Day(goTo, in: .current)
                if day < span.first || day > span.last { period = .year(day.parts.year) }
                selected = day
                goingTo = false
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }
}

/// Progress and notices. Its own view, so a tick of the progress bar redraws nothing else.
private struct Status: View {
    let store: Store

    var body: some View {
        // Left out of the App Store pictures.
        if store.isDemo, !CommandLine.arguments.contains("--clean") {
            Label("Sample data. These trips are invented.", systemImage: "info.circle").foregroundStyle(Color.ink2)
        }
        if store.isLookingUp {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(store.cellsDone), total: Double(max(store.cellsTotal, 1)))
                Text("Looking up places, the past year first: \(store.cellsDone.formatted()) of \(store.cellsTotal.formatted()). Counts will change until this finishes.")
                    .font(.callout).foregroundStyle(Color.ink2)
            }
        }
        if let notice = store.notice {
            Label(notice, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(Color.ink2)
        }
        if store.photosStalled {
            Label("Photos has stopped answering, so pictures may be missing. Your day counts aren't affected. Quit AOK-DaysThere and open it again.",
                  systemImage: "exclamationmark.circle").font(.callout)
        }
        if store.limitedAccess {
            Label("You shared only some photos with this app, so days will be missing. Allow full access in System Settings, Privacy & Security, Photos.",
                  systemImage: "exclamationmark.circle").font(.callout)
        }
    }
}

struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = "" }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct Welcome: View {
    let start: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Find out where you were").font(.largeTitle.weight(.semibold))
            Text("Your photos record when and where they were taken. This app reads that from your Photos library and works out which country you were in each day.")
            Label("Your photos stay on this Mac. The app never changes or uploads them.", systemImage: "lock")
            Label("To name each place, it sends rounded coordinates, without dates or photos, to Apple Maps.", systemImage: "map")
            Button("Scan My Photos", action: start)
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            Text("macOS will ask for access to Photos. Choose full access, or days will be missing.")
                .font(.callout).foregroundStyle(Color.ink2)
        }
        .font(.title3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520, alignment: .leading)
    }
}

private struct Denied: View {
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("No access to Photos", systemImage: "photo.badge.exclamationmark")
        } description: {
            Text("Turn on AOK-DaysThere in System Settings, Privacy & Security, Photos. Then try again.")
        } actions: {
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
            }
            Button("Try Again", action: retry)
        }
    }
}
