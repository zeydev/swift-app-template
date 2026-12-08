// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SharedStore",
    platforms: [.iOS(.v17)],
    products: [.library(name: "SharedStore", targets: ["SharedStore"])],
    targets: [
        .target(
            name: "SharedStore",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "SharedStoreTests", dependencies: ["SharedStore"]),
    ]
)
