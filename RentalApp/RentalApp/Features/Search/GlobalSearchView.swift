//
//  GlobalSearchView.swift
//  RentalApp (Purrperty)
//
//  Search — The Search tab. The screen itself is `SearchDesk`; this owns
//  the view model and records a query as recent once a result is opened.
//  Results push onto the Search tab's own stack, so going back returns to
//  the query.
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
    @Environment(AppRouter.self) private var router

    init(container: AppContainer) {
        _viewModel = State(initialValue: GlobalSearchViewModel(
            repository: container.search,
            recents: container.recentSearches
        ))
    }

    var body: some View {
        SearchDesk(viewModel: viewModel)
            .toolbar(.hidden, for: .navigationBar)
            .background { DS.Colors.background.ignoresSafeArea() }
            // Opening a result counts as using the query.
            .onChange(of: router.paths[.search]?.count ?? 0) { old, new in
                if new > old, old == 0 { viewModel.commitToRecents() }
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
