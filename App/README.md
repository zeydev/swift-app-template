# App

A minimal app target that wires the template packages together: a launch intro, then three tabs. The Profile tab signs in, signs out, and deletes the account.

## Create the Xcode project

1. In Xcode, choose File > New > Project > iOS App. Use SwiftUI, name it, and save it in this repo root. Set the deployment target to iOS 17.
2. Delete the generated `ContentView.swift` and `<Name>App.swift`. Drag `App/TemplateApp.swift` into the target.
3. Choose File > Add Package Dependencies > Add Local, and add each folder under `Packages/`: `DesignKit`, `AccountKit`, `DataKit`, `BillingKit`, `TelemetryKit` (plus `NotifyKit`, `UXKit`, and `TimerActivityKit` with the `Widget/` extension when you use them). Link each library to the app target.
4. Copy `Config.example.xcconfig` to `App/Config.xcconfig`, fill it in, and add `Config.xcconfig` to `.gitignore`. In the project's Info tab, set Configurations > Debug and Release to `Config`.
5. Copy the keys from `Info.example.plist` into the target's Info (or point Build Settings > Info.plist File at a copy of it). The `$(KEY)` values resolve from the xcconfig at build time.
6. Add the Sign in with Apple capability. Set the launch screen image to the logo at 140pt, the same as `LaunchIntro`'s `nativeSize`.
7. Build and run.

Release builds stop at launch if `REVENUECAT_API_KEY` starts with `test_`.
