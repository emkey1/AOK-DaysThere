import AppKit
import Core
import Photos

enum PhotoReader {
    struct Result: Sendable {
        var sightings: [Sighting] = []
        var examined = 0
        /// The library's own objects, kept so that showing a photo needs no further lookup.
        var assets: [String: PHAsset] = [:]
    }

    /// Reads dates and locations only. Shared albums, synced albums and screenshots are
    /// left out, because they say nothing reliable about where the library's owner was.
    static func read() async -> Result {
        await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.includeAssetSourceTypes = .typeUserLibrary
            var result = Result()
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
                if asset.mediaSubtypes.contains(.photoScreenshot) { return }
                result.examined += 1
                guard let date = asset.creationDate, let l = asset.location, case let c = l.coordinate,
                      abs(c.latitude) <= 90, abs(c.longitude) <= 180,
                      !(c.latitude == 0 && c.longitude == 0) else { return }
                // Photos uses 1 January 2001 when it doesn't know when the position was taken.
                let known = l.timestamp.timeIntervalSinceReferenceDate > 366 * 86400
                result.assets[asset.localIdentifier] = asset
                result.sightings.append(Sighting(
                    id: asset.localIdentifier, date: date, latitude: c.latitude, longitude: c.longitude,
                    fixDate: known ? l.timestamp : nil,
                    accuracy: l.horizontalAccuracy > 0 ? l.horizontalAccuracy : nil))
            }
            return result
        }.value
    }
}
