import Foundation
import SwiftData
import Supabase
import Auth

/// A request someone sent you, waiting for Accept or Decline.
struct IncomingFriendRequest: Decodable, Identifiable, Equatable {
    let id: UUID
    /// The sender's @username, or their confirmed email.
    let sender_email: String?
    let created_at: Date

    var senderLabel: String { sender_email ?? "Someone" }
}

/// Your latest request for a friend: still pending, or declined.
struct OutgoingFriendRequest: Decodable, Identifiable, Equatable {
    let id: UUID
    let connection_id: UUID
    /// The @username you sent it to.
    let recipient_email: String
    var status: String?

    var recipientLabel: String { recipient_email }
    var isDeclined: Bool { status == "declined" }
}

private struct ProfileSettings: Decodable {
    let username: String?
    let discoverable: Bool
}

private struct SearchParams: Encodable {
    let p_prefix: String
}

/// A username autocomplete result. `connected` is nil on projects without 0020.
struct UsernameMatch: Decodable, Hashable {
    let username: String
    var connected: Bool?

    var isConnected: Bool { connected ?? false }
}

private struct DiscoverableParams: Encodable {
    let p_discoverable: Bool
}

private struct SendToUsernameParams: Encodable {
    let p_connection_id: UUID
    let p_username: String
}

private struct UsernameParams: Encodable {
    let p_username: String?
}

private struct AcceptParams: Encodable {
    let p_request_id: UUID
    let p_existing_friend_id: UUID?
}

private struct RequestIDParams: Encodable {
    let p_request_id: UUID
}

private struct ConnectionParams: Encodable {
    let p_connection_id: UUID
}

private struct ReminderInsert: Encodable {
    let connection_id: UUID
    let amount: Decimal
    let summary: String
}

/// Connect by email (migration 0017) and send reminders. The server never says whether an email has an
/// account: unknown emails wait for that person to sign up.
@Observable
final class FriendRequestService {
    static let shared = FriendRequestService()

    private let client = SupabaseManager.shared.client
    private(set) var incoming: [IncomingFriendRequest] = []
    /// Pending requests you sent, by connection.
    private(set) var outgoing: [UUID: OutgoingFriendRequest] = [:]
    /// Your own @username, nil until set.
    private(set) var username: String?
    /// Whether people can find you through username autocomplete.
    private(set) var discoverable = true
    var lastError: String?

    private init() {}

    func outgoingRequest(for friend: Friend) -> OutgoingFriendRequest? {
        friend.connectionID.flatMap { outgoing[$0] }
    }

