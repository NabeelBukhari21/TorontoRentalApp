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

    @State private var openTopic: Domain.HomeGuideEntry.Section?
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
            game: .clues,
            isRoomy: true,
            onRefresh: { await viewModel.load() }
        ) {
            bubble
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                askField
                if let answer = viewModel.answer {
                    // The answer has the page to itself; the topics come back
                    // with "Ask something else".
                    answerCard(answer)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                } else {
                switch viewModel.state {
                case .idle, .loading:
                    DSListSkeleton(rows: 3)
                case .failed(let error):
                    DSErrorView(error: error) { await viewModel.load() }
                case .loaded(let guide):
                    if guide.isEmpty {
                        Text("Your landlord hasn't written a guide yet. Ask anyway: I'll pass it on.")
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                    } else {
                        topics(guide)
                    }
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
            SayBubble { Text("Wi-Fi? Garbage day? I know it all.") }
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
            if answer.kind == .urgent {
                Text("Call 911 if anyone is hurt, or for fire or a gas smell. Then tell your landlord.")
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
            }
            if let entry = answer.entry { HomeGuideEntryCard(entry: entry, lift: .hot) }
            HStack(spacing: 16) {
                InkTile(symbol: "magnifyingglass", accent: .gold, title: "Ask something else") {
                    viewModel.clear()
                    isTyping = true
                }
                InkTile(symbol: "bubble.left.and.bubble.right.fill", accent: answer.kind == .urgent ? .cherry : .sky,
                        title: "Message landlord", action: onMessageLandlord)
            }
        }
    }

    // MARK: The guide

    /// A picture per topic; the one you tap opens above them, in view.
    private func topics(_ guide: HomeGuide) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let open = guide.sections.first(where: { $0.section == openTopic }) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    ForEach(open.entries) { HomeGuideEntryCard(entry: $0, lift: .hot) }
                }
                .id(open.section)
                .transition(.scale(scale: 0.94, anchor: .top).combined(with: .opacity))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 16) {
                ForEach(guide.sections, id: \.section) { group in
                    InkTile(symbol: group.section.symbol, accent: accent(group.section), title: group.section.title, isOn: openTopic == group.section) {
                        feedback?.play(.tap)
                        withAnimation(DS.Motion.bouncy) { openTopic = openTopic == group.section ? nil : group.section }
                    }
                }
            }
        }
    }

    private func accent(_ section: Domain.HomeGuideEntry.Section) -> DSAccent {
        switch section {
        case .emergency: .cherry
        case .internet, .utilities, .contacts: .sky
        case .garbage, .moveOut: .mint
        case .appliances, .welcome, .rules: .gold
        case .parking, .other, .unknown: .blush
        }
    }
}
