// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AppConfigKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "AppConfigKit", targets: ["AppConfigKit"])],
    targets: [
        .target(
            name: "AppConfigKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "AppConfigKitTests", dependencies: ["AppConfigKit"]),
    ]
)
