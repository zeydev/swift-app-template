import Foundation

/// User-facing auth failures. Provider messages never reach the UI; only these do.
public enum AccountError: LocalizedError, Equatable, Sendable {
  case emailTaken
  case wrongCredentials
  case emailNotConfirmed
  case rateLimited
  case offline
  case cancelled
  case linkInvalid
  case notSignedIn
  /// A newer sign-in started after sign-out was requested. The newer session stays.
  case signOutSuperseded
  case generic(String)

  public var errorDescription: String? {
    switch self {
    case .emailTaken: "That email already has an account. Sign in instead."
    case .wrongCredentials: "Incorrect email or password."
    case .emailNotConfirmed: "Check your email to verify your account before signing in."
    case .rateLimited: "Too many attempts. Wait a few minutes and try again."
    case .offline: "Could not connect. Check your connection and try again."
    case .cancelled: "Sign-in was cancelled."
    case .linkInvalid: "This link is incomplete or expired. Request a new link."
    case .notSignedIn: "You are signed out. Sign in and try again."
    case .signOutSuperseded: "Another sign-in attempt is still finishing. Try signing out again."
    case .generic(let message): message
    }
  }

  /// Pure mapping from what the SDK exposes (error code, HTTP status, transport failure) to a case.
  /// `fallback` is the generic message for the operation, used when nothing more specific matches.
  static func map(code: String?, status: Int?, message: String?, isOffline: Bool, fallback: String) -> AccountError {
    if isOffline { return .offline }
    let code = code?.lowercased()
    let text = (message ?? "").lowercased()
    switch code {
    case "email_exists", "user_already_exists": return .emailTaken
    case "invalid_credentials": return .wrongCredentials
    case "email_not_confirmed": return .emailNotConfirmed
    case "over_request_rate_limit", "over_email_send_rate_limit": return .rateLimited
    default: break
    }
    if status == 429 { return .rateLimited }
    // Older endpoints only say "already registered" in the message text.
    if text.contains("already registered") || text.contains("already been registered") || text.contains("already exists") {
      return .emailTaken
    }
    return .generic(fallback)
  }
}

/// Which auth deep link an incoming URL is, or nil if it is not one of ours.
public enum AuthCallbackKind: Equatable, Sendable {
  case confirmation  // <scheme>://auth/callback (email confirm, email change, OAuth)
  case recovery      // <scheme>://reset-password, or any callback with type=recovery
  /// Accepts only `<scheme>://auth/callback` and `<scheme>://reset-password`, with no user, password or port.
  public static func detect(_ url: URL, scheme: String) -> AuthCallbackKind? {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
          parts.scheme?.lowercased() == scheme.lowercased(),
          parts.user == nil, parts.password == nil, parts.port == nil
    else { return nil }
    let host = parts.host?.lowercased() ?? ""
    let path = parts.path
    let isRecoveryRoute = host == "reset-password" && (path.isEmpty || path == "/")
    let isCallbackRoute = host == "auth" && (path == "/callback" || path == "/callback/")
    guard isRecoveryRoute || isCallbackRoute else { return nil }

    let queryType = parts.queryItems?.first { $0.name == "type" }?.value
    let fragmentType = URLComponents(string: "?" + (parts.fragment ?? ""))?.queryItems?.first { $0.name == "type" }?.value
    if isRecoveryRoute || (queryType ?? fragmentType)?.lowercased() == "recovery" { return .recovery }
    return .confirmation
  }

  /// Links that carry raw access or refresh tokens in the URL are refused; only PKCE codes and token hashes are accepted.
  static func carriesRawTokens(_ url: URL) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    let names = Set((parts.queryItems ?? []).map(\.name)
      + (URLComponents(string: "?" + (parts.fragment ?? ""))?.queryItems ?? []).map(\.name))
    return !names.isDisjoint(with: ["access_token", "refresh_token", "token_type"])
  }
}

/// The `type` Supabase recorded when it sent the link. Verifying a token with the
/// wrong type fails even when the token itself is valid, which is why an invite
/// or email-change link used to read as "expired".
public enum AuthLinkType: Equatable, Sendable {
  case signup, invite, magicLink, recovery, emailChange
  /// `type=email`, which is what Supabase's custom-template docs use when the
  /// template does not know which flow sent the link.
  case genericEmail

  /// Reads `type` from the query or the fragment. nil means the link did not say.
  static func detect(_ url: URL) -> AuthLinkType? {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    let query = parts.queryItems?.first { $0.name == "type" }?.value
    let fragment = URLComponents(string: "?" + (parts.fragment ?? ""))?
      .queryItems?.first { $0.name == "type" }?.value
    switch (query ?? fragment)?.lowercased() {
    case "signup": return .signup
    case "invite": return .invite
    case "magiclink": return .magicLink
    case "recovery": return .recovery
    case "email_change": return .emailChange
    case "email": return .genericEmail
    default: return nil
    }
  }
}

/// Result of a remote account deletion. Only `.deleted` is proof the account is gone.
public enum DeletionOutcome: Equatable, Sendable {
  case deleted
  case notDeleted(String)
  /// A destructive step may have happened. Keep local data and send the user to support.
  case unknown

  static let defaultNotDeletedMessage = "Your account was not deleted. Please try again."

  /// Parses a `delete-account` reply. Anything malformed, contradictory, or bound to another operation is `.unknown`.
  static func parse(status: Int?, body: Data?, operationId: String) -> DeletionOutcome {
    guard let status, let body,
          let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
          let outcome = json["outcome"] as? String
    else { return .unknown }
    // The contract does not require an echo, but a mismatched echo is never authoritative.
    if let echoed = json["operationId"] as? String, echoed != operationId { return .unknown }
    switch outcome {
    case "deleted":
      // Only a 2xx reply may claim the account is gone.
      return (200..<300).contains(status) ? .deleted : .unknown
    case "not_deleted":
      // A retried operation replays the stored outcome with status 200, so the
      // body is authoritative here and the status is not.
      return .notDeleted(json["message"] as? String ?? defaultNotDeletedMessage)
    default:
      return .unknown
    }
  }
}
