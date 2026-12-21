// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WhereWasI",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "WhereWasI", dependencies: ["Core"], path: "Sources/App"),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
