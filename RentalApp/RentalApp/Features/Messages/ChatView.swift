//
//  ChatView.swift
//  RentalApp (Purrperty)
//
//  Messages — The thread. Glass chat header with live status,
//  animated bubbles, typing indicator, and a floating composer.
//  Works pushed (iPhone) or embedded in the iPad split layout.
//

import SwiftUI

/// Who the thread is shown to.
enum ChatPerspective: Equatable {
    /// Staff in the management app: the header shows the tenant or vendor.
    case staff
    /// A tenant or vendor in their portal: the header shows the
    /// organization they deal with.
    case counterpart(otherName: String, context: String)
}

struct ChatView: View {

    let conversationID: String
    let isEmbedded: Bool
    let perspective: ChatPerspective

    @Environment(\.dismiss) private var dismiss
    @Environment(\.container) private var container
    @State private var viewModel: ChatViewModel
    @FocusState private var composerFocused: Bool
    @State private var startingRepair: RepairPrefill?

    /// Builds against the app's shared graph.
    init(
        conversationID: String,
        isEmbedded: Bool = false,
        perspective: ChatPerspective = .staff
    ) {
        self.init(
            conversationID: conversationID,
            isEmbedded: isEmbedded,
            perspective: perspective,
            container: .shared
        )
    }

    init(
        conversationID: String,
        isEmbedded: Bool = false,
        perspective: ChatPerspective = .staff,
        container: AppContainer
    ) {
        self.conversationID = conversationID
        self.isEmbedded = isEmbedded
        self.perspective = perspective
        let viewer: MessageSender = if case .counterpart = perspective { .counterpart } else { .staff }
        _viewModel = State(initialValue: ChatViewModel(
            conversationID: conversationID,
            repository: container.messages,
            viewer: viewer,
            sync: container.sync
        ))
    }

    /// Viewed from a portal rather than the management app.
    private var isCounterpart: Bool {
        if case .counterpart = perspective { true } else { false }
    }

    /// The other person in the thread, as this viewer sees it.
    private func otherName(_ conversation: Conversation) -> String {
        if case .counterpart(let otherName, _) = perspective { otherName } else { conversation.name }
    }

    private func otherContext(_ conversation: Conversation) -> String {
        if case .counterpart(_, let context) = perspective { context } else { conversation.context }
    }

    private var conversation: Conversation? { viewModel.conversation }
    private var messages: [ChatMessage] { viewModel.messages }
    private var isTyping: Bool { viewModel.isTyping }

    var body: some View {
        ZStack {
            if !isEmbedded {
                DSAmbientBackground()
            }

            if let conversation {
                VStack(spacing: 0) {
                    chatHeader(conversation)

                    messageList(conversation)

                    if let suggestion = viewModel.repairSuggestion {
                        PurrRepairOffer(prefill: suggestion) {
                            startingRepair = suggestion.at(conversation.context)
                            viewModel.dismissSuggestion()
                        } onDismiss: {
                            withAnimation(DS.Motion.smooth) { viewModel.dismissSuggestion() }
                        }
                    }

                    composer
                }
            } else {
                DSEmptyState(
                    icon: DS.Icons.messages,
                    title: "Conversation not found",
                    message: "This thread may have been removed.",
                    mood: .notFound
                )
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .animation(DS.Motion.smooth, value: viewModel.repairSuggestion)
        .sheet(item: $startingRepair) { prefill in
            NewMaintenanceRequestView(container: container, prefill: prefill)
        }
        .task { await viewModel.load() }
        // Scoped reload rather than appending the decoded row.
        //
        // `ChatMessage.id` is a locally generated UUID rather than the
        // database row id, so an appended live message and the same message
        // refetched later would not deduplicate — the thread would show it
        // twice. Reloading one conversation is cheap, and the topic's 40ms
        // coalesce window keeps it feeling immediate. Giving ChatMessage a
        // server-derived id is the change that unlocks true append.
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .messages) {
                await viewModel.refresh()
            }
        }
    }

    // MARK: Header

    private func chatHeader(_ conversation: Conversation) -> some View {
        HStack(spacing: DS.Spacing.md) {
            // A portal's thread is a tab root: there's nothing to go back to.
            if !isEmbedded && !isCounterpart {
                InkIconButton(symbol: "chevron.left", label: "Back") { dismiss() }
            }

            DSAvatar(
                name: otherName(conversation),
                size: .medium,
                status: !isCounterpart && conversation.isOnline ? .success : nil
            )
            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))

