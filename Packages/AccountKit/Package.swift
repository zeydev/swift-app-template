// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "AccountKit",
  platforms: [.iOS(.v17)],
  products: [.library(name: "AccountKit", targets: ["AccountKit"])],
  dependencies: [
    // VERIFY: pinned to the v2 API (authStateChanges, signInWithIdToken, resetPasswordForEmail).
    // supabase-swift v3 renames these; see README "Requested contract changes".
    .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.5.0"),
  ],
  targets: [
    .target(
      name: "AccountKit",
      dependencies: [.product(name: "Supabase", package: "supabase-swift")],
      swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
    ),
    .testTarget(name: "AccountKitTests", dependencies: ["AccountKit"]),
  ]
)
