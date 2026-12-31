import Core
import SwiftUI

/// Every photo taken around the same spot as one photo, on any date.
struct NearbyWindow: View {
    let store: Store
    @AppStorage("nearbyMetres", store: savedChoices) private var metres = 100.0
    @State private var size = 130.0

    /// Round numbers, closer together where a few metres matter.
    static let distances: [Measurement<UnitLength>] = Locale.current.measurementSystem == .metric
        ? [10, 15, 20, 30, 40, 50, 75, 100, 150, 200, 300, 400, 500, 750].map { .init(value: $0, unit: .meters) }
            + [1, 1.5, 2, 3, 5].map { .init(value: $0, unit: .kilometers) }
        : [30, 50, 75, 100, 150, 200, 300, 400, 500, 750, 1000].map { .init(value: $0, unit: .feet) }
            + [0.25, 0.5, 0.75, 1, 2, 3].map { .init(value: $0, unit: .miles) }
    static func inMetres(_ distance: Measurement<UnitLength>) -> Double { distance.converted(to: .meters).value }

    var body: some View {
        Group {
            if let spot = store.spot {
                results(spot)
            } else {
                ContentUnavailableView("No place chosen", systemImage: "mappin.and.ellipse",
                                       description: Text("Right-click a photo and choose Show Photos Taken Here."))
            }
        }
        .frame(minWidth: 620, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .background(Color.surface)
        .foregroundStyle(Color.ink)
        .overlay(alignment: .bottom) { CopyStatus(copier: store.copier) }
        .copiesChosenPhoto(store, in: store.spot?.id)
    }

    private func results(_ spot: Sighting) -> some View {
        let days = store.nearby(spot).days(within: Self.inMetres(Self.distances[stop]) / 1000)
        let total = days.reduce(0) { $0 + $1.photos.count }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Thumbnail(sighting: spot, flagged: false) { _ in }.frame(width: 64).id(spot.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Photos taken here").font(.title2.weight(.semibold))
                    Text(summary(total, days)).foregroundStyle(Color.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Within \(distance)").monospacedDigit()
                    Slider(value: step, in: 0...Double(Self.distances.count - 1)) { Text("Distance") }
                        .labelsHidden().frame(width: 220)
                        .accessibilityValue(distance)
                        .help("How far from this photo to look. Phones can be off by 50 m or more, especially indoors.")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Picture size")
                    Slider(value: $size, in: 80...260) { Text("Picture size") }
                        .labelsHidden().frame(width: 90)
                }
            }
            .padding(20)
            Divider()
            if total <= 1 {
                ContentUnavailableView("No other photos this close", systemImage: "mappin.and.ellipse",
                                       description: Text("Move the distance slider to the right to look further around."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PhotoDayList(days: days, size: size, store: store).id(spot.id)
            }
        }
    }

    private func summary(_ total: Int, _ days: [PhotoDay]) -> String {
        guard let last = days.first?.day, let first = days.last?.day else { return "None" }
        return "\(plural(total, "photo")) on \(plural(days.count, "day")), "
            + (first == last ? first.medium : "\(first.medium) to \(last.medium)")
    }

    private var distance: String {
        Self.distances[stop].formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }

    /// The stop nearest to the distance last chosen, which may have been in other units.
    private var stop: Int {
        Self.distances.indices.min {
            abs(Self.inMetres(Self.distances[$0]) - metres) < abs(Self.inMetres(Self.distances[$1]) - metres)
        } ?? 0
    }

    /// The slider moves along the list of distances, so each stop feels as big as the last.
    private var step: Binding<Double> {
        Binding {
            Double(stop)
        } set: {
            let new = Self.inMetres(Self.distances[Int($0.rounded())])
            if new != metres { metres = new }
        }
    }
}
