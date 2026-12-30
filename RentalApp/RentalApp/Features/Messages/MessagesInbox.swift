//
//  MessagesInbox.swift
//  RentalApp (Purrperty)
//
//  Messages — The conversation list: people across the top, then a card
//  per thread with its role, unit and last message in a speech bubble.
//

import SwiftUI

// MARK: - Shared parts

extension ChatRole {
    var accent: DSAccent { self == .tenant ? .sky : .gold }
    var symbol: String { self == .tenant ? DS.Icons.tenant : DS.Icons.vendor }
}

/// Someone's avatar ringed in their role's colour, with an online dot.
struct ConversationAvatar: View {
    let conversation: Conversation
    var size: DSAvatar.Size = .medium
    /// Unread threads get the brand ring instead.
    var highlightsUnread = false

    var body: some View {
        let unread = highlightsUnread && conversation.unreadCount > 0
        // The ring's full width: the avatar, a gap, and the ring itself.
        let ring = size.diameter + 6
        let dot = max(10, size.diameter * 0.24)
        DSAvatar(name: conversation.name, size: size)
            .padding(3)
            .overlay(Circle().strokeBorder(unread ? DS.Colors.brand : DS.Ink.line, lineWidth: unread ? 3.5 : 2.5))
            // On top of the ring, sitting on its edge at the lower right,
            // so the ring never cuts through it.
            .overlay {
                if conversation.isOnline {
                    Circle()
                        .fill(DSAccent.mint.fill)
                        .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                        .frame(width: dot, height: dot)
                        .offset(x: ring / 2 * 0.707, y: ring / 2 * 0.707)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: ring, height: ring)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(conversation.isOnline ? "\(conversation.name), online" : conversation.name)
    }
}

/// How many unread, on a little paw.
struct PawUnreadBadge: View {
    let count: Int

    var body: some View {
        ZStack {
            Image(systemName: "pawprint.fill")
                .font(DS.Typography.brandFixed(26, weight: .regular))
                .foregroundStyle(DS.Colors.brand)
            Text(count, format: .number)
                .font(DS.Typography.brandFixed(11))
                .foregroundStyle(DS.Colors.textOnBrand)
                .offset(y: 3)
        }
        .accessibilityLabel("\(count) unread")
    }
}

/// Everyone, tenants, vendors or unread, as the app's eared tabs.
struct MessageFilterTabs: View {
    @Bindable var viewModel: ConversationListViewModel

    var body: some View {
        SakugaTabs(values: InboxFilter.allCases, title: \.title, selection: $viewModel.inboxFilter)
            .padding(.top, 14)
            .padding(.trailing, 5)
    }
}

/// The search field for conversations, in the app's type.
struct MessageSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(DS.Typography.brandFixed(15, weight: .bold)).foregroundStyle(DS.Colors.textSecondary)
            TextField("Search people and units", text: $text)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(minHeight: 50)
        .inkPanel(radius: 18, lift: .ink)
    }
}

/// Loading, failed or empty.
struct MessageListStates: View {
    let viewModel: ConversationListViewModel
    var showsPurr = true

    var body: some View {
        if viewModel.isLoading {
            DSListSkeleton(rows: 6)
        } else if let error = viewModel.error {
            DSErrorView(error: error) { await viewModel.retry() }
        } else if viewModel.isEmpty {
            VStack(spacing: 8) {
                // On iPhone Purr is already on stage above; on iPad this
                // list has no stage, so he stands in here.
                if showsPurr { PurrMascot(mood: mood, size: 120, isInteractive: false) }
                Text(title)
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(DS.Typography.brand(.subheadline))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
        }
    }

    private var query: String { viewModel.searchText.trimmingCharacters(in: .whitespaces) }

    private var mood: PurrMood {
        if !query.isEmpty { return .noResults }
        return viewModel.inboxFilter == .unread ? .allCaughtUp : .inboxEmpty
    }

    private var title: String {
        if !query.isEmpty { return "Nothing matches \u{201C}\(query)\u{201D}" }
        switch viewModel.inboxFilter {
        case .unread: return "You've read every message"
        case .tenants: return "No tenant conversations"
        case .vendors: return "No vendor conversations"
        case .all: return "No conversations yet"
        }
    }

    private var detail: String {
        if !query.isEmpty { return "Search by a person's name, their unit or company, or their latest message." }
        switch viewModel.inboxFilter {
        case .unread: return "New messages show up here."
        case .tenants, .all: return "Start one from a tenant's page."
        case .vendors: return "Vendors you message show up here."
        }
    }
}

// MARK: - Inbox

/// The conversation list: the people you talk to across the top, ringed
/// when they've written, then a card per thread with the last thing said
/// in a speech bubble.
struct MessagesInbox: View {
    @Bindable var viewModel: ConversationListViewModel
    /// The open thread, on iPad, where it sits beside the list.
    var selectedID: String? = nil
    var showsHeader = true
    let onOpen: (Conversation) -> Void

