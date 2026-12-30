//
//  SearchDesk.swift
//  RentalApp (Purrperty)
//
//  Search — The Search tab's screen, drawn the manga way: Purr on stage
//  says how the search is going, the field sits under him, four "Jump to"
//  panels carry live counts, and results land in a panel per kind. Its
//  parts (field, rows, chips, states) live here too.
//

import SwiftUI

// MARK: - Shared parts

extension SearchFilter {
    var icon: String {
        switch self {
        case .vacant: "door.left.hand.open"
        case .urgent: "flame.fill"
        case .expiring: "calendar.badge.clock"
        case .overdue: "dollarsign"
        }
    }

    var accent: DSAccent {
        switch self {
        case .vacant: .sky
        case .urgent: .cherry
        case .expiring: .gold
        case .overdue: .blush
        }
    }

    var title: String {
        switch self {
        case .vacant: "Empty units"
        case .urgent: "Urgent repairs"
        case .expiring: "Leases ending"
        case .overdue: "Rent overdue"
        }
    }
}

extension GlobalSearchViewModel {
    /// How Purr looks at what's happening in the field.
    var purrMood: PurrMood {
        switch presentation {
        case .suggestions: .searching
        case .tooShort: .typing
        case .searching: .assistantThinking
        case .results: .assistantAnswer
        case .noResults: .noResults
        case .failed: .error
        }
    }

    /// What Purr says about the search, in his bubble.
    var stageLine: String {
        switch presentation {
        case .suggestions: "Who or what are we looking for?"
        case .tooShort: "Two letters or more."
        case .searching: "Looking…"
        case .results: totalCount == 1 ? "Found 1!" : "Found \(totalCount)!"
        case .noResults: "Nothing called \u{201C}\(text.trimmingCharacters(in: .whitespaces))\u{201D}."
        case .failed: "I couldn't search just now."
        }
    }

    var stageMark: EmotionMark {
        switch presentation {
        case .results: .sparkles
        case .failed: .scribble
        default: .question
        }
    }

    /// Kinds with at least one match, in display order.
    var matchedKinds: [SearchKind] {
        SearchKind.allCases.filter { (counts[$0] ?? 0) > 0 }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

/// The search field in the app's type: a rounded capsule, the brand font,
/// a clear button.
struct PurrSearchField: View {
    @Binding var text: String
    var prompt = "Homes, tenants, units, repairs"
    var isFocused: FocusState<Bool>.Binding
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(DS.Typography.brandFixed(17, weight: .bold))
                .foregroundStyle(DS.Colors.brandInk)
            TextField(prompt, text: $text)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .frame(minHeight: 56)
        .inkPanel(radius: 18, lift: isFocused.wrappedValue ? .hot : .ink)
    }
}

enum SearchText {
    /// The server marks matched terms with « and »; they're shown bold in
    /// the primary colour.
    static func highlighted(_ headline: String) -> AttributedString {
        var output = AttributedString()
        var isMatch = false
        for segment in headline.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "«" || $0 == "»" }) {
            var piece = AttributedString(String(segment))
            if isMatch {
                piece.inlinePresentationIntent = .stronglyEmphasized
                piece.foregroundColor = DS.Colors.textPrimary
            }
            output.append(piece)
            isMatch.toggle()
        }
        return output
    }
}

/// Opens a result when it has a screen; shows it plainly when it doesn't.
struct SearchResultLink<Label: View>: View {
    let result: SearchResult
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let route = result.route {
            NavigationLink(value: route) { label() }
                .buttonStyle(SquishStyle(scale: 0.98))
        } else {
            label()
                .opacity(0.7)
                .accessibilityHint("Not available yet")
        }
    }
}

