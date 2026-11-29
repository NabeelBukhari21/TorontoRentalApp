//
//  SearchDesigns.swift
//  RentalApp (Purrperty)
//
//  Search — Three designs for the Search tab, being compared, on the same
//  `GlobalSearchViewModel` as the system design:
//    1. Desk: Purr at the top reacting as you type, filter tiles, cards.
//    2. Shelves: results as shelves per kind you swipe through.
//    3. Spotlight: one big line to type in, one list, a tag on each result.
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

// MARK: - 1 · Desk

/// Purr at the top, reacting as you type; four filter tiles and your
/// recent searches; results in a card per kind.
struct SearchDeskDesign: View {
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

// MARK: - 2 · Shelves

/// Results as a shelf per kind: swipe through the first few, or "See all"
/// for the full list of that kind.
struct SearchShelvesDesign: View {
    @Bindable var viewModel: GlobalSearchViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                switch viewModel.presentation {
                case .suggestions:
                    suggestions
                case .results where !viewModel.scope.isEmpty:
                    // One kind chosen: the full list of it.
                    let kind = viewModel.scope.first!
                    shelfHeader(kind.label, count: viewModel.counts[kind], action: "All results") { viewModel.setScope(nil) }
                    VStack(spacing: 0) {
                        ForEach(viewModel.results) { result in
                            SearchResultLink(result: result) { SearchResultRow(result: result) }
                            Divider()
                        }
                    }
                    .padding(.horizontal, 16)
                    .dsSurface(cornerRadius: 24)
                    SearchLoadMore(viewModel: viewModel)
                case .results:
                    ForEach(viewModel.groups, id: \.kind) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            shelfHeader(group.kind.label, count: viewModel.counts[group.kind] ?? group.results.count,
                                        action: (viewModel.counts[group.kind] ?? 0) > 1 ? "See all" : nil) {
                                viewModel.setScope(group.kind)
                            }
                            ScrollView(.horizontal) {
                                HStack(spacing: 12) {
                                    ForEach(group.results.prefix(8)) { result in
                                        SearchResultLink(result: result) { shelfCard(result) }
                                    }
                                }
                                .padding(.horizontal, 1)
                            }
                            .scrollIndicators(.hidden)
                            .scrollClipDisabled()
                        }
                    }
                default:
                    SearchStateView(viewModel: viewModel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top) {
            HStack(spacing: 6) {
                PurrMascot(mood: viewModel.purrMood, size: 54, isInteractive: false).padding(-6)
                PurrSearchField(text: $viewModel.text, isFocused: $isFocused) { viewModel.commitToRecents() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .animation(DS.Motion.smooth, value: viewModel.presentation)
        .animation(DS.Motion.smooth, value: viewModel.scope)
    }

    private func shelfHeader(_ title: String, count: Int?, action: String?, run: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            if let count {
                Text("\(count)")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer()
            if let action {
                Button(action, action: run)
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .frame(minHeight: 44)
            }
        }
    }

    private func shelfCard(_ result: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ClayToken(symbol: result.kind.icon, accent: result.kind.accent, size: 40)
            Text(result.title)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(2, reservesSpace: true)
            if let subtitle = result.subtitle {
                Text(subtitle)
                    .font(DS.Typography.brand(.caption))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1, reservesSpace: true)
            }
            if !result.headline.isEmpty {
                Text(SearchText.highlighted(result.headline))
                    .font(DS.Typography.brand(.caption2))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1, reservesSpace: true)
            }
        }
        .frame(width: 176, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(14)
        .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
                .fill(result.kind.accent.tint)
                .frame(height: 58)
                .allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .dsShadow(DS.Shadows.soft)
    }

