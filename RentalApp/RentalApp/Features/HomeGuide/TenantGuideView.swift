//
//  TenantGuideView.swift
//  RentalApp (Purrperty)
//
//  Home Guide — The tenant's guide: ask Purr about your home, or read it.
//  Purr looks in the guide first (on the phone), says "call 911" for
//  emergencies, and passes anything the guide doesn't cover to the
//  landlord.
//

import SwiftUI
import Observation
import OSLog

// MARK: - View model

@MainActor
@Observable
final class TenantGuideViewModel {

    let location: RequestLocation

    private(set) var state: LoadState<HomeGuide> = .idle
    var question = ""
    private(set) var isAsking = false
    private(set) var answer: HomeGuideAnswer?
    private(set) var askedQuestion: String?

    private let repository: HomeGuideRepositoryProtocol
    private let answerer: HomeGuideAnswerer

    init(location: RequestLocation, lifecycle: LifecycleServices) {
        self.location = location
        self.repository = lifecycle.homeGuide
        self.answerer = lifecycle.homeGuideAnswerer()
    }

    var canAsk: Bool {
        !isAsking && question.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && state.value != nil
    }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await repository.guide(propertyID: location.propertyID, unitID: location.unitID))
        } catch is CancellationError {
        } catch {
            AppLog.sync.failure("Tenant guide load failed", error: error)
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    func ask() async {
        guard canAsk, let guide = state.value else { return }
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        isAsking = true
        askedQuestion = text
        answer = nil
        let result = await answerer.answer(text, unitID: location.unitID, in: guide)
        answer = result
        question = ""
        isAsking = false
    }

    func clear() {
        answer = nil
        askedQuestion = nil
    }

    // MARK: Purr on stage

    var mood: PurrMood {
        if isAsking { return .assistantThinking }
        switch answer?.kind {
        case .fromGuide?, .fromPurr?: return .assistantAnswer
        case .urgent?: return .urgentIssue
        case .notFound?: return .assistantConfused
        case nil: return .assistantIdle
        }
    }

    var mark: EmotionMark? {
        switch answer?.kind {
        case .fromGuide?, .fromPurr?: .sparkles
        case .urgent?: .exclaim
        case .notFound?: .question
        case nil: nil
        }
    }
}

// MARK: - View

struct TenantGuideView: View {

    @State private var viewModel: TenantGuideViewModel
    /// Opens the conversation with the landlord.
    let onMessageLandlord: () -> Void

    @FocusState private var isTyping: Bool
    @Environment(\.feedback) private var feedback

    init(location: RequestLocation, container: AppContainer, onMessageLandlord: @escaping () -> Void) {
        _viewModel = State(initialValue: TenantGuideViewModel(location: location, lifecycle: container.lifecycle))
        self.onMessageLandlord = onMessageLandlord
    }

    var body: some View {
        MangaTabPage(
            title: "Home Guide",
            eyebrow: "\(viewModel.location.unitName) · \(viewModel.location.propertyName)".uppercased(),
            mood: viewModel.mood,
            mark: viewModel.mark,
            onRefresh: { await viewModel.load() }
        ) {
            bubble
        } trailing: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                askField
                if let answer = viewModel.answer {
                    answerCard(answer)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                switch viewModel.state {
                case .idle, .loading:
                    DSListSkeleton(rows: 3)
                case .failed(let error):
                    DSErrorView(error: error) { await viewModel.load() }
                case .loaded(let guide):
                    if guide.isEmpty {
                        DSEmptyState(icon: "book.pages", title: "No guide yet",
                                     message: "Your landlord hasn't written one. You can still ask: Purr passes your question on.",
                                     mood: .help)
                    } else {
                        sections(guide)
                    }
                }
            }
            .animation(DS.Motion.bouncy, value: viewModel.answer)
        }
        .task { await viewModel.load() }
    }

    // MARK: Purr's bubble

    @ViewBuilder
    private var bubble: some View {
        if viewModel.isAsking {
            ThinkBubble { Text("Looking in your guide…") }
        } else if let answer = viewModel.answer {
            switch answer.kind {
            case .urgent:
                ShoutBubble { Text("If anyone's in danger, call 911 now!") }
            case .fromGuide:
                SayBubble { Text("Found it in your guide!") }
            case .fromPurr:
                SayBubble { Text(answer.text ?? "Here's what your guide says.").lineLimit(5) }
            case .notFound:
                SayBubble { Text("That's not in your guide yet. I've passed it to your landlord.") }
            }
        } else {
            SayBubble { Text("Ask me about your home: Wi-Fi, garbage day, who to call.") }
        }
    }

    // MARK: Asking

    private var askField: some View {
        HStack(spacing: DS.Spacing.sm) {
            TextField("Ask Purr a question", text: $viewModel.question)
                .font(DS.Typography.brand(.body, weight: .medium))
                .submitLabel(.send)
                .focused($isTyping)
                .onSubmit(send)
                .padding(.horizontal, DS.Spacing.lg)
                .frame(height: 52)
                .inkPanel(radius: 14, lift: isTyping ? .hot : .soft, line: 2.5, drop: CGSize(width: 3, height: 4))

            Button(action: send) {
                Image(systemName: "paperplane.fill")
                    .font(DS.Typography.brandFixed(17, weight: .bold))
                    .foregroundStyle(DS.Colors.textOnBrand)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(viewModel.canAsk ? DS.Colors.brand : DS.Colors.textTertiary))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    .background(Circle().fill(DS.Ink.line).offset(x: 3, y: 4))
            }
            .buttonStyle(DSPressStyle(scale: 0.9))
            .disabled(!viewModel.canAsk)
            .accessibilityLabel("Ask")
        }
    }

    private func send() {
        guard viewModel.canAsk else { return }
        isTyping = false
        feedback?.play(.press)
        Task { await viewModel.ask() }
    }

    // MARK: Answer

    @ViewBuilder
    private func answerCard(_ answer: HomeGuideAnswer) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if let asked = viewModel.askedQuestion {
                Text("“\(asked)”")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            switch answer.kind {
            case .urgent:
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("Call 911 if anyone is hurt, or for fire or a gas smell. Then tell your landlord.")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Ink.line)
                    if let entry = answer.entry {
                        HomeGuideEntryCard(entry: entry, lift: .hot)
                    }
                    DSButton(title: "Message your landlord", icon: "bubble.left.and.bubble.right.fill",
                             variant: .destructive, isFullWidth: true, action: onMessageLandlord)
                }
            case .fromGuide, .fromPurr:
                if let entry = answer.entry {
                    HomeGuideEntryCard(entry: entry, lift: .hot)
                }
            case .notFound:
                DSButton(title: "Message your landlord", icon: "bubble.left.and.bubble.right.fill",
                         variant: .secondary, isFullWidth: true, action: onMessageLandlord)
            }
            Button("Clear") { viewModel.clear() }
                .font(DS.Typography.brand(.subheadline, weight: .semibold))
                .foregroundStyle(DS.Colors.brandInk)
        }
    }

    // MARK: The guide

    private func sections(_ guide: HomeGuide) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xl) {
            ForEach(guide.sections, id: \.section) { group in
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HomeGuideSectionHeader(section: group.section)
                    ForEach(group.entries) { entry in
                        HomeGuideEntryCard(entry: entry)
                    }
                }
            }
        }
    }
}
