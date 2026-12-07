// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "UXKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "UXKit", targets: ["UXKit"])],
    dependencies: [
        .package(path: "../DesignKit"),
        .package(path: "../NotifyKit"),
    ],
    targets: [
        .target(
            name: "UXKit",
            dependencies: ["DesignKit", "NotifyKit"],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "UXKitTests", dependencies: ["UXKit"]),
    ]
)
