//
//  ConversationListView.swift
//  RentalApp (Purrperty)
//
//  Messages — Conversation list. On iPhone rows push the chat;
//  on iPad (regular width) it becomes a Slack-style split layout
//  with the thread open beside the list.
//

import SwiftUI

struct ConversationListView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.container) private var container
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var viewModel: ConversationListViewModel

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: ConversationListViewModel(
            repository: container.messages,
            notifications: container.notifications
        ))
    }

    var body: some View {
        Group {
            if sizeClass == .regular {
                splitLayout
            } else {
                compactLayout
            }
        }
        .task { await viewModel.load() }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .conversations) {
                await viewModel.refresh()
            }
        }
    }

    // MARK: Compact (iPhone)

    private var compactLayout: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()
            MessagesInbox(viewModel: viewModel, onOpen: open)
                .toolbar(.hidden, for: .navigationBar)
        }
        .navigationTitle("Messages")
    }

    private func open(_ conversation: Conversation) {
        viewModel.open(conversation)
        router.push(.conversation(conversationID: conversation.id))
    }

    // MARK: Split (iPad)

    private var splitLayout: some View {
        ZStack {
            DSAmbientBackground()

            HStack(spacing: 0) {
                // List column.
                MessagesInbox(viewModel: viewModel, selectedID: viewModel.selectedConversationID, showsHeader: false) { conversation in
                    viewModel.open(conversation)
                    withAnimation(DS.Motion.smooth) {
                        viewModel.selectedConversationID = conversation.id
                    }
                }
                .padding(.top, DS.Spacing.sm)
                .frame(width: 380)

                Rectangle()
                    .fill(DS.Colors.outline)
                    .frame(width: 0.5)

                // Thread pane.
                if let selectedID = viewModel.selectedConversationID {
                    ChatView(conversationID: selectedID, isEmbedded: true)
                        .id(selectedID)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    emptyPane
                }
            }
        }
        .navigationTitle("Messages")
        .navigationSubtitle(viewModel.totalUnread > 0 ? "\(viewModel.totalUnread) unread" : "All caught up")
    }

    private var emptyPane: some View {
        VStack {
            Spacer()
            DSEmptyState(
                icon: DS.Icons.messages,
                title: "Pick a conversation",
                message: "Select a thread from the list to start messaging.",
                mood: .inbox
            )
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
