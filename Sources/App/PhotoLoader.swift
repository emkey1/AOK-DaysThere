import AppKit
import AVFoundation
import Core
import Photos

/// Fetches pictures from Photos. Uses only what is on this Mac unless told otherwise.
enum PhotoLoader {
    struct Loaded: @unchecked Sendable {
        let image: NSImage
        /// A better version exists, but only in iCloud.
        let originalInCloud: Bool
    }

    private static func asset(_ id: String) async -> PHAsset? {
        // Off the main thread: a grid of these would otherwise make scrolling stutter.
        await Task.detached(priority: .userInitiated) {
            PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        }.value
    }

    static func isVideo(_ id: String) async -> Bool { await asset(id)?.mediaType == .video }

    /// A thumbnail: a blurry version at once, then a sharp one. Always available locally.
    static func thumbnail(_ id: String, side: CGFloat) -> AsyncStream<NSImage> {
        AsyncStream { stream in
            let work = Task {
                if id.hasPrefix("demo") {
                    stream.yield(await Demo.picture(id))
                    stream.finish()
                    return
                }
                // Scrolled past before the lookup finished: don't start the request at all.
                guard let asset = await asset(id), !Task.isCancelled else { stream.finish(); return }
                let options = PHImageRequestOptions()
                options.deliveryMode = .opportunistic
                options.resizeMode = .fast
                PHImageManager.default().requestImage(
                    for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill,
                    options: options
                ) { image, info in
                    if let image { stream.yield(image) }
                    if !(info?[PHImageResultIsDegradedKey] as? Bool ?? false) { stream.finish() }
                }
            }
            stream.onTermination = { _ in work.cancel() }
        }
    }

    /// Yields a small version at once, then the best one on this Mac, or the original from
    /// iCloud when `download` is true.
    static func fullSize(_ id: String, download: Bool,
                         progress: (@Sendable (Double) -> Void)? = nil) -> AsyncStream<Loaded> {
        AsyncStream { stream in
            let work = Task {
                defer { stream.finish() }
                if id.hasPrefix("demo") {
                    stream.yield(Loaded(image: await Demo.picture(id), originalInCloud: false))
                    return
                }
                guard let asset = await asset(id) else { return }
                let quick = await request(asset, side: 320)
                if let quick { stream.yield(Loaded(image: quick, originalInCloud: false)) }
                if let full = await request(asset, side: nil, download: download, progress: progress) {
                    stream.yield(Loaded(image: full, originalInCloud: false))
                    return
                }
                // Photos returns nothing, not something smaller, when asked for more than it
                // has. So work down through the sizes it may have kept.
                for side in [2048.0, 1024, 512] {
                    if Task.isCancelled { return }
                    if let smaller = await request(asset, side: side) {
                        stream.yield(Loaded(image: smaller, originalInCloud: true))
                        return
                    }
                }
                if let quick { stream.yield(Loaded(image: quick, originalInCloud: true)) }
            }
            stream.onTermination = { _ in work.cancel() }
        }
    }

    private static func request(_ asset: PHAsset, side: CGFloat?, download: Bool = false,
                                progress: (@Sendable (Double) -> Void)? = nil) async -> NSImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat   // exactly one callback
        options.resizeMode = side == nil ? .none : .fast
        options.isNetworkAccessAllowed = download
        options.progressHandler = { value, _, _, _ in progress?(value) }
        let size = side.map { CGSize(width: $0, height: $0) } ?? PHImageManagerMaximumSize
        return await withCheckedContinuation { (continuation: CheckedContinuation<Loaded?, Never>) in
            PHImageManager.default().requestImage(
                for: asset, targetSize: size, contentMode: .aspectFit, options: options
            ) { image, _ in
                continuation.resume(returning: image.map { Loaded(image: $0, originalInCloud: false) })
            }
        }?.image
    }

    struct Clip: @unchecked Sendable { let item: AVPlayerItem }

    /// The video itself, or nil when it isn't on this Mac and `download` is false.
    static func video(_ id: String, download: Bool,
                      progress: (@Sendable (Double) -> Void)? = nil) async -> Clip? {
        guard let asset = await asset(id) else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = download
        options.deliveryMode = .automatic
        options.progressHandler = { value, _, _, _ in progress?(value) }
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item.map(Clip.init))
            }
        }
    }
}
