//
//  SupabaseMessageRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — The staff inbox, live (migration 20261222000100).
//
//  One thread per tenant (or vendor) and organization, used by staff and
//  by the tenant and vendor portals alike. `inbox()` returns the caller's
//  threads with the other side's name and the unread count; sending,
//  starting a thread and marking read are functions that check who is
//  asking. Typing indicators aren't shared yet, so `typingIn` stays empty.
//

import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class SupabaseMessageRepository: MessageRepositoryProtocol {

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let cache: RepositoryCache
    private(set) var typingIn: Set<String> = []
    @ObservationIgnored private static let namespace = "messages.live"
    /// Staff, tenant or vendor: whose messages are "mine" in a thread.
    @ObservationIgnored private var myRole: String?

    init(client: SupabaseClient, cache: RepositoryCache) {
        self.client = client
        self.cache = cache
    }

    private struct InboxRow: Decodable, Sendable {
        let id: UUID
        let name: String
        let role: String
        let context: String
        let lastMessage: String
        let lastAt: Date
        let unread: Int
        enum CodingKeys: String, CodingKey {
            case id, name, role, context, unread
            case lastMessage = "last_message"
            case lastAt = "last_at"
        }

        var conversation: Conversation {
            Conversation(id: id.uuidString.lowercased(), name: name, role: role == "vendor" ? .vendor : .tenant,
                         context: context, lastMessage: lastMessage,
                         lastTime: lastAt.formatted(.relative(presentation: .named)),
                         unreadCount: unread, isOnline: false, isPinned: false)
        }
    }

    // MARK: Reads

    func conversations(matching query: MessageQuery, forceRefresh: Bool) async throws -> Page<Conversation> {
        query.apply(to: try await inbox(forceRefresh: forceRefresh).map(\.conversation)).page(query.page)
    }

    func conversation(id: String) async throws -> Conversation {
        if let row = try await inbox(forceRefresh: false).first(where: { $0.id.uuidString.lowercased() == id.lowercased() }) {
            return row.conversation
        }
        // A thread just started has no messages yet, so it isn't in the inbox.
        struct Row: Decodable { let displayName: String; enum CodingKeys: String, CodingKey { case displayName = "display_name" } }
        do {
            let row: Row = try await client.from("conversations").select("display_name").eq("id", value: id).single().execute().value
            return Conversation(id: id, name: row.displayName, role: .tenant, context: "", lastMessage: "",
                                lastTime: "", unreadCount: 0, isOnline: false, isPinned: false)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func messages(forConversationID id: String, forceRefresh: Bool) async throws -> [ChatMessage] {
        struct Row: Decodable {
            struct Attachment: Decodable { let kind: String?; let name: String?; let size: String? }
            let body: String
            let senderRole: String
            let createdAt: Date
            let attachments: [Attachment]
            enum CodingKeys: String, CodingKey {
                case body, attachments
                case senderRole = "sender_role"
                case createdAt = "created_at"
            }
        }
        do {
            let mine = try await participantRole()
            let rows: [Row] = try await client.from("messages")
                .select("body, sender_role, created_at, attachments")
                .eq("conversation_id", value: id)
                .filter("deleted_at", operator: "is", value: "null")
                .order("created_at")
                .execute().value
            var lastDay: Date?
            return rows.map { row in
                let day = Calendar.current.startOfDay(for: row.createdAt)
                defer { lastDay = day }
                let attachment: ChatAttachment? = row.attachments.first.map {
                    $0.kind == "photo" ? .photo(paletteIndex: 0) : .document(name: $0.name ?? "File", size: $0.size ?? "")
                }
                return ChatMessage(
                    text: row.body,
                    isMine: row.senderRole == mine,
                    time: row.createdAt.formatted(date: .omitted, time: .shortened),
                    attachment: attachment,
                    showsDateSeparator: day == lastDay ? nil : row.createdAt.formatted(.dateTime.weekday(.wide).month().day())
                )
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private func participantRole() async throws -> String {
        if let myRole { return myRole }
        let role: String? = try await client.rpc("my_participant_role").execute().value
        myRole = role ?? "staff"
        return myRole ?? "staff"
    }

    func totalUnread() async throws -> Int {
        try await inbox(forceRefresh: false).reduce(0) { $0 + $1.unread }
    }

    private func inbox(forceRefresh: Bool) async throws -> [InboxRow] {
        try await cache.fetch(key: "\(Self.namespace).inbox", lifetime: 15, forceRefresh: forceRefresh) {
            do { return try await self.client.rpc("inbox").execute().value }
            catch { throw SupabaseErrorMapper.map(error) }
        }
    }

    // MARK: Writes

    func markRead(_ conversationID: String) async throws {
        do {
            try await client.rpc("mark_conversation_read", params: ["p_conversation": conversationID]).execute()
            cache.invalidate(prefix: Self.namespace)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    /// The server decides who is sending (the signed-in person), so
    /// `sender` only matters to the demo repository.
    func send(_ text: String, attachment: ChatAttachment?, in conversationID: String, from sender: MessageSender) async throws {
        struct Attachment: Encodable { let kind: String; let name: String?; let size: String? }
        struct Params: Encodable { let p_conversation: String; let p_body: String; let p_attachments: [Attachment] }
        let attachments: [Attachment] = switch attachment {
        case .photo: [Attachment(kind: "photo", name: nil, size: nil)]
        case .document(let name, let size): [Attachment(kind: "document", name: name, size: size)]
        case nil: []
        }
        do {
            try await client.rpc("send_message", params: Params(p_conversation: conversationID, p_body: text,
                                                                  p_attachments: attachments)).execute()
            cache.invalidate(prefix: Self.namespace)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func conversationID(forTenantID id: String) async throws -> String {
        do {
            let thread: UUID = try await client.rpc("conversation_with_tenant", params: ["p_tenant_id": id]).execute().value
            return thread.uuidString.lowercased()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
