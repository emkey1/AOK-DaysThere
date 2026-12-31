import AppKit
import Core
import Foundation
import Observation
import Photos

@MainActor @Observable
final class Store {
    enum Phase: Equatable {
        case welcome, denied, reading, ready
    }

    /// Everything kept on disk. No photos, only looked-up places and the user's corrections.
    private struct Saved: Codable {
        var places: [String: Place] = [:]
        var corrections: [String: Correction] = [:]
        var ignored: Set<String> = []
        var maxGap = 14
    }

    private(set) var phase = Phase.welcome
    private(set) var timeline = Timeline(sightings: [], places: [:], today: Day(.now, in: .current))
    /// Every day from the first located photo to today.
    private(set) var allTime = Summary(Timeline(sightings: [], places: [:], today: Day(.now, in: .current)),
                                       span: DaySpan(Day(.now, in: .current), Day(.now, in: .current)))
    private(set) var sightings: [Sighting] = []
    private(set) var examined = 0
    private(set) var limitedAccess = false
    private(set) var cellsTotal = 0
    private(set) var cellsDone = 0
    private(set) var notice: String?
    /// Set when Photos has stopped answering requests for pictures.
    var photosStalled = false
    let isDemo: Bool
    /// Days used of the Schengen limit, as of today.
    private(set) var stay: StayLimit?
    let viewer = ViewerModel()
    let copier = Copier()

    private var saved = Saved()
    private var places: [Cell: Place] = [:]
    private var scan: Task<Void, Never>?
    @ObservationIgnored private var library = PhotoReader.Result()
    @ObservationIgnored private var watcher: LibraryWatcher?
    @ObservationIgnored private var libraryChanged = false
    @ObservationIgnored private var refresh: Task<Void, Never>?
    private var generation = 0
    @ObservationIgnored private var lastSummary: (timeline: Timeline, summary: Summary)?

    @ObservationIgnored private var lastPhotos: (timeline: Timeline, area: Area, span: DaySpan, days: [PhotoDay])?

    func photos(in area: Area, span: DaySpan) -> [PhotoDay] {
        if let l = lastPhotos, l.timeline === timeline, l.area == area, l.span == span { return l.days }
        let days = timeline.photos(in: area, span: span)
        lastPhotos = (timeline, area, span, days)
        return days
    }

    /// The photo whose surroundings are being shown.
    var spot: Sighting?
    /// The photo last clicked, which Command-C copies.
    var chosen: String?
    @ObservationIgnored private var lastNearby: (timeline: Timeline, spot: Sighting, nearby: Nearby)?

    func nearby(_ spot: Sighting) -> Nearby {
        if let l = lastNearby, l.timeline === timeline, l.spot == spot { return l.nearby }
        let new = timeline.nearby(spot, reach: NearbyWindow.inMetres(NearbyWindow.distances.last!) / 1000)
        lastNearby = (timeline, spot, new)
        return new
    }

    /// Counts for the dates on screen, worked out again only when the dates or the days change.
    func summary(for span: DaySpan) -> Summary {
        if span == allTime.span { return allTime }
        if let last = lastSummary, last.timeline === timeline, last.summary.span == span { return last.summary }
        let new = Summary(timeline, span: span)
        lastSummary = (timeline, new)
        return new
    }

    var isLookingUp: Bool { cellsDone < cellsTotal }
    var ignoredCount: Int { saved.ignored.count }
    var maxGap: Int {
        get { saved.maxGap }
        set { saved.maxGap = newValue; save(); Task { await rebuild() } }
    }

    init(demo: Bool = false) {
        isDemo = demo
        if demo {
            (sightings, places) = Demo.make()
            examined = sightings.count + 212
            phase = .ready
            timeline = Timeline(sightings: sightings, places: places, today: Day(.now, in: .current))
            allTime = Summary(timeline, span: DaySpan(timeline.firstDay!, timeline.today))
            stay = StayLimit(timeline, asOf: timeline.today)
            return
        }
        load()
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        // Scanning sends coordinates to Apple Maps, so the first one waits for a click.
        if status == .authorized || status == .limited, !saved.places.isEmpty { startScan() }
    }

    // MARK: Scanning

    func startScan() {
        guard !isDemo else { return }
        scan?.cancel()
        scan = Task { await runScan() }
    }

    private func runScan() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { phase = .denied; return }
        limitedAccess = status == .limited
        notice = nil
        phase = .reading

