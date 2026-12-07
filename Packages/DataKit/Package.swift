// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "DataKit",
  platforms: [.iOS(.v17)],
  products: [.library(name: "DataKit", targets: ["DataKit"])],
  dependencies: [
    // Pinned to the same major as AccountKit (v2). Move both to v3 together.
    .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.5.0"),
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
  ],
  targets: [
    .target(
      name: "DataKit",
      dependencies: [
        .product(name: "Supabase", package: "supabase-swift"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
    ),
    .testTarget(
      name: "DataKitTests",
      dependencies: ["DataKit", .product(name: "Supabase", package: "supabase-swift")]
    ),
  ]
)