            VStack(alignment: .leading, spacing: 1) {
                Text(otherName(conversation))
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(1)

                Group {
                    if isTyping {
                        HStack(spacing: 3) {
                            Text("typing")
                            TimelineView(.animation(minimumInterval: 0.4)) { context in
                                let dots = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 4
                                Text(String(repeating: ".", count: dots))
                                    .frame(width: 12, alignment: .leading)
                            }
                        }
                        .foregroundStyle(DS.Colors.brand)
                    } else {
                        Text(!isCounterpart && conversation.isOnline ? "Online · \(conversation.context)" : otherContext(conversation))
                            .foregroundStyle(DS.Colors.textTertiary)
                    }
                }
                .font(DS.Typography.brandFixed(11.5, weight: .medium))
                .animation(DS.Motion.gentle, value: isTyping)
            }

            Spacer()
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.vertical, DS.Spacing.md)
        .background(DS.Colors.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Ink.line).frame(height: 2.5)
        }
    }

    // MARK: Message List

    private func messageList(_ conversation: Conversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: DS.Spacing.md) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        VStack(spacing: DS.Spacing.md) {
                            if let separator = message.showsDateSeparator {
                                ChatDateSeparator(text: separator)
                            }

                            ChatBubble(message: message, senderName: otherName(conversation))
                                .dsEntrance(index: min(index, 8))
                        }
                        .id(message.id)
                    }

                    if isTyping {
                        TypingIndicatorBubble(senderName: otherName(conversation))
                            .id("typing-indicator")
                    }

                    // A portal's thread is often a line or two: Purr plays in
                    // the room that's left.
                    if isCounterpart, messages.count < 5, !isTyping {
                        PurrPlayStage(mood: .inbox, game: .letters, purrSize: 190) {
                            SayBubble { Text("Write something! I'll run it over.") }
                        }
                        .padding(.top, DS.Spacing.lg)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(DS.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in
                withAnimation(DS.Motion.smooth) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: isTyping) { _, typing in
                if typing {
                    withAnimation(DS.Motion.smooth) {
                        proxy.scrollTo("thread-bottom", anchor: .bottom)
                    }
                }
            }
            .onAppear {
                proxy.scrollTo("thread-bottom", anchor: .bottom)
            }
        }
    }

    // MARK: Composer

    private var composer: some View {
        @Bindable var viewModel = viewModel

        return HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
            // Attach menu.
            Menu {
                Button {
                    Task { await viewModel.sendAttachment(.photo(paletteIndex: Int.random(in: 0..<6))) }
                } label: {
                    Label("Photo", systemImage: "photo.fill")
                }

                Button {
                    Task { await viewModel.sendAttachment(.document(name: "Document.pdf", size: "240 KB")) }
                } label: {
                    Label("Document", systemImage: "doc.fill")
                }
            } label: {
                Image(systemName: DS.Icons.add)
                    .font(DS.Typography.brandFixed(17, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Ink.paper))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
            }
            .accessibilityLabel("Add attachment")

            // Input.
            HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
                TextField("Message…", text: $viewModel.draft, axis: .vertical)
                    .font(DS.Typography.brandFixed(14.5, weight: .regular))
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.sm + 2)
            }
            .inkPanel(radius: 20, lift: composerFocused ? .hot : .flat, line: 2.5, drop: CGSize(width: 3, height: 4))
            .animation(DS.Motion.gentle, value: composerFocused)

            // Send: there whenever you're typing; dimmed until there's something to send.
            Button {
                Task { await viewModel.send() }
            } label: {
                Image(systemName: "arrow.up")
                    .font(DS.Typography.brandFixed(16, weight: .bold))
                    .foregroundStyle(viewModel.canSend ? DS.Colors.textOnBrand : DS.Colors.textSecondary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(viewModel.canSend ? DS.Colors.brand : DS.Ink.paper))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3).opacity(viewModel.canSend ? 1 : 0))
            }
            .buttonStyle(DSPressStyle(scale: 0.85))
            .disabled(!viewModel.canSend)
            .accessibilityLabel("Send")
        }
        .animation(DS.Motion.bouncy, value: viewModel.canSend)
        .overlay(alignment: .topTrailing) {
            SentBurst(count: viewModel.sentCount).offset(x: -4, y: -34)
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.vertical, DS.Spacing.md)
        .background(DS.Colors.background)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Ink.line).frame(height: 2.5)
        }
    }
}

// MARK: - Previews

#Preview("Chat") {
    NavigationStack {
        ChatView(conversationID: "sarah-chen")
    }
    .environment(AppRouter())
}
