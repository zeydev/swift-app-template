import Foundation
import UIKit

/// Remote notification registration.
///
/// ```swift
/// @main
/// struct App: App {
///     @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
///     ...
/// }
///
/// let permission = await PushRegistrar.shared.register()
/// if permission == .denied { showSettingsHint() }
/// ```
///
/// Call `register()` from a screen or a task, not from `App.init` if you show a
/// primer first: the OS prompt appears the moment it runs.
@MainActor
public final class PushRegistrar {
    public static let shared = PushRegistrar()

    /// Lowercase hex of the APNs device token, nil until the system delivers one.
    /// This changes between installs and is not a stable user id, so send it to
    /// your backend on every registration and do not store it in analytics.
    public private(set) var token: String?

    /// Short, non-secret reason the last attempt failed. Cleared on success.
    public private(set) var lastError: String?

    private init() {}

    /// Asks for notification permission, then asks APNs for a device token when
    /// the OS allows alerts. Denied permission never reaches APNs, so a retry
    /// returns `.denied` and opens no prompt: send the user to Settings instead.
    @discardableResult
    public func register() async -> NotifyPermission {
        let permission = await Notify.requestPermission()
        switch permission {
        case .authorized, .provisional:
            UIApplication.shared.registerForRemoteNotifications()
        case .notDetermined, .denied:
            break
        }
        return permission
    }

    /// Stores the token as lowercase hex. Rewritten on every launch, because iOS
    /// may hand out a new token after a restore or a reinstall.
    public func handleDeviceToken(_ data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        lastError = nil
    }

    /// Keeps a message a human can act on without copying the raw error text,
    /// which can carry a provisioning profile name or a path. Domain and code
    /// are fixed tokens and identify the common cases, for example
    /// `NSCocoaErrorDomain 3010`, a missing `aps-environment` entitlement.
    public func handleFailure(_ error: Error) {
        let failure = error as NSError
        lastError = "APNs registration failed (\(failure.domain) \(failure.code))."
    }
}

/// The two APNs callbacks. An app has one `UIApplicationDelegate`, so if your
/// app already has one, merge these two methods into it instead of adding a
/// second adaptor.
///
/// VERIFY: `UIApplicationDelegate` is main-actor annotated in the iOS 17 SDK, and
/// these callbacks arrive on the main thread. The annotation keeps the
/// `PushRegistrar.shared` access legal without an extra hop.
@MainActor
public final class PushAppDelegate: NSObject, UIApplicationDelegate {
    public func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        // Never log or print the token.
        PushRegistrar.shared.handleDeviceToken(deviceToken)
    }

    public func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        PushRegistrar.shared.handleFailure(error)
    }
}
