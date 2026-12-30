//
//  AIAssistantView.swift
//  RentalApp (Purrperty)
//
//  AI Assistant — Copilot, which is Purr with his thinking cap on. He
//  gives the day's briefing from the stage, then waits for questions:
//  cards to tap or a line to type, answers below. What he'd do next, the
//  portfolio's health and what he's been up to follow, when there is any.
//

import SwiftUI

struct AIAssistantView: View {

    @Environment(AppRouter.self) private var router
    @State private var viewModel: AIAssistantViewModel
    @State private var draft = ""
    @FocusState private var isTyping: Bool
    /// A question brought from elsewhere, asked once on arrival.
    private let question: String?

    /// Builds against the app's shared graph.
    init(question: String? = nil) {
        self.init(question: question, container: .shared)
    }

    init(question: String?, container: AppContainer) {
        self.question = question
        _viewModel = State(initialValue: AIAssistantViewModel(
            copilot: container.copilot,
            notifications: container.notifications
        ))
    }

    var body: some View {
        ZStack {
            DSAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: DS.Spacing.lg) {
                    stage

                    switch viewModel.phase {
                    case .analyzing, .briefing:
                        EmptyView()

                    case .ready:
                        if viewModel.turns.isEmpty { questions } else { conversation }
                        readyContent

                    case .failed(let error):
                        VStack(spacing: DS.Spacing.md) {
                            Text(error.errorDescription ?? "Something went wrong.")
                                .font(DS.Typography.brand(.callout))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .multilineTextAlignment(.center)
                            SakugaButton(title: "Try Again") { Task { await viewModel.retry() } }
                        }
                    }
                }
                .padding(DS.Spacing.lg)
                .animation(DS.Motion.smooth, value: viewModel.phase)
            }
        }
        .navigationTitle("Copilot")
        .navigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .navigationBarTitleDisplayMode(.large)
        .safeAreaInset(edge: .bottom) {
            if viewModel.phase == .ready { composer }
        }
        .task {
            await viewModel.start()
            if let question { viewModel.ask(question) }
        }
        .refreshable { await viewModel.refresh() }
    }

    // MARK: Conversation

    /// What's been asked here, each answer under its question.
    @ViewBuilder
    private var conversation: some View {
        if !viewModel.turns.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                ForEach(viewModel.turns) { turn in
                    CopilotTurnView(turn: turn) { viewModel.retry(turn) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    /// Starters, as cards: the quickest way in.
    private var questions: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Ask me")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 16) {
                ForEach(Array(zip(AIAssistantViewModel.suggestions, Self.looks)), id: \.0) { suggestion, look in
                    Button { send(suggestion) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            IconTile(symbol: look.symbol, accent: look.accent, size: 42)
                            Text(suggestion)
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2, reservesSpace: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .inkPanel(radius: 18)
                    }
                    .buttonStyle(SquishStyle(scale: 0.95))
                }
            }
        }
    }

    /// A tile for each starter question, in their order.
    private static let looks: [(symbol: String, accent: DSAccent)] = [
        ("dollarsign", .gold), ("flame.fill", .cherry), ("door.left.hand.open", .sky), ("calendar.badge.clock", .blush),
    ]

    private func title(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    /// The question box.
    private var composer: some View {
        let isBlank = draft.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about rent, repairs or leases", text: $draft, axis: .vertical)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(1...4)
                .focused($isTyping)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .inkPanel(radius: 20, lift: isTyping ? .hot : .ink, drop: CGSize(width: 3, height: 4))
            InkIconButton(symbol: "arrow.up", label: "Ask", isHot: !isBlank) { send(draft) }
                .disabled(isBlank || viewModel.isAsking)
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background {
            DS.Colors.background
                .overlay(alignment: .top) { Rectangle().fill(DS.Ink.line).frame(height: 2) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func send(_ text: String) {
        viewModel.ask(text)
        draft = ""
        isTyping = false
    }

    // MARK: Stage

    /// Purr, thinking or telling: the briefing types itself in his bubble.
    private var stage: some View {
        PurrPlayStage(mood: stageMood, mark: stageMark, game: .ideas, purrSize: stageSize) {
            SayBubble {
                switch viewModel.phase {
                case .analyzing: Text("Hmm, let me read everything…")
                case .failed: Text("I lost my notes!")
                case .briefing, .ready: Text(viewModel.typedBriefing.isEmpty ? "…" : viewModel.typedBriefing)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
    }

    /// Smaller once there's more to read: a long briefing, or answers.
    private var stageSize: CGFloat {
        viewModel.turns.isEmpty ? (viewModel.healthFactors.isEmpty ? 176 : 150) : 140
    }

    private var stageMood: PurrMood {
        if case .failed = viewModel.phase { return .assistantConfused }
        if viewModel.phase == .analyzing || viewModel.isWorking || viewModel.isAsking { return .assistantThinking }
        return viewModel.phase == .briefing ? .assistantAnswer : .assistantIdle
    }

    private var stageMark: EmotionMark? {
        if case .failed = viewModel.phase { return .scribble }
        return viewModel.isAsking || viewModel.phase == .analyzing ? .question : nil
    }

    // MARK: Ready Content

    @ViewBuilder
    private var readyContent: some View {
        // What he'd do next. Nothing to do is good news, in one line.
        if viewModel.actions.isEmpty {
            HStack(spacing: 12) {
                IconTile(symbol: "checkmark", accent: .mint, size: 40, lifts: false)
                Text("Nothing needs you right now.")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .inkPanel(radius: 20)
        } else {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                title("I'd do this next")
                ForEach(Array(viewModel.actions.enumerated()), id: \.element.id) { index, action in
                    AIActionCard(
                        action: action,
                        onAccept: { viewModel.accept(action) },
                        onDismiss: { viewModel.dismiss(action) }
                    )
                    .dsEntrance(index: index)
                }
            }
            .animation(DS.Motion.smooth, value: viewModel.actions.map(\.id))
        }

        // Quick actions, when Copilot has something to offer.
        if !viewModel.quickActions.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                title("Quick jobs")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.sm) {
                        ForEach(viewModel.quickActions) { quickAction in
                            Button {
                                viewModel.run(quickAction)
                            } label: {
                                HStack(spacing: DS.Spacing.xs + 2) {
                                    Image(systemName: quickAction.icon)
                                        .font(DS.Typography.brandFixed(12, weight: .semibold))
                                    Text(quickAction.title)
                                        .font(DS.Typography.brandFixed(12.5, weight: .semibold))
                                }
                                .foregroundStyle(DS.Colors.textPrimary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .inkPanel(radius: 14, line: 2.5, drop: CGSize(width: 2, height: 3))
                            }
                            .buttonStyle(DSPressStyle(scale: 0.93))
                            .disabled(viewModel.isWorking)
                        }
                    }
                    .padding(.horizontal, 1)
                    .padding(.bottom, 4)
                }
                .scrollClipDisabled()

                if viewModel.isWorking {
                    Text("On it…")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .dsEntrance(index: 1)
        }

        // Portfolio health, once there is a portfolio to score.
        if !viewModel.healthFactors.isEmpty {
            AIHealthCard(score: viewModel.healthScore, factors: viewModel.healthFactors)
                .dsEntrance(index: 2)
        }

        // Insights, once there's a portfolio to read.
        if !viewModel.healthFactors.isEmpty {
            AIInsightPanel(
                title: "Maintenance Insights",
                icon: DS.Icons.maintenance,
                rows: viewModel.maintenanceInsights
            )
            .dsEntrance(index: 3)

            AIInsightPanel(
                title: "Lease Insights",
                icon: DS.Icons.lease,
                rows: viewModel.leaseInsights
            )
            .dsEntrance(index: 4)
        }

        // What he's been up to, once he's been up to something.
        if !viewModel.activity.isEmpty {
            InkBannerCard(title: "What I've done", lift: .soft) {
                VStack(spacing: DS.Spacing.md) {
                    ForEach(viewModel.activity) { entry in
                        AIActivityRow(entry: entry)
                    }
                }
            }
            .dsEntrance(index: 5)
            .animation(DS.Motion.smooth, value: viewModel.activity.map(\.id))
        }
    }
}

// MARK: - Previews

#Preview("AI Assistant") {
    RootNavigationView()
}
