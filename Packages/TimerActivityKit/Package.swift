// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TimerActivityKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "TimerActivityKit", targets: ["TimerActivityKit"])],
    targets: [
        .target(
            name: "TimerActivityKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "TimerActivityKitTests", dependencies: ["TimerActivityKit"]),
    ]
)
