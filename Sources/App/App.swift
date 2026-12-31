import SwiftUI

@main
struct WhereWasIApp: App {
    @State private var store = Store(demo: CommandLine.arguments.contains("--demo"))

    var body: some Scene {
        Window("AOK-DaysThere", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 860, minHeight: 620)
                .overlay(alignment: .bottom) { CopyStatus(copier: store.copier) }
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
}