/// A result as a row: the kind's token, the title, where, and the match.
struct SearchResultRow: View {
    let result: SearchResult
    var showsKind = false

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: result.kind.icon, accent: result.kind.accent, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(result.title)
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(1)
                    if showsKind {
                        Text(result.kind.singular)
                            .font(DS.Typography.brand(.caption2, weight: .bold))
                            .foregroundStyle(result.kind.accent.ink)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(result.kind.accent.tint, in: Capsule())
                    }
                }
                if let subtitle = result.subtitle {
                    Text(subtitle)
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                if !result.headline.isEmpty {
                    Text(SearchText.highlighted(result.headline))
                        .font(DS.Typography.brand(.footnote))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if result.route != nil {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// What to do when a search finds nothing or fails. Purr, on stage,
/// already says what happened.
struct SearchStateView: View {
    let viewModel: GlobalSearchViewModel

    var body: some View {
        VStack(spacing: 10) {
            switch viewModel.presentation {
            case .noResults:
                line(viewModel.scope.first.map { "Nothing in \($0.label) matches. Try everything instead." } ?? "Check the spelling or try a shorter word.")
                if !viewModel.scope.isEmpty {
                    action("Search everything") { viewModel.setScope(nil) }
                }
            case .failed(let error):
                line(error.errorDescription ?? "Something went wrong.")
                action("Try again") { Task { await viewModel.retry() } }
            case .searching:
                ProgressView()
            case .tooShort, .suggestions, .results:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(DS.Typography.brand(.subheadline)).foregroundStyle(DS.Colors.textSecondary).multilineTextAlignment(.center)
    }

    private func action(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run)
            .font(DS.Typography.brand(.subheadline, weight: .semibold))
            .foregroundStyle(DS.Colors.textOnBrand)
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(DS.Colors.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 3))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.line).offset(x: 3, y: 4))
            .buttonStyle(SquishStyle(scale: 0.94))
    }
}

/// "All" and each kind that matched, with how many, as the app's eared
/// tabs.
struct SearchScopeChips: View {
    let viewModel: GlobalSearchViewModel

    var body: some View {
        let kinds = viewModel.matchedKinds
        if kinds.count > 1 || !viewModel.scope.isEmpty {
            SakugaTabs(
                titles: ["All"] + kinds.map { "\($0.label) \(viewModel.counts[$0] ?? 0)" },
                selection: Binding(
                    get: { viewModel.scope.first.flatMap { kinds.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 },
                    set: { viewModel.setScope($0 == 0 ? nil : kinds[$0 - 1]) }
                )
            )
            .padding(.top, 14)
            .padding(.trailing, 5)
        }
    }
}

/// Fetches the next page when it scrolls into view.
struct SearchLoadMore: View {
    let viewModel: GlobalSearchViewModel

    var body: some View {
        if viewModel.hasMore || viewModel.isLoadingMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding()
                .task { await viewModel.loadMore() }
        }
    }
}

// MARK: - Desk

/// The Search tab: Purr on stage, the field under him, then "Jump to"
/// panels and recents, or results in a panel per kind.
struct SearchDesk: View {
    @Bindable var viewModel: GlobalSearchViewModel
    @FocusState private var isFocused: Bool

    /// Nothing typed and nothing counted: Purr has the page to himself.
    private var isBare: Bool {
        viewModel.presentation == .suggestions && !isFocused
            && viewModel.filterCounts.count == SearchFilter.allCases.count && viewModel.filterCounts.values.allSatisfy { $0 == 0 }
    }

    var body: some View {
        // While typing, results need the room Purr's stage takes.
        MangaTabPage(title: "Search", mood: viewModel.purrMood, mark: viewModel.stageMark, game: .clues, isRoomy: isBare,
                     hidesStage: isFocused && !viewModel.text.isEmpty) {
            SayBubble { Text(viewModel.stageLine).contentTransition(.opacity) }
                .overlay(alignment: .topTrailing) {
                    if viewModel.presentation == .results {
                        SFXText(text: "FOUND!", size: 20, tilt: 8).offset(x: 30, y: -16)
                            .transition(.scale(scale: 1.8).combined(with: .opacity))
                    }
                }
        } content: {
            PurrSearchField(text: $viewModel.text, isFocused: $isFocused) { viewModel.commitToRecents() }
                .padding(.top, -10)

            switch viewModel.presentation {
            case .suggestions:
                suggestions
            case .results:
                SearchScopeChips(viewModel: viewModel)
                ForEach(viewModel.groups, id: \.kind) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(group.kind.label)
                                .font(DS.Typography.brand(.headline, weight: .bold))
                            Spacer()
                            Text("\(viewModel.counts[group.kind] ?? group.results.count)")
                                .font(DS.Typography.brand(.subheadline, weight: .bold))
                                .foregroundStyle(DS.Colors.brandInk)
                        }
                        .foregroundStyle(DS.Colors.textPrimary)
                        .padding(.bottom, 4)
                        ForEach(group.results) { result in
                            SearchResultLink(result: result) { SearchResultRow(result: result) }
                            if result.id != group.results.last?.id {
                                Rectangle().fill(DS.Ink.tone).frame(height: 2)
                            }
                        }
                    }
                    .padding(16)
                    .inkPanel(radius: 20)
                }
                SearchLoadMore(viewModel: viewModel)
            default:
                SearchStateView(viewModel: viewModel)
            }
        }
        .animation(DS.Motion.smooth, value: viewModel.presentation)
        .task { await viewModel.loadFilterCounts() }
    }

    @ViewBuilder private var suggestions: some View {
        Text("Jump to")
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
            .padding(.top, 4)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(SearchFilter.allCases) { filter in
                let count = viewModel.filterCounts[filter]
                let needsYou = filter == .urgent && (count ?? 0) > 0
                Button { viewModel.apply(filter.suggestion) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            IconTile(symbol: filter.icon, accent: filter.accent, size: 44, isPlain: filter.accent == .sky)
                            Spacer(minLength: 0)
                            if let count {
                                Text(count, format: .number)
                                    .font(DS.Typography.brandFixed(32, weight: .bold))
                                    .foregroundStyle(DS.Colors.textPrimary)
                                    .contentTransition(.numericText())
                            }
                        }
                        Text(filter.title)
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .inkPanel(radius: 18, lift: needsYou ? .hot : .soft)
                }
                .buttonStyle(SquishStyle(scale: 0.95))
                .accessibilityLabel(count.map { "\(filter.title), \($0)" } ?? filter.title)
            }
        }
        if !viewModel.recents.recents.isEmpty {
            HStack {
                Text("Recent")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer()
                Button("Clear") { viewModel.recents.clear() }
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .frame(minHeight: 44)
            }
            .padding(.top, 4)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(viewModel.recents.recents, id: \.self) { recent in
                        HStack(spacing: 4) {
                            Button(recent) {
                                viewModel.apply(.init(id: "recent:\(recent)", text: recent, subtitle: nil, source: .recent))
                            }
                            .font(DS.Typography.brand(.subheadline, weight: .semibold))
                            .foregroundStyle(DS.Colors.textPrimary)
                            Button("Remove \(recent)", systemImage: "xmark") { viewModel.recents.remove(recent) }
                                .labelStyle(.iconOnly)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .frame(width: 28, height: 28)
                        }
                        .padding(.leading, 14).padding(.trailing, 4)
                        .frame(minHeight: 40)
                        .background(DS.Colors.surfaceRaised, in: Capsule())
                        .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}
