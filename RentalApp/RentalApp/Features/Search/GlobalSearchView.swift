//
//  GlobalSearchView.swift
//  RentalApp (Purrperty)
//
//  Search — The Search tab.
//
//  System search, end to end: the `.searchable` field (which the search
//  tab places in the tab bar on iPhone), search scopes for the entity
//  types that matched, an inset-grouped `List` of results, and
//  `ContentUnavailableView` for every empty state. Results push onto the
//  Search tab's own stack, so going back returns to the query.
//
//  Keyboard navigation comes from `List` itself: arrow keys move
//  through rows and Return opens one on a hardware keyboard.
//

import SwiftUI

// MARK: - Tab Root

/// Builds the search screen from the environment's container.
struct SearchTabRoot: View {
    @Environment(\.container) private var container

    var body: some View {
        GlobalSearchView(container: container)
    }
}

// MARK: - Search

struct GlobalSearchView: View {

    @State private var viewModel: GlobalSearchViewModel
    @State private var variant = DesignVariant.saved(Self.designKey)
    @Environment(AppRouter.self) private var router

    static let designKey = "PurrpertySearchDesign"

    init(container: AppContainer) {
        _viewModel = State(initialValue: GlobalSearchViewModel(
            repository: container.search,
            recents: container.recentSearches
        ))
    }

    var body: some View {
        Group {
            switch variant {
            case .now:
                systemSearch
            case .one:
                SearchDeskDesign(viewModel: viewModel).toolbar(.hidden, for: .navigationBar)
            case .two:
                SearchShelvesDesign(viewModel: viewModel).toolbar(.hidden, for: .navigationBar)
            case .three:
                SearchSpotlightDesign(viewModel: viewModel).toolbar(.hidden, for: .navigationBar)
            }
        }
        .background { if variant != .now { DSAmbientBackground() } }
        // Opening a result counts as using the query.
        .onChange(of: router.paths[.search]?.count ?? 0) { old, new in
            if new > old, old == 0 { viewModel.commitToRecents() }
        }
        #if DEBUG
        .overlay(alignment: .bottom) {
            DesignVariantSwitcher(variant: $variant, key: Self.designKey).padding(.bottom, 8)
        }
        #endif
    }