    /// Returns false when the incoming requests couldn't be loaded.
    @discardableResult
    func refresh() async -> Bool {
        guard AuthService.shared.syncUserID != nil else {
            incoming = []
            outgoing = [:]
            return true
        }
        let client = client
        var loaded = false
        // Each list loads on its own, so one failure doesn't hide the other (or the Cancel button).
        if let received: [IncomingFriendRequest] = try? await Self.retryingOnce({ try await client.rpc("my_friend_requests").execute().value }) {
            incoming = received
            loaded = true
        }
        // Through a function: the table itself isn't readable (it would reveal accounts).
        if let sent: [OutgoingFriendRequest] = try? await Self.retryingOnce({ try await client.rpc("my_sent_friend_requests").execute().value }) {
            outgoing = Dictionary(sent.map { ($0.connection_id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        if let profiles: [ProfileSettings] = try? await Self.retryingOnce({ try await client.rpc("my_profile").execute().value }), let profile = profiles.first {
            username = profile.username
            discoverable = profile.discoverable
        }
        return loaded
    }

    /// After the app sits in the background, the first request can go out on a connection that has
    /// already died ("network connection lost"). One retry opens a fresh one.
    private static func retryingOnce<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as URLError where [.networkConnectionLost, .timedOut].contains(error.code) {
            return try await operation()
        }
    }

    /// "@Cris_Pay " → "cris_pay": what the server matches on.
    static func normalizedUsername(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@")).lowercased()
    }

    /// Up to 5 usernames starting with `prefix` (from 3 characters). Throws when the search fails,
    /// so the field can say so instead of "No one found".
    func search(_ prefix: String) async throws -> [UsernameMatch] {
        let query = Self.normalizedUsername(prefix)
        guard query.count >= 3 else { return [] }
        return try await client.rpc("search_usernames", params: SearchParams(p_prefix: query)).execute().value
    }

    func setDiscoverable(_ value: Bool) async {
        discoverable = value
        _ = try? await client.rpc("set_discoverable", params: DiscoverableParams(p_discoverable: value)).execute()
    }

    /// Sends (or re-sends) a request to a @username to connect with `friend`.
    func send(to username: String, for friend: Friend) async -> Bool {
        guard let userID = AuthService.shared.syncUserID else { return false }
        guard self.username != nil else {
            lastError = "Set your username first"
            return false
        }
        do {
            let connectionID = try await ConnectService.shared.ensureConnection(for: friend, userID: userID)
            try await client.rpc("send_friend_request_to_username", params: SendToUsernameParams(p_connection_id: connectionID, p_username: Self.normalizedUsername(username))).execute()
            lastError = nil
            await refresh()
            return true
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    /// Sets (or clears, with nil) your @username. Returns false with `lastError` set when it's taken or invalid.
    func setUsername(_ name: String?) async -> Bool {
        do {
            let saved: String? = try await client.rpc("set_username", params: UsernameParams(p_username: name)).execute().value
            username = saved
            lastError = nil
            return true
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    func cancel(_ request: OutgoingFriendRequest) async {
        _ = try? await client.rpc("cancel_friend_request", params: RequestIDParams(p_request_id: request.id)).execute()
        await refresh()
    }

    /// Accepts, linking to `existing` (one of your unconnected friends) or creating a new friend.
    func accept(_ request: IncomingFriendRequest, as existing: Friend?, context: ModelContext) async -> Bool {
        do {
            var existingID: UUID?
            if let existing {
                if existing.remoteID == nil {
                    await FriendSyncService.shared.push(friend: existing)
                }
                existingID = existing.remoteID
            }
            try await client.rpc("accept_friend_request", params: AcceptParams(p_request_id: request.id, p_existing_friend_id: existingID)).execute()
            lastError = nil
            await FriendSyncService.shared.pullFriends(into: context)
            await refresh()
            return true
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    func decline(_ request: IncomingFriendRequest) async {
        _ = try? await client.rpc("decline_friend_request", params: RequestIDParams(p_request_id: request.id)).execute()
        await refresh()
    }

    /// Pushes a reminder to a connected friend. Fails when one was already sent in the last day.
    func remind(_ friend: Friend, amount: Decimal, summary: String) async -> Bool {
        guard let connectionID = friend.connectionID, friend.linkedUserID != nil else { return false }
        do {
            let oneLine = summary.components(separatedBy: .newlines).joined(separator: " ")
            try await client.from("reminders").insert(ReminderInsert(connection_id: connectionID, amount: amount, summary: String(oneLine.prefix(200)))).execute()
            lastError = nil
            return true
        } catch {
            // Only say "already reminded" when that's really why; otherwise show what went wrong.
            let recent: Bool? = try? await client.rpc("reminded_recently", params: ConnectionParams(p_connection_id: connectionID)).execute().value
            if recent == true {
                lastError = "You've already reminded \(friend.name) today. Try again tomorrow."
            } else {
                lastError = "Couldn't send the reminder. \(error.localizedDescription)"
            }
            return false
        }
    }

    /// The server's own wording for expected problems ("Too many requests today…"), otherwise a generic line.
    private static func message(for error: Error) -> String {
        let text = error.localizedDescription
        for known in ["Too many requests today", "Too many of your requests", "already connected", "no longer available", "No one has that username", "username is taken", "Use 3 to 20", "Set your username first", "your own username", "declined your last request", "Too many searches"] where text.contains(known) {
            return text
        }
        return "Couldn't reach DebtsBook. Check your connection and try again."
    }
}