    @ViewBuilder private var suggestions: some View {
        shelfHeader("Look for", count: nil, action: nil) {}
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(SearchFilter.allCases) { filter in
                    Button { viewModel.apply(filter.suggestion) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            ClayToken(symbol: filter.icon, accent: filter.accent, size: 52)
                            Spacer(minLength: 0)
                            Text(filter.title)
                                .font(DS.Typography.brand(.title3, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text(filter.subtitle)
                                .font(DS.Typography.brand(.caption))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        .frame(width: 150, height: 128, alignment: .topLeading)
                        .padding(16)
                        .background(filter.accent.tint, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .buttonStyle(SquishStyle(scale: 0.95))
                }
            }
            .padding(.horizontal, 1)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()

        if !viewModel.recents.recents.isEmpty {
            shelfHeader("Recent", count: nil, action: "Clear") { viewModel.recents.clear() }
            VStack(spacing: 0) {
                ForEach(viewModel.recents.recents, id: \.self) { recent in
                    HStack(spacing: 12) {
                        Button {
                            viewModel.apply(.init(id: "recent:\(recent)", text: recent, subtitle: nil, source: .recent))
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(DS.Colors.textSecondary)
                                Text(recent)
                                    .font(DS.Typography.brand(.body))
                                    .foregroundStyle(DS.Colors.textPrimary)
                                Spacer()
                            }
                            .frame(minHeight: 48)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button("Remove \(recent)", systemImage: "xmark") { viewModel.recents.remove(recent) }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(DS.Colors.textSecondary)
                            .frame(width: 44, height: 44)
                    }
                    Divider()
                }
            }
            .padding(.horizontal, 16)
            .dsSurface(cornerRadius: 24)
        }
    }
}

// MARK: - 3 · Spotlight

/// A big line to type in, one list with each result's kind as a tag, and
/// the sort right on the page.
struct SearchSpotlightDesign: View {
    @Bindable var viewModel: GlobalSearchViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                bigField
                switch viewModel.presentation {
                case .suggestions:
                    suggestions
                case .results:
                    HStack {
                        Text(viewModel.totalCount == 1 ? "1 result" : "\(viewModel.totalCount) results")
                            .font(DS.Typography.brand(.subheadline, weight: .semibold))
                            .foregroundStyle(DS.Colors.textSecondary)
                        Spacer()
                        sortControl
                    }
                    SearchScopeChips(viewModel: viewModel)
                    VStack(spacing: 0) {
                        ForEach(viewModel.flattenedResults) { result in
                            SearchResultLink(result: result) { SearchResultRow(result: result, showsKind: true) }
                            Divider()
                        }
                    }
                    SearchLoadMore(viewModel: viewModel)
                default:
                    SearchStateView(viewModel: viewModel)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(DS.Motion.smooth, value: viewModel.presentation)
    }

    private var bigField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TextField("Search everything", text: $viewModel.text)
                    .font(DS.Typography.brand(30, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { viewModel.commitToRecents() }
                if !viewModel.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { viewModel.text = "" }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .frame(width: 44, height: 44)
                } else {
                    PurrMascot(mood: viewModel.purrMood, size: 64, isInteractive: false).padding(-8)
                }
            }
            Capsule()
                .fill(isFocused ? DS.Colors.brand : DS.Colors.outline)
                .frame(height: isFocused ? 3 : 2)
                .animation(DS.Motion.smooth, value: isFocused)
        }
        .padding(.top, 8)
    }

    private var sortControl: some View {
        Menu {
            Picker("Sort by", selection: Binding(get: { viewModel.sort }, set: { viewModel.setSort($0) })) {
                ForEach(SearchSort.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                Text(viewModel.sort.label)
            }
            .font(DS.Typography.brand(.subheadline, weight: .semibold))
            .foregroundStyle(DS.Colors.brandInk)
            .frame(minHeight: 44)
        }
    }

    @ViewBuilder private var suggestions: some View {
        Text("Try")
            .font(DS.Typography.brand(.subheadline, weight: .bold))
            .foregroundStyle(DS.Colors.textSecondary)
            .textCase(.uppercase)
            .padding(.top, 8)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SearchFilter.allCases) { filter in
                Button { viewModel.apply(filter.suggestion) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: filter.icon)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(filter.accent.ink)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(filter.keyword)
                                .font(DS.Typography.brand(.title2, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text(filter.subtitle)
                                .font(DS.Typography.brand(.footnote))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.98))
            }
        }
        if !viewModel.recents.recents.isEmpty {
            HStack {
                Text("Recent")
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .textCase(.uppercase)
                Spacer()
                Button("Clear") { viewModel.recents.clear() }
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .frame(minHeight: 44)
            }
            .padding(.top, 8)
            ForEach(viewModel.recents.recents, id: \.self) { recent in
                Button {
                    viewModel.apply(.init(id: "recent:\(recent)", text: recent, subtitle: nil, source: .recent))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(DS.Colors.textSecondary).frame(width: 28)
                        Text(recent).font(DS.Typography.brand(.body)).foregroundStyle(DS.Colors.textPrimary)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