    /// The system design: `.searchable`, scopes and an inset list.
    private var systemSearch: some View {
        @Bindable var viewModel = viewModel

        return List {
            switch viewModel.presentation {
            case .suggestions:
                suggestionSections
            case .results:
                resultSections
            case .tooShort, .searching, .noResults, .failed:
                EmptyView()
            }
        }
        .listStyle(.insetGrouped)
        .overlay { emptyState }
        .navigationTitle("Search")
        .navigationSubtitle(resultSummary)
        .searchable(text: $viewModel.text, prompt: "Properties, tenants, requests")
        .onSubmit(of: .search) { viewModel.commitToRecents() }
        .toolbar {
            if viewModel.presentation == .results {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: sort) {
                            ForEach(SearchSort.allCases) { option in
                                Text(option.label).tag(option)
                            }
                        }
                    } label: {
                        Label("Sort", symbol: .sort)
                    }
                }
            }
        }
    }

    // MARK: Bindings

    /// Single-selection scopes over the view model's scope set.
    private var scope: Binding<SearchKind?> {
        Binding(
            get: { viewModel.scope.first },
            set: { newValue in
                if let newValue {
                    if !viewModel.scope.contains(newValue) { viewModel.setScope(newValue) }
                } else {
                    viewModel.setScope(nil)
                }
            }
        )
    }

    private var sort: Binding<SearchSort> {
        Binding(get: { viewModel.sort }, set: { viewModel.setSort($0) })
    }

    private var resultSummary: String {
        guard viewModel.presentation == .results else { return "" }
        let count = viewModel.totalCount
        return count == 1 ? "1 result" : "\(count) results"
    }

    // MARK: Suggestions

    @ViewBuilder
    private var suggestionSections: some View {
        if !viewModel.recents.recents.isEmpty {
            Section {
                ForEach(viewModel.recents.recents, id: \.self) { recent in
                    Button {
                        viewModel.apply(.init(id: "recent:\(recent)", text: recent, subtitle: nil, source: .recent))
                    } label: {
                        Label {
                            Text(recent).foregroundStyle(Color.primary)
                        } icon: {
                            Image(symbol: .schedule).foregroundStyle(Color.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Remove", systemImage: AppSymbol.delete.rawValue, role: .destructive) {
                            viewModel.recents.remove(recent)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Recent")
                    Spacer()
                    Button("Clear") { viewModel.recents.clear() }
                        .font(.subheadline)
                        .textCase(nil)
                }
            }
        }

        Section("Suggestions") {
            ForEach(SearchShortcuts.all) { shortcut in
                Button {
                    viewModel.apply(shortcut)
                } label: {
                    Label {
                        VStack(alignment: .leading) {
                            // Explicit colours: inside a List button, the
                            // hierarchical styles resolve to the tint.
                            Text(shortcut.text).foregroundStyle(Color.primary)
                            if let subtitle = shortcut.subtitle {
                                Text(subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: shortcut.icon)
                    }
                }
            }
        }
    }

    // MARK: Results

    /// Kinds with at least one match, in display order.
    private var matchedKinds: [SearchKind] {
        SearchKind.allCases
            .filter { (viewModel.counts[$0] ?? 0) > 0 }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Scrolling scope buttons. The system scope bar squeezes five or more
    /// kinds into unreadable segments on iPhone; these keep their labels
    /// and counts at any number.
    @ViewBuilder
    private var scopeBar: some View {
        if matchedKinds.count > 1 || !viewModel.scope.isEmpty {
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        scopeButton("All", count: nil, kind: nil)
                        ForEach(matchedKinds) { kind in
                            scopeButton(kind.label, count: viewModel.counts[kind], kind: kind)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private func scopeButton(_ title: String, count: Int?, kind: SearchKind?) -> some View {
        let isSelected = scope.wrappedValue == kind
        let label = Text(count.map { "\(title) \($0)" } ?? title)
        Group {
            if isSelected {
                Button { scope.wrappedValue = kind } label: { label }
                    .buttonStyle(.borderedProminent)
            } else {
                Button { scope.wrappedValue = kind } label: { label }
                    .buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var resultSections: some View {
        scopeBar

        ForEach(viewModel.groups, id: \.kind) { group in
            Section {
                ForEach(group.results) { result in
                    resultRow(result)
                }
            } header: {
                Text("\(group.kind.label) (\(viewModel.counts[group.kind] ?? group.results.count))")
            }
        }

        if viewModel.hasMore || viewModel.isLoadingMore {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowBackground(Color.clear)
            .task { await viewModel.loadMore() }
        }
    }

    @ViewBuilder
    private func resultRow(_ result: SearchResult) -> some View {
        let label = Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                if let subtitle = result.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !result.headline.isEmpty {
                    Text(Self.highlighted(result.headline))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        } icon: {
            Image(systemName: result.kind.icon)
                .foregroundStyle(.tint)
        }

        if let route = result.route {
            // A tap gesture here, even a simultaneous one, swallows the
            // link's own tap inside a List. Opening a result is recorded
            // from the stack instead (see `body`).
            NavigationLink(value: route) { label }
        } else {
            // No screen for this kind yet: shown, but not a dead link.
            label
                .foregroundStyle(.secondary)
                .accessibilityHint("Not available yet")
        }
    }

    /// The server marks matched terms with « and »; they're shown in the
    /// primary colour and emphasised, so the match is visible without a
    /// second accent colour.
    private static func highlighted(_ headline: String) -> AttributedString {
        var output = AttributedString()
        var isMatch = false
        for segment in headline.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "«" || $0 == "»" }) {
            var piece = AttributedString(String(segment))
            if isMatch {
                piece.inlinePresentationIntent = .stronglyEmphasized
                piece.foregroundColor = .primary
            }
            output.append(piece)
            isMatch.toggle()
        }
        return output
    }

    // MARK: Empty States

    @ViewBuilder
    private var emptyState: some View {
        switch viewModel.presentation {
        case .tooShort:
            ContentUnavailableView {
                PurrLabel("Keep typing", mood: .typing)
            } description: {
                Text("Type two or more characters to search.")
            }
        case .searching:
            PurrMascot(mood: .searching, size: 132)
                .accessibilityLabel("Searching")
        case .noResults:
            ContentUnavailableView {
                PurrLabel("No results for \u{201C}\(viewModel.text)\u{201D}", mood: .noResults)
            } description: {
                Text(viewModel.scope.isEmpty
                     ? "Check the spelling or try a shorter term."
                     : "Nothing in this category matches.")
            } actions: {
                if !viewModel.scope.isEmpty {
                    Button("Search everything") { viewModel.setScope(nil) }
                        .buttonStyle(.bordered)
                }
            }
        case .failed(let error):
            ContentUnavailableView {
                PurrLabel("Couldn't search", mood: .error)
            } description: {
                Text(error.errorDescription ?? "Something went wrong.")
            } actions: {
                Button("Try again") { Task { await viewModel.retry() } }
                    .buttonStyle(.bordered)
            }
        case .suggestions, .results:
            EmptyView()
        }
    }
}

// MARK: - Previews

#Preview("Search") {
    NavigationStack {
        GlobalSearchView(container: .preview)
    }
    .environment(AppRouter())
}
