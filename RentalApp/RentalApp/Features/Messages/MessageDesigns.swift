//
//  MessageDesigns.swift
//  RentalApp (Purrperty)
//
//  Messages — Three designs for the conversation list, being compared, on
//  the same `ConversationListViewModel` as the current one:
//    1. Cards: a rounded card per conversation, role colours, paw badges.
//    2. Triage: unread threads first, then pinned, then everyone else.
//    3. Bubbles: people across the top, each thread's last word as a
//       speech bubble.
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
        DSAvatar(name: conversation.name, size: size, status: conversation.isOnline ? .success : nil)
            .padding(3)
            .overlay(
                Circle().strokeBorder(
                    unread
                        ? AnyShapeStyle(LinearGradient(colors: [DS.Colors.brand, DS.Colors.accentGold], startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(conversation.role.accent.fill.opacity(0.6)),
                    lineWidth: unread ? 3 : 2
                )
            )
    }
}

/// How many unread, on a little paw.
struct PawUnreadBadge: View {
    let count: Int

    var body: some View {
        ZStack {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 26))
                .foregroundStyle(DS.Colors.brand)
            Text(count, format: .number)
                .font(DS.Typography.brandFixed(11))
                .foregroundStyle(DS.Colors.textOnBrand)
                .offset(y: 3)
        }
        .accessibilityLabel("\(count) unread")
    }
}

/// The role filter, as chips with a count each.
struct MessageFilterChips: View {
    let viewModel: ConversationListViewModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", symbol: "tray.full.fill", isOn: viewModel.roleFilter == nil && !viewModel.unreadOnly) {
                    viewModel.roleFilter = nil
                    viewModel.unreadOnly = false
                }
                chip("Tenants", symbol: DS.Icons.tenant, isOn: viewModel.roleFilter == .tenant) {
                    viewModel.roleFilter = viewModel.roleFilter == .tenant ? nil : .tenant
                }
                chip("Vendors", symbol: DS.Icons.vendor, isOn: viewModel.roleFilter == .vendor) {
                    viewModel.roleFilter = viewModel.roleFilter == .vendor ? nil : .vendor
                }
                chip("Unread", symbol: "envelope.badge.fill", isOn: viewModel.unreadOnly) {
                    viewModel.unreadOnly.toggle()
                }
            }
            .padding(.horizontal, 1)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func chip(_ title: String, symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                Text(title)
            }
            .font(DS.Typography.brand(.subheadline, weight: .semibold))
            .foregroundStyle(isOn ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
            .padding(.horizontal, 14).frame(minHeight: 38)
            .background(Capsule().fill(isOn ? DS.Colors.brand : DS.Colors.surfaceRaised))
            .overlay(Capsule().strokeBorder(isOn ? .clear : DS.Colors.outline, lineWidth: 1))
        }
        .buttonStyle(SquishStyle(scale: 0.93))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The search field for conversations, in the app's type.
struct MessageSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .bold)).foregroundStyle(DS.Colors.textSecondary)
            TextField("Search people and messages", text: $text)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .autocorrectionDisabled()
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

/// Loading, failed or empty: shared by the three designs.
struct MessageListStates: View {
    let viewModel: ConversationListViewModel

