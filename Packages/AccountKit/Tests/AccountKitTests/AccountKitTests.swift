import Foundation
import XCTest
@testable import AccountKit

final class AccountKitTests: XCTestCase {
  private func kind(_ string: String) -> AuthCallbackKind? {
    AuthCallbackKind.detect(URL(string: string)!, scheme: "myapp")
  }

  func testCallbackKind() {
    XCTAssertEqual(kind("myapp://auth/callback?code=abc"), .confirmation)
    XCTAssertEqual(kind("myapp://auth/callback/?token_hash=x&type=signup"), .confirmation)
    XCTAssertEqual(kind("myapp://auth/callback?code=abc&type=recovery"), .recovery)
    XCTAssertEqual(kind("myapp://auth/callback#type=recovery"), .recovery)
    XCTAssertEqual(kind("myapp://reset-password?code=abc"), .recovery)
    XCTAssertEqual(kind("MYAPP://reset-password/"), .recovery)
    XCTAssertNil(kind("otherapp://auth/callback?code=abc"))
    XCTAssertNil(kind("myapp://auth/other?code=abc"))
    XCTAssertNil(kind("myapp://user:pw@auth/callback?code=abc"))
    XCTAssertNil(kind("myapp://auth:8080/callback?code=abc"))
    XCTAssertNil(kind("https://auth/callback?code=abc"))
  }

  func testRawTokensRefused() {
    XCTAssertTrue(AuthCallbackKind.carriesRawTokens(URL(string: "myapp://auth/callback#access_token=a&refresh_token=b")!))
    XCTAssertFalse(AuthCallbackKind.carriesRawTokens(URL(string: "myapp://auth/callback?code=abc")!))
  }

  func testPendingDeletionKeyIsPerUser() {
    let a = AccountService.pendingDeletionKey(forUserId: "User-A")
    let b = AccountService.pendingDeletionKey(forUserId: "user-b")
    XCTAssertEqual(a, AccountService.pendingDeletionKey(forUserId: "user-a"))
    XCTAssertNotEqual(a, b)
    XCTAssertTrue(a.contains("user-a"))
  }

  func testCancellationMapsToCancelled() {
    let mapped = AccountService.mapped(CancellationError(), fallback: "fallback")
    XCTAssertEqual(mapped, .cancelled)
  }

  func testErrorMapping() {
    func map(_ code: String?, _ status: Int? = 400, _ message: String? = nil, offline: Bool = false) -> AccountError {
      .map(code: code, status: status, message: message, isOffline: offline, fallback: "fallback")
    }
    XCTAssertEqual(map("email_exists"), .emailTaken)
    XCTAssertEqual(map("user_already_exists"), .emailTaken)
    XCTAssertEqual(map(nil, 400, "User already registered"), .emailTaken)
    XCTAssertEqual(map("invalid_credentials"), .wrongCredentials)
    XCTAssertEqual(map("email_not_confirmed"), .emailNotConfirmed)
    XCTAssertEqual(map("over_email_send_rate_limit"), .rateLimited)
    XCTAssertEqual(map(nil, 429), .rateLimited)
    XCTAssertEqual(map("invalid_credentials", offline: true), .offline)
    // Unknown provider errors never leak their text.
    XCTAssertEqual(map("weird", 500, "db password is hunter2"), .generic("fallback"))
  }

  func testLinkType() {
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://auth/callback?token_hash=x&type=signup")!), .signup)
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://auth/callback?token_hash=x&type=invite")!), .invite)
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://auth/callback?token_hash=x&type=magiclink")!), .magicLink)
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://reset-password?token_hash=x&type=recovery")!), .recovery)
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://auth/callback#type=email_change&token_hash=x")!), .emailChange)
    XCTAssertEqual(AuthLinkType.detect(URL(string: "myapp://auth/callback?token_hash=x&type=email")!), .genericEmail)
    XCTAssertNil(AuthLinkType.detect(URL(string: "myapp://auth/callback?token_hash=x")!))
  }

  func testDeletionParsing() {
    func parse(_ status: Int?, _ json: String?, id: String = "op-1") -> DeletionOutcome {
      DeletionOutcome.parse(status: status, body: json.map { Data($0.utf8) }, operationId: id)
    }
    XCTAssertEqual(parse(200, #"{"outcome":"deleted"}"#), .deleted)
    XCTAssertEqual(parse(200, #"{"outcome":"deleted","operationId":"op-1"}"#), .deleted)
    XCTAssertEqual(parse(200, #"{"outcome":"deleted","operationId":"op-2"}"#), .unknown)
    XCTAssertEqual(parse(409, #"{"outcome":"not_deleted","message":"Nope"}"#), .notDeleted("Nope"))
    XCTAssertEqual(parse(409, #"{"outcome":"not_deleted"}"#), .notDeleted(DeletionOutcome.defaultNotDeletedMessage))
    XCTAssertEqual(parse(500, #"{"outcome":"deleted"}"#), .unknown)       // contradictory
    // A retried operation replays its stored outcome with status 200.
    XCTAssertEqual(parse(200, #"{"outcome":"not_deleted","message":"Nope"}"#), .notDeleted("Nope"))
    XCTAssertEqual(parse(200, #"{"outcome":"not_deleted"}"#), .notDeleted(DeletionOutcome.defaultNotDeletedMessage))
    XCTAssertEqual(parse(502, #"{"outcome":"unknown"}"#), .unknown)
    XCTAssertEqual(parse(502, "<html>"), .unknown)
    XCTAssertEqual(parse(nil, nil), .unknown)
  }
}
