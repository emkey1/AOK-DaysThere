import AppKit
import Core
import Observation
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// Puts a photo or video file on the clipboard, so it pastes into Finder, Mail, Messages and
/// most other apps. Uses the file on this Mac when there is one, otherwise downloads it from
/// iCloud first. An edited photo is copied as edited, as Photos shows it.
@MainActor @Observable
final class Copier {
    enum State: Equatable { case idle, downloading(Double), copied(String), failed(String) }
    private(set) var state = State.idle
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Which copy is current, so an earlier one still downloading can't change what's shown.
    @ObservationIgnored private var current = UUID()

    func copy(_ id: String) {
        work?.cancel()
        state = .idle
        let token = UUID()
        current = token
        work = Task { await run(id, token: token) }
    }

    func cancel() {
        work?.cancel()
        work = nil
        current = UUID()
        state = .idle
    }

    private func run(_ id: String, token: UUID) async {
        let outcome: State
        do {
            let file = try await Self.file(for: id) { [weak self] value in
                Task { @MainActor in
                    guard let self, self.current == token else { return }
                    switch self.state {
                    case .idle, .downloading: self.state = .downloading(value)
                    case .copied, .failed: break
                    }
                }
            }
            guard !Task.isCancelled else { return }
            Self.putOnClipboard(file)
            outcome = .copied(file.lastPathComponent)
        } catch let problem as Problem {
            guard !Task.isCancelled else { return }
            outcome = .failed(problem.message)
        } catch {
            guard !Task.isCancelled else { return }
            outcome = .failed("This couldn't be copied. \(error.localizedDescription)")
        }
        state = outcome
        // Long enough to read; a problem stays up longer than a success.
        if case .failed = outcome { try? await Task.sleep(for: .seconds(8)) } else { try? await Task.sleep(for: .seconds(3)) }
        if current == token, state == outcome { state = .idle }
    }

    private struct Problem: Error { let message: String }

    /// Copies are kept here until the next one, so that pasting later still works.
    private nonisolated static var folder: URL {
        URL.cachesDirectory.appending(path: "AOK-DaysThere/Copies", directoryHint: .isDirectory)
    }

    private nonisolated static func file(for id: String,
                                         progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try? FileManager.default.removeItem(at: folder)
        let dir = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        if id.hasPrefix("demo") {
            let url = dir.appending(path: "Sample.png")
            // The sample picture draws itself, which has to happen on the main thread.
            let png = await MainActor.run { () -> Data? in
                guard let tiff = Demo.picture(id).tiffRepresentation else { return nil }
                return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            }
            guard let png else { throw Problem(message: "The sample picture couldn't be made.") }
            try png.write(to: url)
            return url
        }

        guard let asset = PhotoLoader.assets[id] else {
            throw Problem(message: "This photo is no longer in your Photos library.")
        }
        let resources = PHAssetResource.assetResources(for: asset)
        let wanted: [PHAssetResourceType] = asset.mediaType == .video
            ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        guard let resource = wanted.lazy.compactMap({ type in resources.first { $0.type == type } }).first
        else { throw Problem(message: "Photos has no file for this item.") }

        // An edited photo's file is called FullSizeRender, so name it after the original.
        let original = resources.first { $0.type == .photo || $0.type == .video } ?? resource
        let base = (original.originalFilename as NSString).deletingPathExtension
        let ext = (resource.originalFilename as NSString).pathExtension
        let url = dir.appending(path: ext.isEmpty ? base : "\(base).\(ext)")

        if (try? await write(resource, to: url, download: false, progress: progress)) != nil { return url }
        if Task.isCancelled { throw CancellationError() }
        try? FileManager.default.removeItem(at: url)
        progress(0)
        do {
            try await write(resource, to: url, download: true, progress: progress)
        } catch {
            throw Problem(message: "This isn't on your Mac and couldn't be downloaded from iCloud.")
        }
        return url
    }

    private nonisolated static func write(_ resource: PHAssetResource, to url: URL, download: Bool,
                                          progress: @escaping @Sendable (Double) -> Void) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = download
        if download { options.progressHandler = { progress($0) } }
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
    }

    /// The file itself, for Finder and Mail, and for pictures the image too, for apps that
    /// take a pasted picture but not a file.
    private static func putOnClipboard(_ url: URL) {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
           let data = try? Data(contentsOf: url) {
            item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}

/// Shows that a copy is downloading, has finished or has failed.
struct CopyStatus: View {
    let copier: Copier

    var body: some View {
        Group {
            switch copier.state {
            case .idle:
                EmptyView()
            case .downloading(let value):
                HStack(spacing: 10) {
                    ProgressView(value: value).frame(width: 120)
                    Text("Downloading from iCloud to copy…")
                    Button("Cancel") { copier.cancel() }
                }
                .toast()
            case .copied(let name):
                Label("Copied \(name)", systemImage: "checkmark.circle").toast()
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.circle").toast()
            }
        }
        .animation(.default, value: copier.state)
    }
}

private extension View {
    func toast() -> some View {
        font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
            .padding(16)
            .transition(.opacity)
    }
}
