//
//  MessagesViewModels.swift
//  RentalApp (Purrperty)
//
//  Messages — Conversation list and chat thread view models.
//

import SwiftUI
import Observation

// MARK: - Conversation List

@MainActor
@Observable
final class ConversationListViewModel {

    private let repository: MessageRepositoryProtocol
    private let notifications: NotificationRepositoryProtocol

    var searchText = "" {
        didSet { guard oldValue != searchText else { return }; scheduleReload(debounced: true) }
    }
    var roleFilter: ChatRole? {
        didSet { guard oldValue != roleFilter else { return }; scheduleReload() }
    }
    var unreadOnly = false {
        didSet { guard oldValue != unreadOnly else { return }; scheduleReload() }
    }
    var selectedConversationID: String?

    /// The list's one filter: everyone, one role, or unread only.
    var inboxFilter: InboxFilter {
        get {
            if unreadOnly { return .unread }
            switch roleFilter {
            case .tenant: return .tenants
            case .vendor: return .vendors
            case nil: return .all
            }
        }
        set {
            roleFilter = switch newValue {
            case .tenants: .tenant
            case .vendors: .vendor
            case .all, .unread: nil
            }
            unreadOnly = newValue == .unread
        }
    }

    private(set) var list: AsyncListModel<Conversation>!
    private(set) var totalUnread = 0
    private(set) var unreadNotifications = 0

    private var reloadTask: Task<Void, Never>?

    init(
        repository: MessageRepositoryProtocol,
        notifications: NotificationRepositoryProtocol
    ) {
        self.repository = repository
        self.notifications = notifications

        self.list = AsyncListModel<Conversation>(pageSize: 30) { [weak self] page, forceRefresh in
            guard let self else { return .empty }
            let query = MessageQuery(
                search: self.searchText,
                filter: MessageFilter(role: self.roleFilter, unreadOnly: self.unreadOnly),
                sort: SortOrder(.recency, .descending),
                page: page
            )
            let result = try await self.repository.conversations(matching: query, forceRefresh: forceRefresh)
            self.totalUnread = try await self.repository.totalUnread()
            return result
        }
    }

    var filteredConversations: [Conversation] { list.items }
    var isLoading: Bool { list.state.isLoading }
    /// Something came back, even if it's nothing. False before and during
    /// the first load, when "you have none" would be a guess.
    var hasLoaded: Bool { list.state.isLoaded }
    var isRefreshing: Bool { list.isRefreshing }
    var error: AppError? { list.error }
    var isEmpty: Bool { list.isEmpty }

    func load() async {
        await list.load()
        unreadNotifications = (try? await notifications.unreadCount()) ?? 0
    }

    func refresh() async {
        await list.refresh()
        unreadNotifications = (try? await notifications.unreadCount()) ?? 0
    }

    func retry() async { await list.retry() }

    /// Marks every unread thread read, not just the ones loaded so far.
    func markAllRead() async {
        let query = MessageQuery(
            search: "",
            filter: MessageFilter(role: nil, unreadOnly: true),
            sort: SortOrder(.recency, .descending),
            page: .unpaged
        )
        guard let unread = try? await repository.conversations(matching: query, forceRefresh: true).items else { return }
        for conversation in unread where conversation.unreadCount > 0 {
            try? await repository.markRead(conversation.id)
        }
        totalUnread = (try? await repository.totalUnread()) ?? 0
        await list.reload()
    }

    func loadMoreIfNeeded(currentItem item: Conversation) async {
        await list.loadMoreIfNeeded(currentItem: item)
    }

    func open(_ conversation: Conversation) {
        Task {
            try? await repository.markRead(conversation.id)
            totalUnread = (try? await repository.totalUnread()) ?? totalUnread
            await list.reload()
        }
    }

    private func scheduleReload(debounced: Bool = false) {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            if debounced {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            await self?.list.reload()
        }
    }
}

/// What the conversation list shows.
enum InboxFilter: CaseIterable, Equatable {
    case all, tenants, vendors, unread

    var title: String {
        switch self {
        case .all: "All"
        case .tenants: "Tenants"
        case .vendors: "Vendors"
        case .unread: "Unread"
        }
    }
}

// MARK: - Chat Thread

@MainActor
@Observable
final class ChatViewModel {

    private let repository: MessageRepositoryProtocol
    /// Tells the conversation list a message went out, so its preview and
    /// order update without waiting for the server's echo.
    private let sync: SyncEngine?
    let conversationID: String
    /// Who is reading and writing: staff in the management app, the
    /// tenant in the portal.
    let viewer: MessageSender

    private(set) var state: LoadState<[ChatMessage]> = .idle
    private(set) var conversation: Conversation?

    var draft = ""

    init(
        conversationID: String,
        repository: MessageRepositoryProtocol,
        viewer: MessageSender = .staff,
        sync: SyncEngine? = nil
    ) {
        self.conversationID = conversationID
        self.repository = repository
        self.viewer = viewer
        self.sync = sync
    }

    /// The thread from the viewer's side: their own messages are "mine".
    var messages: [ChatMessage] {
        let thread = state.value ?? []
        guard viewer == .counterpart else { return thread }
        return thread.map { message in
            var flipped = message
            flipped.isMine.toggle()
            return flipped
        }
    }
    var isLoading: Bool { state.isLoading }
    var error: AppError? { state.error }
    var isTyping: Bool { repository.typingIn.contains(conversationID) }

    var canSend: Bool { !draft.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Purr's offer to turn the tenant's problem into a repair request.
    /// Staff only, and gone once they wave it off.
    var repairSuggestion: RepairPrefill? {
        guard viewer == .staff, conversation?.role == .tenant, !suggestionDismissed else { return nil }
        return ChatCues.repair(in: messages)
    }

    private(set) var suggestionDismissed = false

    func dismissSuggestion() { suggestionDismissed = true }

    /// Counts sends, so the thread can play "SENT!" for each one.
    private(set) var sentCount = 0

    func load() async {
        guard case .idle = state else { return }
        state = .loading
        do {
            conversation = try await repository.conversation(id: conversationID)
            state = .loaded(try await repository.messages(forConversationID: conversationID, forceRefresh: false))
            // Read state is the organization's inbox; a tenant opening the
            // thread mustn't clear what staff haven't seen.
            if viewer == .staff {
                try await repository.markRead(conversationID)
            }
        } catch {
            state = .failed(error as? AppError ?? .unknown)
        }
    }

    func refresh() async {
        guard let refreshed = try? await repository.messages(forConversationID: conversationID, forceRefresh: true)
        else { return }
        state = .loaded(refreshed)
    }

    func retry() async {
        state = .idle
        await load()
    }

    func send() async {
        let text = draft
        draft = ""
        sentCount += 1
        try? await repository.send(text, attachment: nil, in: conversationID, from: viewer)
        await sync?.publishLocalChange(.conversations)
        await reloadThread()
    }

    func sendAttachment(_ attachment: ChatAttachment) async {
        try? await repository.send("", attachment: attachment, in: conversationID, from: viewer)
        await sync?.publishLocalChange(.conversations)
        await reloadThread()
    }

    /// Polls briefly so the simulated receipts and reply appear.
    private func reloadThread() async {
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(600))
            guard let latest = try? await repository.messages(forConversationID: conversationID, forceRefresh: false)
            else { continue }
            let replied = latest.count > (state.value?.count ?? 0)
            state = .loaded(latest)
            // A reply moves the conversation's preview too.
            if replied { await sync?.publishLocalChange(.conversations) }
        }
    }
}