    /// Across the top: unread first, then pinned, then the rest in order.
    private var people: [Conversation] {
        viewModel.filteredConversations.enumerated().sorted { lhs, rhs in
            let (l, r) = (lhs.element, rhs.element)
            if (l.unreadCount > 0) != (r.unreadCount > 0) { return l.unreadCount > 0 }
            if l.isPinned != r.isPinned { return l.isPinned }
            return lhs.offset < rhs.offset
        }
        .map(\.element)
    }

    var body: some View {
        if showsHeader {
            MangaTabPage(title: "Messages", eyebrow: unreadLine, mood: viewModel.totalUnread > 0 ? .newMessage : .allCaughtUp,
                         mark: viewModel.totalUnread > 0 ? .exclaim : isBare || !viewModel.hasLoaded ? nil : .sleepy, game: .letters,
                         isRoomy: isBare, onRefresh: { await viewModel.refresh() }) {
                SayBubble { Text(stageLine).lineLimit(3) }
            } trailing: {
                if viewModel.totalUnread > 0 {
                    ChargeHoldButton(symbol: "checkmark.message.fill", label: "Mark all read") {
                        Task { await viewModel.markAllRead() }
                    }
                    .transition(.scale.combined(with: .opacity))
                }
            } content: {
                list
            }
            .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { list }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 120)
            }
            .scrollDismissesKeyboard(.interactively)
            .purrRefreshable { await viewModel.refresh() }
            .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
        }
    }

    /// No conversations at all, rather than none matching.
    private var isBare: Bool {
        !viewModel.isLoading && viewModel.error == nil && viewModel.isEmpty && viewModel.inboxFilter == .all
            && viewModel.searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var unreadLine: String? {
        guard viewModel.hasLoaded else { return nil }
        return viewModel.totalUnread > 0 ? "\(viewModel.totalUnread) unread" : "All caught up"
    }

    /// What Purr says: the newest unread message, or that there's none.
    private var stageLine: String {
        guard let first = viewModel.filteredConversations.first(where: { $0.unreadCount > 0 }),
              viewModel.totalUnread > 0 else {
            if !viewModel.hasLoaded { return "One sec, checking the mail…" }
            return isBare ? "No mail yet. Play while we wait?" : "You've read every message."
        }
        let name = first.name.split(separator: " ").first.map(String.init) ?? first.name
        return "\(name) wrote: \u{201C}\(first.lastMessage)\u{201D}"
    }

    @ViewBuilder private var list: some View {
        if !viewModel.isLoading, viewModel.searchText.isEmpty, !viewModel.filteredConversations.isEmpty { peopleRow }
        if !isBare {
            MessageSearchField(text: $viewModel.searchText)
            MessageFilterTabs(viewModel: viewModel)
        }
        MessageListStates(viewModel: viewModel, showsPurr: !showsHeader)
        LazyVStack(spacing: 14) {
            ForEach(viewModel.filteredConversations) { conversation in
                Button { onOpen(conversation) } label: { card(conversation) }
                    .buttonStyle(SquishStyle(scale: 0.97))
                    .accessibilityAddTraits(conversation.id == selectedID ? .isSelected : [])
                    .task { await viewModel.loadMoreIfNeeded(currentItem: conversation) }
            }
        }
    }

    private var peopleRow: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(people.prefix(12)) { conversation in
                    Button { onOpen(conversation) } label: {
                        VStack(spacing: 4) {
                            ConversationAvatar(conversation: conversation, size: .large, highlightsUnread: true)
                            Text(conversation.name.split(separator: " ").first.map(String.init) ?? conversation.name)
                                .font(DS.Typography.brand(.caption, weight: conversation.unreadCount > 0 ? .bold : .medium))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(width: 72)
                    }
                    .buttonStyle(SquishStyle(scale: 0.92))
                    .accessibilityLabel("\(conversation.name)\(conversation.unreadCount > 0 ? ", \(conversation.unreadCount) unread" : "")")
                }
            }
            .padding(.horizontal, 1)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func card(_ conversation: Conversation) -> some View {
        let unread = conversation.unreadCount > 0
        let selected = conversation.id == selectedID
        return HStack(alignment: .top, spacing: 12) {
            ConversationAvatar(conversation: conversation)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(conversation.name)
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .lineLimit(1)
                    if conversation.isPinned {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(DS.Colors.brandInk)
                    }
                    Spacer(minLength: 0)
                    Text(conversation.lastTime)
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(unread ? DS.Colors.brandInk : DS.Colors.textSecondary)
                }
                HStack(spacing: 6) {
                    InkChip(text: conversation.role.rawValue, style: conversation.role == .vendor ? .gold : .plain)
                    Text(conversation.context)
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    Text(conversation.lastMessage)
                        .font(DS.Typography.brand(.subheadline, weight: unread ? .semibold : .regular))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(SayShape(tail: .leading, radius: 16).fill(DS.Colors.surfaceRaised))
                        .overlay(SayShape(tail: .leading, radius: 16).stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)))
                        .padding(.leading, 10)
                    Spacer(minLength: 0)
                    if unread { PawUnreadBadge(count: conversation.unreadCount) }
                }
            }
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .padding(14)
        .inkPanel(radius: 20, lift: unread || selected ? .hot : .soft)
    }
}
