// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WhereWasI",
    platforms: [.macOS(.v26)],
    // What the Xcode project, which makes the signed builds, links.
    products: [.library(name: "Core", targets: ["Core"])],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "WhereWasI", dependencies: ["Core"], path: "Sources/App"),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
