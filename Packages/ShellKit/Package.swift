// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ShellKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "ShellKit", targets: ["ShellKit"])],
    targets: [
        .target(
            name: "ShellKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "ShellKitTests", dependencies: ["ShellKit"]),
    ]
)
