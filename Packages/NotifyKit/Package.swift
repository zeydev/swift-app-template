// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NotifyKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "NotifyKit", targets: ["NotifyKit"])],
    targets: [
        .target(
            name: "NotifyKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "NotifyKitTests",
            dependencies: ["NotifyKit"]
        ),
    ]
)
