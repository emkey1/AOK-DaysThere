import AppKit
import Core
import Photos

enum PhotoReader {
    struct Result: Sendable {
        var sightings: [Sighting] = []
        /// Every photo looked at, with a location or not.
        var examined: Set<String> = []
        /// The library's own objects, kept so that showing a photo needs no further lookup.
        var assets: [String: PHAsset] = [:]
        /// Where the library's record of changes stood when this was read.
        var token: PHPersistentChangeToken?

        /// Shared albums, synced albums and screenshots are left out, because they say nothing
        /// reliable about where the library's owner was.
        fileprivate mutating func add(_ asset: PHAsset) {
            if asset.sourceType != .typeUserLibrary || asset.mediaSubtypes.contains(.photoScreenshot) { return }
            examined.insert(asset.localIdentifier)
            guard let date = asset.creationDate, let l = asset.location, case let c = l.coordinate,
                  abs(c.latitude) <= 90, abs(c.longitude) <= 180,
                  !(c.latitude == 0 && c.longitude == 0) else { return }
            // Photos uses 1 January 2001 when it doesn't know when the position was taken.
            let known = l.timestamp.timeIntervalSinceReferenceDate > 366 * 86400
            assets[asset.localIdentifier] = asset
            sightings.append(Sighting(
                id: asset.localIdentifier, date: date, latitude: c.latitude, longitude: c.longitude,
                fixDate: known ? l.timestamp : nil,
                accuracy: l.horizontalAccuracy > 0 ? l.horizontalAccuracy : nil))
        }
    }

    /// Reads dates and locations only.
    static func read() async -> Result {
        await Task.detached(priority: .userInitiated) { readAll() }.value
    }

    /// Reads only what changed since `old`, because a whole library can take many seconds.
    /// Returns nil when no photo changed.
    static func update(_ old: Result) async -> Result? {
        await Task.detached(priority: .utility) {
            let now = PHPhotoLibrary.shared().currentChangeToken
            // Photos forgets old changes in time. Then everything has to be read again.
            guard let token = old.token, let changed = try? changes(since: token), changed.count < 5000
            else { return readAll() }
            if changed.isEmpty { return nil }

            // Deleted and hidden photos are not found again, so they stay out.
            var new = old
            new.token = now
            new.examined.subtract(changed)
            new.sightings.removeAll { changed.contains($0.id) }
            for id in changed { new.assets[id] = nil }
            PHAsset.fetchAssets(withLocalIdentifiers: Array(changed), options: options())
                .enumerateObjects { asset, _, _ in new.add(asset) }
            return new
        }.value
    }

    private static func readAll() -> Result {
        var result = Result()
        result.token = PHPhotoLibrary.shared().currentChangeToken
        PHAsset.fetchAssets(with: options()).enumerateObjects { asset, _, _ in result.add(asset) }
        return result
    }

    private static func options() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = .typeUserLibrary
        return options
    }

    private static func changes(since token: PHPersistentChangeToken) throws -> Set<String> {
        var ids: Set<String> = []
        for change in try PHPhotoLibrary.shared().fetchPersistentChanges(since: token) {
            let details = try change.changeDetails(for: .asset)
            ids.formUnion(details.insertedLocalIdentifiers)
            ids.formUnion(details.updatedLocalIdentifiers)
            ids.formUnion(details.deletedLocalIdentifiers)
        }
        return ids
    }
}

/// Says when there may be something new to read: Photos changed, the app came to the front,
/// or a new day began.
@MainActor
final class LibraryWatcher: NSObject, PHPhotoLibraryChangeObserver {
    private let changed: @MainActor () -> Void

    init(changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        super.init()
        PHPhotoLibrary.shared().register(self)
        for name in [NSApplication.didBecomeActiveNotification, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(notified), name: name, object: nil)
        }
    }

    // Both can be called on any thread.
    nonisolated func photoLibraryDidChange(_ change: PHChange) { Task { @MainActor in changed() } }
    @objc nonisolated private func notified() { Task { @MainActor in changed() } }
}
