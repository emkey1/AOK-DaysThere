import Core
import SwiftUI

/// Every photo from one place, grouped by day, beside the list of countries.
struct PhotosView: View {
    let store: Store
    let summary: Summary
    let area: Area
    let span: DaySpan
    @Binding var selected: Day?
    let choose: (Area, Bool) -> Void
    let openStay: () -> Void
    @State private var size = 130.0

    var body: some View {
        let days = store.photos(in: area, span: span)
        let total = days.reduce(0) { $0 + $1.photos.count }
        HStack(spacing: 0) {
            CountryList(summary: summary, allTime: store.allTime, area: area, stay: store.stay, choose: choose, openStay: openStay)
                .padding(20)
                .frame(width: 300)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(area.photosIn).font(.title2.weight(.semibold))
                        Text("\(plural(total, "photo")) on \(plural(days.count, "day")), \(span.first.medium) to \(span.last.medium)")
                            .foregroundStyle(Color.ink2)
                    }
                    Spacer()
                    if area.state != nil {
                        Button("Show All of \(inCountry(area.country))") { choose(Area(area.country), false) }
                    }
                    Slider(value: $size, in: 80...260) { Text("Size") }
                        .labelsHidden().frame(width: 110).help("Thumbnail size")
                }
                .padding(20)
                Divider()
                if days.isEmpty {
                    ContentUnavailableView("No photos here in these dates", systemImage: "photo",
                                           description: Text("Try All photos in the Dates menu."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PhotoDayList(days: days, size: size, store: store, showsFlags: area == .anywhere || area == .schengen) {
                        selected = $0
                    }
                    .id(area)   // start from the top for each place
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color.surface)
    }
}

/// Photos under a heading for each day.
struct PhotoDayList: View {
    let days: [PhotoDay]
    let size: Double
    let store: Store
    var showsFlags = false
    /// What clicking a day's heading does, if anything.
    var select: ((Day) -> Void)?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20, pinnedViews: .sectionHeaders) {
                ForEach(days) { group in
                    Section {
                        PhotoGrid(photos: group.photos, size: size, flagged: [], store: store) {
                            // Arrow keys in the viewer run on into the days either side.
                            days.flatMap(\.photos)
                        }
                        .padding(.horizontal, 20)
                    } header: {
                        if let select {
                            Button { select(group.day) } label: { header(group) }
                                .buttonStyle(.plain)
                                .help("Show this day's details")
                        } else {
                            header(group)
                        }
                    }
                }
            }
            .padding(.bottom, 20)
        }
    }

    private func header(_ group: PhotoDay) -> some View {
        let cities = group.cities
        let flags = showsFlags ? group.countries.map(flag).joined(separator: " ") + " " : ""
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(group.day.full).font(.headline)
            Text(flags + cities.prefix(3).joined(separator: ", ") + (cities.count > 3 ? " and \(cities.count - 3) more" : ""))
                .foregroundStyle(Color.ink2).lineLimit(1)
            Spacer()
            Text(plural(group.photos.count, "photo")).font(.callout).monospacedDigit().foregroundStyle(Color.ink2)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(Color.surface)
        .contentShape(Rectangle())
    }
}

/// Thumbnails that open in the viewer on a double-click.
struct PhotoGrid: View {
    let photos: [Sighting]
    let size: Double
    let flagged: Set<String>
    let store: Store
    /// What the arrow keys step through once a photo is open.
    let sequence: () -> [Sighting]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size), spacing: 4)], spacing: 4) {
            ForEach(photos) { photo in
                Thumbnail(sighting: photo, flagged: flagged.contains(photo.id)) {
                    if store.photosStalled != $0 { store.photosStalled = $0 }
                }
                    .overlay {
                        if store.chosen == photo.id {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(.white, lineWidth: 5)
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentFill, lineWidth: 3)
                        }
                    }
                    .onTapGesture(count: 2) { open(photo) }
                    // Alongside the double-click, so choosing a photo doesn't wait to see if one is coming.
                    .simultaneousGesture(TapGesture().onEnded { store.chosen = photo.id })
                    .contextMenu {
                        Button("Open") { open(photo) }
                        Button("Copy") { store.copier.copy(photo.id) }
                        Button("Show Photos Taken Here") {
                            store.spot = photo
                            openWindow(id: "nearby")
                        }
                        Divider()
                        Button("Not Mine, Ignore This Photo") { store.ignore(photo.id) }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Photo, \(photo.caption)")
                    .accessibilityAddTraits(store.chosen == photo.id ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { open(photo) }
            }
        }
    }

    private func open(_ photo: Sighting) {
        store.viewer.show(photo, in: sequence())
        openWindow(id: "viewer")
    }
}

extension View {
    /// Command-C copies the photo that was clicked. `place` is what the window shows: when that
    /// changes, the photo may be out of sight, so nothing is chosen any more.
    func copiesChosenPhoto(_ store: Store, in place: some Equatable) -> some View {
        background {
            Button("Copy Photo") { if let id = store.chosen { store.copier.copy(id) } }
                .keyboardShortcut("c").disabled(store.chosen == nil)
                .opacity(0).accessibilityHidden(true)
        }
        .onChange(of: place) { store.chosen = nil }
    }
}

struct Thumbnail: View {
    let sighting: Sighting
    let flagged: Bool
    /// Told true when Photos doesn't answer, and false when it does.
    let stalled: (Bool) -> Void
    @State private var image: NSImage?

    var body: some View {
        Color.elsewhere
            .aspectRatio(1, contentMode: .fit)
            .overlay { if let image { Image(nsImage: image).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay { if flagged { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.warn, lineWidth: 3) } }
            .overlay(alignment: .bottomTrailing) {
                if sighting.staleHours != nil {
                    Image(systemName: "clock.fill").foregroundStyle(.white, Color.ink2).padding(4)
                }
            }
            .help(sighting.caption + (sighting.staleHours.map {
                ". The phone had no signal and reused this position. It was here this day, and the photo was taken \(Int($0.rounded(.up))) hours later."
            } ?? ""))
            .contentShape(Rectangle())
            .task(id: sighting.id) {
                let alarm = Task {
                    try await Task.sleep(for: .seconds(15))
                    stalled(true)
                }
                defer { alarm.cancel() }
                for await next in PhotoLoader.thumbnail(sighting.id, side: 320) {
                    if image == nil {
                        alarm.cancel()
                        stalled(false)
                    }
                    image = next
                }
            }
    }
}

extension Sighting {
    /// Local date and time, then the place.
    var caption: String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        if let secondsFromGMT, let zone = TimeZone(secondsFromGMT: secondsFromGMT) { style.timeZone = zone }
        var place: [String] = []
        for part in [city, area?.county, area?.state, area.map { countryName($0.country) }] {
            if let part, !place.contains(part) { place.append(part) }
        }
        return date.formatted(style) + (place.isEmpty ? "" : ", " + place.joined(separator: ", "))
    }
}
