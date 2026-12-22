import AppKit
import AVKit
import Core
import Observation
import SwiftUI

/// The open photo and the ones either side of it.
@MainActor @Observable
final class ViewerModel {
    private(set) var photos: [Sighting] = []
    private(set) var index = 0

    var current: Sighting? { photos.indices.contains(index) ? photos[index] : nil }
    var hasNext: Bool { index + 1 < photos.count }
    var hasPrevious: Bool { index > 0 }

    func show(_ photo: Sighting, in list: [Sighting]) {
        photos = list
        index = list.firstIndex { $0.id == photo.id } ?? 0
    }
    func step(_ n: Int) { if photos.indices.contains(index + n) { index += n } }
}

struct ViewerWindow: View {
    let store: Store
    private var model: ViewerModel { store.viewer }
    private var copier: Copier { store.copier }
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let photo = model.current {
                FullPhoto(photo: photo).id(photo.id)
            } else {
                ContentUnavailableView("No photo open", systemImage: "photo",
                                       description: Text("Double-click a photo in the main window."))
            }
        }
        .overlay(alignment: .top) { CopyStatus(copier: copier) }
        .frame(minWidth: 480, minHeight: 360)
        .navigationTitle(model.current?.caption ?? "Photo")
        .toolbar {
            Button("Previous", systemImage: "chevron.left") { model.step(-1) }
                .keyboardShortcut(.leftArrow, modifiers: []).disabled(!model.hasPrevious)
            Button("Next", systemImage: "chevron.right") { model.step(1) }
                .keyboardShortcut(.rightArrow, modifiers: []).disabled(!model.hasNext)
            Button("Photos Taken Here", systemImage: "mappin.and.ellipse") {
                store.spot = model.current
                openWindow(id: "nearby")
            }
            .disabled(model.current == nil)
            .help("Show every photo taken at this spot, on any date")
            Button("Copy", systemImage: "doc.on.doc") { if let id = model.current?.id { copier.copy(id) } }
                .keyboardShortcut("c").disabled(model.current == nil)
                .help("Copy the photo, to paste into Finder, Mail or another app")
        }
        .background {
            Button("Close") { dismissWindow(id: "viewer") }.keyboardShortcut(.cancelAction).hidden()
        }
    }
}

private struct FullPhoto: View {
    let photo: Sighting
    @State private var image: NSImage?
    @State private var player: AVPlayer?
    @State private var inCloud = false
    @State private var isVideo = false
    @State private var loading = true
    @State private var downloading = false
    @State private var progress = 0.0
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let player {
                PlayerView(player: player)
            } else if let image {
                ZoomView(image: image)
            } else if loading {
                ProgressView().controlSize(.large).colorScheme(.dark)
            } else {
                Text("There is no copy of this on your Mac.").foregroundStyle(.white)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if inCloud || failed { footer } }
        .task { await load(download: false) }
        .onDisappear { player?.pause() }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if downloading {
                ProgressView(value: progress).frame(width: 160)
                Text("Downloading from iCloud…")
            } else {
                Text(failed ? "The original couldn't be downloaded from iCloud."
                     : isVideo ? "This video is in iCloud. Only a still is on this Mac."
                     : "This is the smaller copy on this Mac. The original is in iCloud.")
                Button(failed ? "Try Again" : "Download Original") { Task { await load(download: true) } }
            }
            Spacer()
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.surface)
    }

    private func load(download: Bool) async {
        failed = false
        downloading = download
        defer { loading = false; downloading = false }
        let report: @Sendable (Double) -> Void = { value in Task { @MainActor in progress = value } }

        isVideo = PhotoLoader.isVideo(photo.id)
        if isVideo, let clip = await PhotoLoader.video(photo.id, download: download, progress: report) {
            guard !Task.isCancelled else { return }
            player = AVPlayer(playerItem: clip.item)
            inCloud = false
            return
        }
        var cloud = isVideo
        for await loaded in PhotoLoader.fullSize(photo.id, download: download && !isVideo, progress: report) {
            image = loaded.image
            if !isVideo { cloud = loaded.originalInCloud }
        }
        guard !Task.isCancelled else { return }
        inCloud = cloud || image == nil
        failed = download && inCloud
    }
}

private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

/// Fits the picture to the window. Pinch to zoom, or double-click to switch to actual size.
private struct ZoomView: NSViewRepresentable {
    let image: NSImage
    func makeNSView(context: Context) -> ZoomScrollView { ZoomScrollView() }
    func updateNSView(_ view: ZoomScrollView, context: Context) { view.show(image) }
}

private final class ZoomScrollView: NSScrollView {
    private let picture = NSImageView()
    private var fit: CGFloat = 1
    private var lastSize = NSSize.zero

    init() {
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = picture
        picture.imageScaling = .scaleAxesIndependently
        drawsBackground = false
        contentView.drawsBackground = false
        allowsMagnification = true
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        let click = NSClickGestureRecognizer(target: self, action: #selector(toggleZoom))
        click.numberOfClicksRequired = 2
        addGestureRecognizer(click)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: NSImage) {
        guard picture.image !== image else { return }
        picture.image = image
        // Pixels, not points, so "actual size" means one photo pixel per point.
        let rep = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        let pixels = NSSize(width: rep?.pixelsWide ?? 0, height: rep?.pixelsHigh ?? 0)
        picture.setFrameSize(pixels.width > 0 && pixels.height > 0 ? pixels : image.size)
        lastSize = .zero
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let box = picture.frame.size
        guard bounds.size != lastSize, box.width > 0, box.height > 0, bounds.width > 0 else { return }
        let wasFitted = lastSize == .zero || abs(magnification - fit) < 0.001
        lastSize = bounds.size
        fit = min(bounds.width / box.width, bounds.height / box.height)
        minMagnification = min(fit, 1)
        maxMagnification = max(fit * 8, 4)
        if wasFitted { magnification = fit }
    }

    @objc private func toggleZoom(_ click: NSClickGestureRecognizer) {
        let target = abs(magnification - fit) < 0.001 ? max(1, fit * 2) : fit
        animator().setMagnification(target, centeredAt: click.location(in: picture))
    }
}

/// Keeps a picture smaller than the window in the middle rather than the corner.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let box = documentView?.frame else { return r }
        if r.width > box.width { r.origin.x = (box.width - r.width) / 2 }
        if r.height > box.height { r.origin.y = (box.height - r.height) / 2 }
        return r
    }
}