        if watcher == nil { watcher = LibraryWatcher { [weak self] in self?.checkForNewPhotos() } }
        let result = await PhotoReader.read()
        guard !Task.isCancelled else { return }
        take(result)
        await rebuild()
        phase = .ready
        await lookUpPlaces()
    }

    private func take(_ result: PhotoReader.Result) {
        library = result
        PhotoLoader.assets.replace(with: result.assets)
        photosStalled = false
        sightings = result.sightings
        examined = result.examined.count
    }

    /// Reads what changed behind the window, and touches the counts only if a date or a
    /// location is different. A sync reports many changes, so they are taken together.
    func checkForNewPhotos() {
        libraryChanged = true
        guard refresh == nil else { return }
        refresh = Task {
            while libraryChanged, phase == .ready || phase == .reading {
                try? await Task.sleep(for: .seconds(3))
                guard phase == .ready else { continue }
                libraryChanged = false
                let new = await PhotoReader.update(library)
                // A scan started meanwhile reads everything itself.
                guard phase == .ready else { continue }
                var same = timeline.today == Day(.now, in: .current)
                if let new {
                    same = same && Set(new.sightings) == Set(sightings)
                    take(new)
                }
                if same { continue }
                scan?.cancel()
                scan = Task {
                    await rebuild()
                    await lookUpPlaces()
                }
            }
            refresh = nil
        }
    }

    /// The past year first, then one place from each part of the world so every country turns
    /// up early, then the rest. Places saved without a state or county are redone last.
    private func lookUpPlaces() async {
        var newest: [Cell: Sighting] = [:]
        for s in sightings where newest[s.cell].map({ $0.date < s.date }) ?? true { newest[s.cell] = s }
        let recent = Date.now.addingTimeInterval(-370 * 86400)
        var seen: Set<[Int]> = []
        func rank(_ cell: Cell, _ s: Sighting) -> Int {
            if places[cell] != nil { return 3 }
            if s.date > recent { return 0 }
            return seen.insert([Int(s.latitude.rounded()), Int(s.longitude.rounded())]).inserted ? 1 : 2
        }
        let todo = newest.filter { places[$0.key]?.isCurrent != true }
            .sorted { $0.value.date > $1.value.date }
            .map { (key: $0.key, value: $0.value, rank: rank($0.key, $0.value)) }
            .sorted { ($0.rank, $1.value.date) < ($1.rank, $0.value.date) }
        cellsTotal = newest.count
        cellsDone = newest.count - todo.count

        var lastRebuild = Date.now
        var failures = 0
        var index = 0
        while index < todo.count {
            if Task.isCancelled { return }
            let (cell, sighting) = (todo[index].key, todo[index].value)
            do {
                let place = try await Geocoder.place(for: cell, nearby: sighting)
                places[cell] = place
                saved.places[cell.key] = place
                index += 1
                cellsDone += 1
                failures = 0
                notice = nil
            } catch Geocoder.Failure.throttled(let seconds) {
                save()
                await rebuild()
                notice = "Apple Maps limits how fast places can be looked up. Continuing shortly."
                try? await Task.sleep(for: .seconds(seconds))
            } catch {
                failures += 1
                if failures >= 5 {
                    notice = "Couldn't reach Apple Maps. Check your connection, then click Rescan."
                    break
                }
                try? await Task.sleep(for: .seconds(3))
            }
            // Often at first, while the past year is filling in, then seldom.
            if Date.now.timeIntervalSince(lastRebuild) > (index < todo.count && todo[index].rank < 2 ? 4 : 20) {
                save()
                await rebuild()
                lastRebuild = .now
            }
        }
        save()
        await rebuild()
    }

    private func rebuild() async {
        generation += 1
        let mine = generation
        let (s, p, c, ignored, gap) = (sightings, places, corrections, saved.ignored, saved.maxGap)
        let today = Day(.now, in: .current)
        let (new, all, limit) = await Task.detached(priority: .userInitiated) {
            let t = Timeline(sightings: s.filter { !ignored.contains($0.id) }, places: p,
                             corrections: c, maxGap: gap, today: today)
            return (t, Summary(t, span: DaySpan(min(t.firstDay ?? today, today), today)),
                    StayLimit(t, asOf: today))
        }.value
        if mine == generation { (timeline, allTime, stay) = (new, all, limit) }
    }

    // MARK: Corrections

    private var corrections: [Day: Correction] {
        var out: [Day: Correction] = [:]
        for (key, value) in saved.corrections {
            if let n = Int(key) { out[Day(number: n)] = value }
        }
        return out
    }

    func correct(_ day: Day, _ correction: Correction?) {
        saved.corrections[String(day.number)] = correction
        save()
        Task { await rebuild() }
    }

    func ignore(_ id: String) {
        saved.ignored.insert(id)
        save()
        Task { await rebuild() }
    }

    func restoreIgnored() {
        saved.ignored = []
        save()
        Task { await rebuild() }
    }

    // MARK: Disk

    private static let file = URL.applicationSupportDirectory
        .appending(path: "AOK-DaysThere/data.json")

    private func load() {
        guard let data = try? Data(contentsOf: Self.file) else { return }
        guard let value = try? JSONDecoder().decode(Saved.self, from: data) else {
            // Never overwrite corrections we failed to read.
            let aside = Self.file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.file, to: aside)
            return
        }
        saved = value
        for (key, place) in value.places {
            if let cell = Cell(key: key) { places[cell] = place }
        }
    }

    private func save() {
        guard !isDemo else { return }
        do {
            try FileManager.default.createDirectory(
                at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.file, options: .atomic)
        } catch {
            notice = "Couldn't save: \(error.localizedDescription)"
        }
    }
}
