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
            .overlay(
                Circle().strokeBorder(
                    unread
                        ? AnyShapeStyle(LinearGradient(colors: [DS.Colors.brand, DS.Colors.accentGold], startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(conversation.role.accent.fill.opacity(0.6)),
                    lineWidth: unread ? 3 : 2
                )
            )
            // On top of the ring, sitting on its edge at the lower right,
            // so the ring never cuts through it.
            .overlay {
                if conversation.isOnline {
                    Circle()
                        .fill(DSAccent.mint.fill)
                        .overlay(Circle().strokeBorder(DS.Colors.surfaceRaised, lineWidth: 2.5))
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
        .frame(minHeight: 48)
        .background(DS.Colors.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Colors.outline, lineWidth: 1))
    }
}

/// Loading, failed or empty.
struct MessageListStates: View {
    let viewModel: ConversationListViewModel

    var body: some View {
        if viewModel.isLoading {
            DSListSkeleton(rows: 6)
        } else if let error = viewModel.error {
            DSErrorView(error: error) { await viewModel.retry() }
        } else if viewModel.isEmpty {
            VStack(spacing: 8) {
                PurrMascot(mood: mood, size: 120, isInteractive: false)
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

/// The big title with Purr and the unread count.
struct MessagesHeader: View {
    let viewModel: ConversationListViewModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Messages")
                    .font(DS.Typography.brand(34, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(viewModel.totalUnread > 0 ? "\(viewModel.totalUnread) unread" : "All caught up")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(viewModel.totalUnread > 0 ? DS.Colors.brandInk : DS.Colors.textSecondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            PurrMascot(mood: viewModel.totalUnread > 0 ? .newMessage : .allCaughtUp, size: 88, isInteractive: false)
                .padding(-8)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showsHeader { MessagesHeader(viewModel: viewModel) }
                if !viewModel.isLoading, viewModel.searchText.isEmpty, !viewModel.filteredConversations.isEmpty { peopleRow }
                MessageSearchField(text: $viewModel.searchText)
                MessageFilterTabs(viewModel: viewModel)
                MessageListStates(viewModel: viewModel)
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.filteredConversations) { conversation in
                        Button { onOpen(conversation) } label: { card(conversation) }
                            .buttonStyle(SquishStyle(scale: 0.97))
                            .accessibilityAddTraits(conversation.id == selectedID ? .isSelected : [])
                            .task { await viewModel.loadMoreIfNeeded(currentItem: conversation) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .purrRefreshable { await viewModel.refresh() }
        .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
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
        let bubble = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 16,
                                            bottomTrailingRadius: 16, topTrailingRadius: 16, style: .continuous)
        return HStack(alignment: .top, spacing: 12) {
            ConversationAvatar(conversation: conversation)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(conversation.name)
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .lineLimit(1)
                    if conversation.isPinned {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(DS.Colors.accentGold)
                    }
                    Spacer(minLength: 0)
                    Text(conversation.lastTime)
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(unread ? DS.Colors.brandInk : DS.Colors.textSecondary)
                }
                HStack(spacing: 6) {
                    Label(conversation.role.rawValue, systemImage: conversation.role.symbol)
                        .labelStyle(.titleAndIcon)
                        .font(DS.Typography.brand(.caption2, weight: .bold))
                        .foregroundStyle(conversation.role.accent.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(conversation.role.accent.tint, in: Capsule())
                    Text(conversation.context)
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                HStack(alignment: .bottom, spacing: 6) {
                    Text(conversation.lastMessage)
                        .font(DS.Typography.brand(.subheadline, weight: unread ? .semibold : .regular))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(conversation.role.accent.tint, in: bubble)
                    Spacer(minLength: 0)
                    if unread { PawUnreadBadge(count: conversation.unreadCount) }
                }
            }
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .padding(14)
        .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(selected || unread ? DS.Colors.brand.opacity(selected ? 0.8 : 0.35) : DS.Colors.outline,
                          lineWidth: selected || unread ? 1.5 : 1))
    }
}
