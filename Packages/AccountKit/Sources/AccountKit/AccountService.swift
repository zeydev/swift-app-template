import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Supabase
import UIKit

public struct AccountConfig: Sendable {
  public let supabaseURL: URL
  public let anonKey: String
  public let urlScheme: String
  public init(supabaseURL: URL, anonKey: String, urlScheme: String) {
    self.supabaseURL = supabaseURL
    self.anonKey = anonKey
    self.urlScheme = urlScheme
  }
}

@MainActor @Observable
public final class AccountService {
  public let client: SupabaseClient
  /// True until the first auth event arrives, so a caller can ignore the initial
  /// nil `userId` instead of treating a restored session as a sign-out.
  public private(set) var isRestoringSession = true
  /// Lowercased UUID string, nil when signed out.
  public private(set) var userId: String?
  /// True after a password reset link signed the user in. Show the "new password" screen, then call `updatePassword`.
  public private(set) var isRecoveringPassword = false
  /// Set when `handleOpenURL` could not use a link. Clear it after showing it.
  public var linkError: AccountError?

  @ObservationIgnored private let config: AccountConfig
  @ObservationIgnored private let fence = SessionFence()
  @ObservationIgnored private var observer: Task<Void, Never>?
  nonisolated static func pendingDeletionKey(forUserId userId: String) -> String {
    "AccountKit.pendingDeletionOperationId.\(userId.lowercased())"
  }

  public init(config: AccountConfig) {
    self.config = config
    // The session is stored in the Keychain (default on iOS), refreshed automatically, and uses PKCE.
    // VERIFY: v2 option names `flowType` and `autoRefreshToken`; default localStorage is KeychainLocalStorage.
    client = SupabaseClient(
      supabaseURL: config.supabaseURL,
      supabaseKey: config.anonKey,
      options: SupabaseClientOptions(auth: .init(flowType: .pkce, autoRefreshToken: true))
    )
    // Seed from the stored session so the first render already knows the user
    // instead of showing signed-out until the observer's first event lands.
    userId = client.auth.currentSession?.user.id.uuidString.lowercased()
    observer = Task { [weak self, client] in
      for await (_, session) in client.auth.authStateChanges {
        // VERIFY: initialSession may carry an expired session; auto refresh then emits tokenRefreshed or signedOut.
        self?.userId = session?.user.id.uuidString.lowercased()
        self?.isRestoringSession = false
      }
    }
  }

  // MARK: Email

  public func signIn(email: String, password: String) async throws {
    try await establishing("Sign-in failed. Please try again.") {
      _ = try await self.client.auth.signIn(email: email, password: password)
    }
  }

  public func signUp(email: String, password: String) async throws {
    try await establishing("Sign-up failed. Please try again.") {
      // With "Confirm email" on, no session comes back until the user taps the link (handled by handleOpenURL).
      _ = try await self.client.auth.signUp(email: email, password: password, redirectTo: self.callbackURL)
      // Sign-up removes any existing session without emitting signedOut, so clear the id here.
      if self.client.auth.currentSession == nil { self.userId = nil }
    }
  }

  public func sendPasswordReset(email: String) async throws {
    do {
      try await client.auth.resetPasswordForEmail(email, redirectTo: resetURL)
    } catch {
      throw Self.mapped(error, fallback: "Could not send reset email. Please try again.")
    }
  }

  public func updatePassword(_ password: String) async throws {
    guard client.auth.currentSession != nil else { throw AccountError.notSignedIn }
    do {
      _ = try await client.auth.update(user: UserAttributes(password: password))
      isRecoveringPassword = false
    } catch {
      throw Self.mapped(error, fallback: "Could not update password. Please try again.")
    }
  }

  // MARK: Apple

