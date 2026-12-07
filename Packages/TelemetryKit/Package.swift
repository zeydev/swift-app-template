// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TelemetryKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "TelemetryKit", targets: ["TelemetryKit"])],
    dependencies: [
        // VERIFY: Context7 docs reference a posthog-ios 4.x API; pin the current major when first built.
        .package(url: "https://github.com/PostHog/posthog-ios.git", "3.0.0"..<"5.0.0"),
    ],
    targets: [
        .target(
            name: "TelemetryKit",
            dependencies: [.product(name: "PostHog", package: "posthog-ios")],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
    ]
)