    var body: some View {
        if viewModel.isLoading {
            DSListSkeleton(rows: 6)
        } else if let error = viewModel.error {
            DSErrorView(error: error) { await viewModel.retry() }
        } else if viewModel.isEmpty {
            VStack(spacing: 8) {
                PurrMascot(mood: .inboxEmpty, size: 120, isInteractive: false)
                Text("No conversations here")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text("Try another filter, or start one from a tenant's page.")
                    .font(DS.Typography.brand(.subheadline))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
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

// MARK: - 1 · Cards

struct MessagesCardsDesign: View {
    @Bindable var viewModel: ConversationListViewModel
    let onOpen: (Conversation) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                MessagesHeader(viewModel: viewModel)
                MessageSearchField(text: $viewModel.searchText)
                MessageFilterChips(viewModel: viewModel)
                MessageListStates(viewModel: viewModel)
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.filteredConversations) { conversation in
                        Button { onOpen(conversation) } label: { card(conversation) }
                            .buttonStyle(SquishStyle(scale: 0.97))
                            .task { await viewModel.loadMoreIfNeeded(currentItem: conversation) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
    }

    private func card(_ conversation: Conversation) -> some View {
        let unread = conversation.unreadCount > 0
        return HStack(alignment: .top, spacing: 12) {
            ConversationAvatar(conversation: conversation)
            VStack(alignment: .leading, spacing: 3) {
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
                    Text(conversation.role.rawValue)
                        .font(DS.Typography.brand(.caption2, weight: .bold))
                        .foregroundStyle(conversation.role.accent.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(conversation.role.accent.tint, in: Capsule())
                    Text(conversation.context)
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                HStack(alignment: .top) {
                    Text(conversation.lastMessage)
                        .font(DS.Typography.brand(.subheadline, weight: unread ? .semibold : .regular))
                        .foregroundStyle(unread ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if unread { PawUnreadBadge(count: conversation.unreadCount) }
                }
            }
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .padding(14)
        .background(unread ? DS.Colors.surfaceRaised : DS.Colors.surfaceRaised.opacity(0.7),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(unread ? DS.Colors.brand.opacity(0.35) : DS.Colors.outline, lineWidth: unread ? 1.5 : 1))
    }
}

// MARK: - 2 · Triage

struct MessagesTriageDesign: View {
    @Bindable var viewModel: ConversationListViewModel
    let onOpen: (Conversation) -> Void

    private var needsReply: [Conversation] { viewModel.filteredConversations.filter { $0.unreadCount > 0 } }
    private var pinned: [Conversation] { viewModel.filteredConversations.filter { $0.unreadCount == 0 && $0.isPinned } }
    private var rest: [Conversation] { viewModel.filteredConversations.filter { $0.unreadCount == 0 && !$0.isPinned } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MessagesHeader(viewModel: viewModel)
                MessageSearchField(text: $viewModel.searchText)
                MessageFilterChips(viewModel: viewModel)
                MessageListStates(viewModel: viewModel)

                if !viewModel.isLoading, viewModel.error == nil, !viewModel.isEmpty {
                    if needsReply.isEmpty {
                        HStack(spacing: 10) {
                            PurrMascot(mood: .allCaughtUp, size: 56, isInteractive: false).padding(-6)
                            Text("You've read every message.")
                                .font(DS.Typography.brand(.headline, weight: .semibold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(DSAccent.mint.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    } else {
                        sectionTitle("New messages", count: needsReply.count, accent: .cherry)
                        VStack(spacing: 10) {
                            ForEach(needsReply) { conversation in
                                Button { onOpen(conversation) } label: { waiting(conversation) }
                                    .buttonStyle(SquishStyle(scale: 0.97))
                            }
                        }
                    }
                    if !pinned.isEmpty {
                        sectionTitle("Pinned", count: pinned.count, accent: .gold)
                        compactList(pinned)
                    }
                    if !rest.isEmpty {
                        sectionTitle("Everyone else", count: rest.count, accent: .sky)
                        compactList(rest)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
    }

    private func sectionTitle(_ title: String, count: Int, accent: DSAccent) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            Text(count, format: .number)
                .font(DS.Typography.brandFixed(13))
                .foregroundStyle(accent.ink)
                .padding(.horizontal, 8).frame(minHeight: 22)
                .background(accent.tint, in: Capsule())
            Spacer()
        }
        .padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
    }

    /// An unread thread: its latest message in full.
    private func waiting(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ConversationAvatar(conversation: conversation, size: .small)
                VStack(alignment: .leading, spacing: 0) {
                    Text(conversation.name).font(DS.Typography.brand(.headline, weight: .bold)).lineLimit(1)
                    Text("\(conversation.role.rawValue) · \(conversation.context)")
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(conversation.lastTime)
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
            }
            Text(conversation.lastMessage)
                .font(DS.Typography.brand(.subheadline))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(conversation.role.accent.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack {
                Text(conversation.unreadCount == 1 ? "1 new message" : "\(conversation.unreadCount) new messages")
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
                Spacer()
                Label("Reply", systemImage: "arrowshape.turn.up.left.fill")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textOnBrand)
                    .padding(.horizontal, 14).frame(minHeight: 36)
                    .background(DS.Colors.brand, in: Capsule())
            }
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .padding(14)
        .dsSurface(cornerRadius: 24)
    }

    private func compactList(_ conversations: [Conversation]) -> some View {
        VStack(spacing: 0) {
            ForEach(conversations) { conversation in
                Button { onOpen(conversation) } label: {
                    HStack(spacing: 12) {
                        ConversationAvatar(conversation: conversation, size: .small)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(conversation.name)
                                .font(DS.Typography.brand(.subheadline, weight: .semibold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(1)
                            Text(conversation.lastMessage)
                                .font(DS.Typography.brand(.caption))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text(conversation.lastTime)
                            .font(DS.Typography.brand(.caption2))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.98))
                .task { await viewModel.loadMoreIfNeeded(currentItem: conversation) }
                if conversation.id != conversations.last?.id { Divider().padding(.leading, 52) }
            }
        }
        .padding(.horizontal, 14)
        .dsSurface(cornerRadius: 22)
    }
}

// MARK: - 3 · Bubbles

struct MessagesBubblesDesign: View {
    @Bindable var viewModel: ConversationListViewModel
    let onOpen: (Conversation) -> Void

    /// Across the top: unread first, then pinned, then whoever wrote last.
    private var people: [Conversation] {
        viewModel.filteredConversations.sorted { lhs, rhs in
            if (lhs.unreadCount > 0) != (rhs.unreadCount > 0) { return lhs.unreadCount > 0 }
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MessagesHeader(viewModel: viewModel)
                if !viewModel.isLoading, !viewModel.filteredConversations.isEmpty {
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
                MessageSearchField(text: $viewModel.searchText)
                MessageFilterChips(viewModel: viewModel)
                MessageListStates(viewModel: viewModel)
                LazyVStack(spacing: 14) {
                    ForEach(viewModel.filteredConversations) { conversation in
                        Button { onOpen(conversation) } label: { bubbleRow(conversation) }
                            .buttonStyle(SquishStyle(scale: 0.97))
                            .task { await viewModel.loadMoreIfNeeded(currentItem: conversation) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .animation(DS.Motion.smooth, value: viewModel.filteredConversations.map(\.id))
    }

    /// The avatar, and the last thing said in a bubble beside it.
    private func bubbleRow(_ conversation: Conversation) -> some View {
        let unread = conversation.unreadCount > 0
        return HStack(alignment: .bottom, spacing: 8) {
            ConversationAvatar(conversation: conversation, size: .medium)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(conversation.name)
                        .font(DS.Typography.brand(.subheadline, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(1)
                    Image(systemName: conversation.role.symbol)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(conversation.role.accent.ink)
                    Text(conversation.context)
                        .font(DS.Typography.brand(.caption2))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(conversation.lastTime)
                        .font(DS.Typography.brand(.caption2, weight: .semibold))
                        .foregroundStyle(unread ? DS.Colors.brandInk : DS.Colors.textSecondary)
                }
                HStack(alignment: .bottom, spacing: 6) {
                    Text(conversation.lastMessage)
                        .font(DS.Typography.brand(.subheadline, weight: unread ? .semibold : .regular))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(unread ? DS.Colors.surfaceRaised : conversation.role.accent.tint,
                                    in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 4,
                                                               bottomTrailingRadius: 18, topTrailingRadius: 18, style: .continuous))
                        .overlay(
                            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 4,
                                                   bottomTrailingRadius: 18, topTrailingRadius: 18, style: .continuous)
                                .strokeBorder(unread ? DS.Colors.brand.opacity(0.4) : .clear, lineWidth: 1.5)
                        )
                    if unread { PawUnreadBadge(count: conversation.unreadCount) }
                    Spacer(minLength: 0)
                }
            }
        }
        .contentShape(.rect)
    }
}