  public func signInWithApple() async throws {
    let rawNonce = UUID().uuidString + UUID().uuidString
    // Apple gets the SHA256 of the nonce. Supabase gets the raw value and hashes it to compare with the ID token.
    let hashedNonce = SHA256.hash(data: Data(rawNonce.utf8)).map { String(format: "%02x", $0) }.joined()
    let credential = try await AppleAuthorization.request(scopes: [.fullName, .email], nonce: hashedNonce)
    guard let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
      throw AccountError.generic("Apple did not return an identity token.")
    }
    try await establishing("Apple sign-in failed. Please try again.") {
      _ = try await self.client.auth.signInWithIdToken(
        credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce)
      )
    }
    // Apple sends the name only on the first sign-in. Save it now or it is gone.
    let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) } ?? ""
    guard !name.isEmpty, let id = client.auth.currentSession?.user.id else { return }
    // ponytail: best effort; a failed save only costs the display name.
    _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(name)]))
    // `profiles` grants update, not insert: the row is created by the signup trigger,
    // so an upsert (INSERT ... ON CONFLICT) is refused by RLS.
    _ = try? await client.from("profiles")
      .update(["display_name": name])
      .eq("id", value: id.uuidString.lowercased())
      .execute()
  }

  // MARK: Deep links

  public func handleOpenURL(_ url: URL) async {
    guard let kind = AuthCallbackKind.detect(url, scheme: config.urlScheme) else { return }
    guard !AuthCallbackKind.carriesRawTokens(url) else { linkError = .linkInvalid; return }
    let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
    // Email templates put the token in the query; accept a fragment token too so
    // a hand-written template link is not rejected as incomplete.
    let fragmentItems = URLComponents(string: "?" + (parts?.fragment ?? ""))?.queryItems ?? []
    let items = (parts?.queryItems ?? []) + fragmentItems
    let tokenHash = items.first { $0.name == "token_hash" }?.value
    let hasCode = items.contains { $0.name == "code" }
    guard tokenHash != nil || hasCode else { linkError = .linkInvalid; return }
    let linkType = AuthLinkType.detect(url)
    // Unknown type falls back to the generic `.email`, which asks GoTrue to look
    // the hash up in both the confirmation and recovery token columns. `.signup`
    // would only find a confirmation token.
    let otpType: EmailOTPType = linkType?.otpType ?? (kind == .recovery ? .recovery : .email)
    do {
      try await establishing("Could not verify this link. Request a new link and try again.") {
        if let tokenHash {
          // The token was issued for a specific type; verifying it as anything
          // else fails even when the token is still valid.
          _ = try await self.client.auth.verifyOTP(tokenHash: tokenHash, type: otpType)
        } else {
          _ = try await self.client.auth.session(from: url)  // PKCE code exchange
        }
      }
      if kind == .recovery { isRecoveringPassword = true }
      linkError = nil
    } catch {
      // ponytail: every link failure reads as "request a new link"; the provider reason is never shown.
      linkError = .linkInvalid
    }
  }

  // MARK: Sign out

  public func signOut() async throws {
    let requestedAt = fence.generation
    try await fence.run {
      // A sign-in that began or finished after this request wins. Never remove the newer session.
      guard self.fence.generation == requestedAt else { throw AccountError.signOutSuperseded }
      // Local scope: signing out here must not revoke the account's other devices.
      // VERIFY: v2 signOut clears the local session even when the network call fails.
      do { try await self.client.auth.signOut(scope: .local) }
      catch { throw Self.mapped(error, fallback: "Sign-out failed. Please try again.") }
    }
    isRecoveringPassword = false
  }

  /// Leaves the "set a new password" screen without signing out.
  public func cancelPasswordRecovery() {
    isRecoveringPassword = false
  }

  // MARK: Feedback

  /// Inserts the caller's feedback. The `feedback` table grants insert only and
  /// defaults `user_id` to `auth.uid()`, so the body is the whole payload.
  public func submitFeedback(_ body: String) async throws {
    guard client.auth.currentSession != nil else { throw AccountError.notSignedIn }
    try await client.from("feedback").insert(["body": body]).execute()
  }

  // MARK: Account deletion

  /// Deletes the remote account. Signs out locally only on `.deleted`. On `.unknown` the caller must keep local data
  /// and point the user to support. A retry reuses the same operation id, so the server returns the same outcome.
  public func deleteAccount() async -> DeletionOutcome {
    guard let user = client.auth.currentSession?.user else {
      return .notDeleted("You are signed out. Nothing was deleted.")
    }

    var appleCode: String?
    if user.identities?.contains(where: { $0.provider == "apple" }) == true {
      do {
        // No scopes: Apple only has to issue a fresh authorization code for token revocation.
        let credential = try await AppleAuthorization.request(scopes: [], nonce: nil)
        guard let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8) else {
          return .notDeleted("Apple did not confirm your account. Nothing was deleted.")
        }
        appleCode = code
      } catch AccountError.cancelled {
        return .notDeleted("Confirmation was cancelled. Nothing was deleted.")
      } catch {
        return .notDeleted("Apple did not confirm your account. Nothing was deleted.")
      }
    }

    let defaults = UserDefaults.standard
    let deletionKey = Self.pendingDeletionKey(forUserId: user.id.uuidString.lowercased())
    let operationId = defaults.string(forKey: deletionKey) ?? UUID().uuidString.lowercased()
    defaults.set(operationId, forKey: deletionKey)  // saved before the request so a retry reuses it

    let outcome: DeletionOutcome
    do {
      // VERIFY: v2 `invoke(_:options:decode:)` signature; decode runs only for 2xx replies.
      outcome = try await client.functions.invoke(
        "delete-account",
        options: FunctionInvokeOptions(body: DeleteRequest(operationId: operationId, appleAuthorizationCode: appleCode))
      ) { data, response in
        DeletionOutcome.parse(status: response.statusCode, body: data, operationId: operationId)
      }
    } catch let FunctionsError.httpError(code, data) {
      outcome = DeletionOutcome.parse(status: code, body: data, operationId: operationId)
    } catch {
      outcome = .unknown  // transport failure: the server may have acted
    }

    switch outcome {
    case .deleted:
      defaults.removeObject(forKey: deletionKey)
      // The server user is gone, so the stored session can never be used again.
      // Do not gate the local teardown on the network: a failed /logout would
      // otherwise leave the deleted user signed in and still syncing.
      userId = nil
      isRecoveringPassword = false
      try? await client.auth.signOut(scope: .local)
    case .notDeleted:
      defaults.removeObject(forKey: deletionKey)
    case .unknown:
      break  // keep the operation id and the local session
    }
    return outcome
  }

  // MARK: Private

  private var callbackURL: URL {
    guard let url = URL(string: "\(config.urlScheme)://auth/callback") else {
      fatalError("Invalid APP_URL_SCHEME '\(config.urlScheme)'")
    }
    return url
  }
  private var resetURL: URL {
    guard let url = URL(string: "\(config.urlScheme)://reset-password") else {
      fatalError("Invalid APP_URL_SCHEME '\(config.urlScheme)'")
    }
    return url
  }

  /// Runs a session-establishing mutation behind the fence and maps SDK errors to `AccountError`.
  private func establishing(_ fallback: String, _ operation: @escaping @MainActor () async throws -> Void) async throws {
    try Task.checkCancellation()
    fence.generation += 1  // intent: a sign-out requested before this point is now superseded
    do {
      try await fence.run { [fence] in
        try Task.checkCancellation()
        try await operation()
        // Bump while still inside the fence. A sign-out queued behind this call
        // then sees the new generation and refuses, instead of racing the release.
        fence.generation += 1
      }
    } catch is CancellationError {
      throw AccountError.cancelled
    } catch {
      throw Self.mapped(error, fallback: fallback)
    }
  }

  nonisolated static func mapped(_ error: Error, fallback: String) -> AccountError {
    if error is CancellationError { return .cancelled }
    if let error = error as? AccountError { return error }
    if let urlError = error as? URLError {
      let offline: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost,
      ]
      return .map(code: nil, status: nil, message: nil, isOffline: offline.contains(urlError.code), fallback: fallback)
    }
    // VERIFY: v2 shape `AuthError.api(message:errorCode:underlyingData:underlyingResponse:)`.
    if case let AuthError.api(message, errorCode, _, response) = error {
      return .map(code: errorCode.rawValue, status: response.statusCode, message: message, isOffline: false, fallback: fallback)
    }
    return .generic(fallback)
  }
}

