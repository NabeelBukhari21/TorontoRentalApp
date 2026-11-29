//
//  SearchDesk.swift
//  RentalApp (Purrperty)
//
//  Search — The Search tab's screen: Purr at the top reacting as you
//  type, four filter tiles and recent searches, then results in a card
//  per kind. Its parts (field, rows, chips, states) live here too.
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
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.Colors.brandInk)
            TextField(prompt, text: $text)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .frame(minHeight: 54)
        .background(DS.Colors.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(isFocused.wrappedValue ? DS.Colors.brand : DS.Colors.outline, lineWidth: isFocused.wrappedValue ? 2 : 1))
        .dsShadow(DS.Shadows.soft)
        .animation(DS.Motion.smooth, value: isFocused.wrappedValue)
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
            ClayToken(symbol: result.kind.icon, accent: result.kind.accent, size: 42)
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

/// Typing, searching, nothing found, or a failure, with Purr.
struct SearchStateView: View {
    let viewModel: GlobalSearchViewModel

    var body: some View {
        VStack(spacing: 10) {
            PurrMascot(mood: viewModel.purrMood, size: 120, isInteractive: false)
            switch viewModel.presentation {
            case .tooShort:
                title("Keep typing")
                line("Two letters or more.")
            case .searching:
                title("Looking…")
            case .noResults:
                title("Nothing called \u{201C}\(viewModel.text)\u{201D}")
                line(viewModel.scope.isEmpty ? "Check the spelling or try a shorter word." : "Nothing of this kind matches.")
                if !viewModel.scope.isEmpty {
                    Button("Search everything") { viewModel.setScope(nil) }
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.brandInk)
                }
            case .failed(let error):
                title("Couldn't search")
                line(error.errorDescription ?? "Something went wrong.")
                Button("Try again") { Task { await viewModel.retry() } }
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
            case .suggestions, .results:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 30)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(DS.Typography.brand(.title3, weight: .bold)).foregroundStyle(DS.Colors.textPrimary).multilineTextAlignment(.center)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(DS.Typography.brand(.subheadline)).foregroundStyle(DS.Colors.textSecondary).multilineTextAlignment(.center)
    }
}

/// "All" and each kind that matched, with how many.
struct SearchScopeChips: View {
    let viewModel: GlobalSearchViewModel

    var body: some View {
        if viewModel.matchedKinds.count > 1 || !viewModel.scope.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip("All", count: nil, kind: nil, accent: .cherry)
                    ForEach(viewModel.matchedKinds) { kind in
                        chip(kind.label, count: viewModel.counts[kind], kind: kind, accent: kind.accent)
                    }
                }
                .padding(.horizontal, 1)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private func chip(_ title: String, count: Int?, kind: SearchKind?, accent: DSAccent) -> some View {
        let isOn = kind == nil ? viewModel.scope.isEmpty : viewModel.scope.contains(kind!)
        return Button { viewModel.setScope(kind) } label: {
            HStack(spacing: 6) {
                Text(title)
                if let count {
                    Text(count, format: .number)
                        .font(DS.Typography.brandFixed(12))
                        .padding(.horizontal, 6).frame(minHeight: 20)
                        .background(Capsule().fill(isOn ? .white.opacity(0.25) : accent.tint))
                }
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

/// Purr at the top, reacting as you type; four filter tiles and your
/// recent searches; results in a card per kind.
struct SearchDesk: View {
    @Bindable var viewModel: GlobalSearchViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Search")
                            .font(DS.Typography.brand(34, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                        Text(headline)
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                    PurrMascot(mood: viewModel.purrMood, size: 92, isInteractive: false)
                        .padding(-8)
                }
                PurrSearchField(text: $viewModel.text, isFocused: $isFocused) { viewModel.commitToRecents() }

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
                                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                                    .foregroundStyle(group.kind.accent.ink)
                            }
                            .foregroundStyle(DS.Colors.textPrimary)
                            .padding(.bottom, 4)
                            ForEach(group.results) { result in
                                SearchResultLink(result: result) { SearchResultRow(result: result) }
                                if result.id != group.results.last?.id { Divider() }
                            }
                        }
                        .padding(16)
                        .dsSurface(cornerRadius: 24)
                    }
                    SearchLoadMore(viewModel: viewModel)
                default:
                    SearchStateView(viewModel: viewModel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(DS.Motion.smooth, value: viewModel.presentation)
    }

    private var headline: String {
        switch viewModel.presentation {
        case .results: viewModel.totalCount == 1 ? "1 result" : "\(viewModel.totalCount) results"
        default: "Find any home, tenant, unit or repair."
        }
    }

    @ViewBuilder private var suggestions: some View {
        Text("Jump to")
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(SearchFilter.allCases) { filter in
                Button { viewModel.apply(filter.suggestion) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        ClayToken(symbol: filter.icon, accent: filter.accent, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(filter.title)
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text(filter.subtitle)
                                .font(DS.Typography.brand(.caption))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(filter.accent.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(SquishStyle(scale: 0.95))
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
                        .overlay(Capsule().strokeBorder(DS.Colors.outline, lineWidth: 1))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}
