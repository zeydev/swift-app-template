import Foundation
import SwiftUI
import DesignKit

public enum FeedbackError: Error, Equatable { case signedOut, invalid, retry }

/// Mirrors the `feedback.body` check: trimmed, 1 to 5000 characters.
public enum FeedbackBody {
    public static let maxLength = 5000
    /// Trimmed body, or nil when blank or too long. Counts Unicode scalars like Postgres char_length.
    public static func valid(_ text: String) -> String? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...maxLength).contains(body.unicodeScalars.count) ? body : nil
    }
}

/// `insert` performs the row insert. With AccountKit:
///
///     FeedbackClient(userId: { account.userId }) { body in
///         try await account.client.from("feedback").insert(["body": body]).execute()
///     }
///
/// Do not chain `.select()`: the table grants insert only. `user_id` defaults to auth.uid().
// VERIFY: supabase-swift 2.x accepts a [String: String] Encodable in insert(_:) with .execute().
public struct FeedbackClient: Sendable {
    let userId: @Sendable @MainActor () -> String?
    let insert: @Sendable (String) async throws -> Void

    public init(userId: @escaping @Sendable @MainActor () -> String?,
                insert: @escaping @Sendable (String) async throws -> Void) {
        self.userId = userId; self.insert = insert
    }

    @MainActor
    public func submit(_ text: String) async throws {
        guard userId() != nil else { throw FeedbackError.signedOut }
        guard let body = FeedbackBody.valid(text) else { throw FeedbackError.invalid }
        do { try await insert(body) } catch { throw FeedbackError.retry }
    }
}

public struct FeedbackView: View {
    let client: FeedbackClient
    /// Optional public board, such as Featurebase. Shown only with its disclosure line first.
    let boardURL: URL?
    let boardDisclosure: String

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var sending = false
    @State private var status: Status?

    enum Status: Equatable { case sent, failed(FeedbackError) }

    public init(client: FeedbackClient, boardURL: URL? = nil,
                boardDisclosure: String = "Posts on the public board appear right away and anyone can read them.") {
        self.client = client; self.boardURL = boardURL; self.boardDisclosure = boardDisclosure
    }

    public var body: some View {
        Form {
            Section {
                TextField("What should we know?", text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .onChange(of: text) { if status != .sent { status = nil } }
                Button(sending ? "Sending..." : "Send feedback") { Task { await send() } }
                    .disabled(sending || FeedbackBody.valid(text) == nil)
            } footer: {
                if let over = overLimit {
                    Text("\(over) characters over the limit.").foregroundStyle(theme.danger)
                } else if let status {
                    Text(message(status)).foregroundStyle(status == .sent ? theme.positive : theme.danger)
                }
            }
            if let boardURL, boardURL.scheme == "https" {
                Section {
                    // Tempo TEM-321: the disclosure sits before the action, not after it.
                    Text(boardDisclosure).font(theme.body(size: 13)).foregroundStyle(theme.textMuted)
                    // ponytail: openURL leaves for Safari; wrap SFSafariViewController if the board must stay in-app.
                    Button("Open feedback board") { openURL(boardURL) }
                }
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await client.submit(text)
            text = ""
            status = .sent
        } catch {
            status = .failed(error as? FeedbackError ?? .retry)
        }
    }

    /// How far past the limit the text is, or nil when it fits.
    private var overLimit: Int? {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        return count > FeedbackBody.maxLength ? count - FeedbackBody.maxLength : nil
    }

    private func message(_ s: Status) -> String {
        switch s {
        case .sent: return "Thanks. Your feedback was sent."
        case .failed(.signedOut): return "Sign in to send feedback."
        case .failed(.invalid): return "Write something first, up to \(FeedbackBody.maxLength) characters."
        // The client cannot tell a 401 from a missing table, so do not blame the
        // connection for a failure that a retry will not fix.
        case .failed(.retry): return "Could not send right now. Try again later."
        }
    }
}