// MARK: - Link type mapping

extension AuthLinkType {
  /// The OTP type Supabase issued the link for.
  var otpType: EmailOTPType {
    switch self {
    case .signup: return .signup
    case .invite: return .invite
    case .magicLink: return .magiclink
    case .recovery: return .recovery
    case .emailChange: return .emailChange
    case .genericEmail: return .email
    }
  }
}

// MARK: - Session fence

/// Serializes session-establishing mutations and sign-out. Each `run` waits for the previous one to finish.
/// `generation` moves when a sign-in starts and when it succeeds, so a queued sign-out can see it was overtaken.
/// A failed sign-in also moves it once; a sign-out requested after that failure still runs.
@MainActor
final class SessionFence {
  var generation = 0
  private var tail: Task<Void, Never>?

  func run(_ operation: @escaping @MainActor () async throws -> Void) async throws {
    let previous = tail
    let task = Task { @MainActor in
      await previous?.value
      try await operation()
    }
    tail = Task { _ = try? await task.value }
    try await task.value
  }
}

// MARK: - Apple authorization bridge

/// Wraps one ASAuthorizationController request in async/await.
@MainActor
private final class AppleAuthorization: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  // The controller holds its delegate weakly, so keep the in-flight bridge alive here.
  private static var inFlight: AppleAuthorization?
  private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
  private var controller: ASAuthorizationController?

  static func request(scopes: [ASAuthorization.Scope], nonce: String?) async throws -> ASAuthorizationAppleIDCredential {
    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = scopes
    request.nonce = nonce
    let bridge = AppleAuthorization()
    let controller = ASAuthorizationController(authorizationRequests: [request])
    // One sheet at a time. Cancel the previous one explicitly so its sheet is
    // dismissed even if its continuation is already gone.
    inFlight?.finish(.failure(AccountError.cancelled))
    inFlight = bridge
    bridge.controller = controller
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        bridge.continuation = continuation
        guard !Task.isCancelled else {
          bridge.finish(.failure(AccountError.cancelled))
          return
        }
        controller.delegate = bridge
        controller.presentationContextProvider = bridge
        controller.performRequests()
      }
    } onCancel: {
      // A cancelled caller must not leave the continuation hanging: the fence
      // serializes every later sign-in behind it.
      Task { @MainActor in bridge.finish(.failure(AccountError.cancelled)) }
    }
  }

  nonisolated func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    MainActor.assumeIsolated {
      if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
        finish(.success(credential))
      } else {
        finish(.failure(AccountError.generic("Apple sign-in failed. Please try again.")))
      }
    }
  }

  nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    MainActor.assumeIsolated {
      let cancelled = (error as? ASAuthorizationError)?.code == .canceled
      finish(.failure(cancelled ? AccountError.cancelled : AccountError.generic("Apple sign-in failed. Please try again.")))
    }
  }

  nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    MainActor.assumeIsolated {
      let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
      return windows.first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
  }

  private func finish(_ result: Result<ASAuthorizationAppleIDCredential, Error>) {
    // Cancel the controller before resuming so a second request cannot stack a
    // sheet on top of this one, and so a cancelled caller never leaves a sheet up.
    guard let continuation else {
      controller?.cancel()
      controller = nil
      return
    }
    self.continuation = nil
    controller?.cancel()
    controller = nil
    if Self.inFlight === self { Self.inFlight = nil }
    continuation.resume(with: result)
  }
}

private struct ProfileRow: Encodable, Sendable {
  let id: UUID
  let display_name: String
}

private struct DeleteRequest: Encodable, Sendable {
  let operationId: String
  let appleAuthorizationCode: String?
}
