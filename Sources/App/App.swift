import AppKit
import SwiftUI

@main
struct WhereWasIApp: App {
    @State private var store = Store(demo: CommandLine.arguments.contains("--demo"))

    var body: some Scene {
        Window("AOK-DaysThere", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 860, minHeight: 620)
                .overlay(alignment: .bottom) { CopyStatus(copier: store.copier) }
                .task { await snapshotIfAsked() }
        }
        .defaultSize(width: 1160, height: 960)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Rescan Photos") { store.startScan() }
                    .keyboardShortcut("r").disabled(store.isDemo || store.phase != .ready)
            }
        }

        Window("Photo", id: "viewer") { ViewerWindow(store: store) }
            .defaultSize(width: 1100, height: 820)
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)

        Window("Photos Taken Here", id: "nearby") { NearbyWindow(store: store) }
            .defaultSize(width: 900, height: 760)
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
    }

    /// `--demo --snapshot=out.png` draws the window with sample data to a file and quits.
    private func snapshotIfAsked() async {
        let args = CommandLine.arguments
        let flag = "--snapshot="
        guard store.isDemo, let path = args.first(where: { $0.hasPrefix(flag) })?.dropFirst(flag.count)
        else { return }
        NSApp.appearance = NSAppearance(named: args.contains("--dark") ? .darkAqua : .aqua)
        if args.contains("--tall") { NSApp.windows.first(where: \.isVisible)?.setContentSize(NSSize(width: 1160, height: 1500)) }
        try? await Task.sleep(for: .seconds(2))
        guard let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: String(path)))
        exit(0)
    }
}
