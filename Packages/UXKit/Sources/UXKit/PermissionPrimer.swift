import AVFoundation
import Photos
import SwiftUI
import UserNotifications
import DesignKit

/// One system permission the app can ask for, with default primer copy.
public enum PermissionKind: String, CaseIterable, Sendable {
    case camera
    case photos
    case notifications

    public var title: String {
        switch self {
        case .camera: return "Use the camera"
        case .photos: return "Use your photos"
        case .notifications: return "Send notifications"
        }
    }

    public var message: String {
        switch self {
        case .camera:
            return "Take a photo without leaving the app. The camera is on only while you use it."
        case .photos:
            return "Choose photos from your library. You can share selected photos only."
        case .notifications:
            return "Get a reminder when it matters. You can change this later in Settings."
        }
    }

    /// SF Symbol shown by the primer.
    public var systemImage: String {
        switch self {
        case .camera: return "camera"
        case .photos: return "photo.on.rectangle"
        case .notifications: return "bell"
        }
    }
}

/// The OS answer, collapsed to the four states a primer needs to act on.
/// Photos can return `.limited`; nothing else does.
public enum PermissionAuthorization: Sendable, Equatable {
    case notDetermined
    case authorized
    case limited
    case denied
}

/// Reads and requests the system permission. No prompt is shown unless the OS
/// has not answered yet, so `request` on a known answer only re-reads the status.
public enum PermissionCenter {
    public static func status(for kind: PermissionKind) async -> PermissionAuthorization {
        switch kind {
        case .camera:
            return map(AVCaptureDevice.authorizationStatus(for: .video))
        case .photos:
            return map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        case .notifications:
            return await notificationStatus()
        }
    }

    public static func request(_ kind: PermissionKind) async -> PermissionAuthorization {
        switch kind {
        case .camera:
            // The completion handler runs off the main thread. Re-read the status
            // afterwards rather than trusting the Bool, so `request` and `status`
            // always report the same value.
            _ = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .photos:
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        case .notifications:
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        }
        return await status(for: kind)
    }

    private static func notificationStatus() async -> PermissionAuthorization {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .denied
        // Denied is the fail-closed answer: do not let the app rely on a status
        // this version does not understand.
        @unknown default: return .denied
        }
    }

    private static func map(_ status: AVAuthorizationStatus) -> PermissionAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    private static func map(_ status: PHAuthorizationStatus) -> PermissionAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }
}

/// Shown before the one-time system prompt. "Not now" reports nil and never calls
/// the system prompt, so the user can still say yes later.
public struct PermissionPrimer: View {
    private let kind: PermissionKind
    private let title: String
    private let message: String
    private let onResult: (PermissionAuthorization?) -> Void   // nil = declined in the primer

    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .largeTitle) private var badge: CGFloat = 92
    @State private var busy = false
    @State private var denied = false

    public init(kind: PermissionKind, title: String? = nil, message: String? = nil,
                onResult: @escaping (PermissionAuthorization?) -> Void) {
        self.kind = kind
        self.title = title ?? kind.title
        self.message = message ?? kind.message
        self.onResult = onResult
    }

    public var body: some View {
        // A scroll view, not a fixed stack: at the largest Dynamic Type sizes the
        // copy and both buttons need more room than one screen has.
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: badge * 0.42))
                    .foregroundStyle(theme.accent)
                    .frame(width: badge, height: badge)
                    .background(theme.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(theme.display(size: 30))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(theme.body(size: 16))
                    .foregroundStyle(theme.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button("Enable") { Task { @MainActor in await enable() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(busy)
                    Button("Not now") { onResult(nil) }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(busy)
                    if denied {
                        Text("You can allow this later in Settings.")
                            .font(theme.body(size: 14))
                            .foregroundStyle(theme.textMuted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background)
    }

    @MainActor
    private func enable() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let result = await PermissionCenter.request(kind)
        denied = result == .denied
        onResult(result)
    }
}
