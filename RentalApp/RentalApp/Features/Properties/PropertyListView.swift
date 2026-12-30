//
//  PropertyListView.swift
//  RentalApp (Purrperty)
//
//  Properties — Portfolio list: animated search, filter chips,
//  sort menu, and floating property cards.
//

import SwiftUI

struct PropertyListView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.toasts) private var toasts
    @Environment(\.container) private var container

    /// Which sheet is open. One enum rather than three Bools so two can
    /// never be true at once.
    @State private var sheet: Sheet?
    @State private var pendingConfirmation: DSConfirmation?
    /// Why a card is leaving, so it exits the right way (slash or tear).
    @State private var leaving: [String: LeaveStyle] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Sheet: Identifiable {
        case create
        case edit(Property)
        case archived

        var id: String {
            switch self {
            case .create: "create"
            case .edit(let p): "edit-\(p.id)"
            case .archived: "archived"
            }
        }
    }
    @State private var viewModel: PropertyListViewModel

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: PropertyListViewModel(
            repository: container.properties,
            notifications: container.notifications
        ))
    }

    var body: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()

            MangaTabPage(title: "Properties", eyebrow: eyebrow, mood: .properties,
                         mark: viewModel.totalUnits > 0 && viewModel.totalOccupied == viewModel.totalUnits ? .sparkles : nil,
                         game: .keys, isRoomy: isBare, onRefresh: { await viewModel.refresh() }) {
                SayBubble { Text(stageLine) }
            } trailing: {
                headerButtons
            } content: {
                if isBare {
                    // No homes yet: one thing to do, and room to play.
                    SakugaButton(title: "Add Your First Home", symbol: "plus", isFullWidth: true) { sheet = .create }
                        .padding(.bottom, 6)
                    PortfolioShortcuts()
                } else {
                if viewModel.hasLoaded {
                    rentedCard
                        .padding(.top, -10)
                } else {
                    DSSkeleton(shape: .rect(height: 190, cornerRadius: 16)).padding(.top, -10)
                }

                // The places that run the portfolio, one tap away.
                PortfolioShortcuts()

                // Search + sort.
                HStack(spacing: DS.Spacing.md) {
                    DSSearchBar(text: $viewModel.searchText, placeholder: "Search properties…")
                    sortMenu
                }

                // Filter tabs.
                SakugaTabs(values: PropertyFilter.allCases, title: \.rawValue,
                           selection: Binding(get: { viewModel.filter }, set: { viewModel.filter = $0 }))
                    .padding(.top, 14).padding(.trailing, 5)

                // Cards.
                if viewModel.isLoading || (!viewModel.hasLoaded && viewModel.error == nil) {
                    DSCardSkeleton(cards: 3)
                } else if let error = viewModel.error {
                    DSErrorView(error: error) { await viewModel.retry() }
                } else if viewModel.isEmpty {
                    DSEmptyState(
                        icon: DS.Icons.properties,
                        title: "No matches",
                        message: "Try a different search or filter — your properties are still here.",
                        mood: .noResults
                    )
                    .padding(.top, DS.Spacing.xxl)
                } else {
                LazyVStack(spacing: DS.Spacing.lg) {
                    ForEach(Array(viewModel.filteredProperties.enumerated()), id: \.element.id) { index, property in
                        PropertyCard(property: property) {
                            if viewModel.isSelecting {
                                viewModel.toggleSelection(property.id)
                            } else {
                                router.push(.propertyDetail(propertyID: property.id))
                            }
                        }
                        .zoomSource(for: .propertyDetail(propertyID: property.id))
                        .overlay(alignment: .topLeading) {
                            if viewModel.isSelecting {
                                SelectionTick(isOn: viewModel.isSelected(property.id))
                                    .padding(DS.Spacing.md)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .contextMenu {
                            Button {
                                sheet = .edit(property)
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }

                            Button {
                                archive(property)
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }

                            Button {
                                viewModel.beginSelecting()
                                viewModel.toggleSelection(property.id)
                            } label: {
                                Label("Select", systemImage: "checkmark.circle")
                            }

                            Divider()

                            Button(role: .destructive) {
                                confirmDelete(property)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .dsEntrance(index: min(3 + index, 12))
                        .leaveEffect(leaving[property.id], reduceMotion: reduceMotion)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .task { await viewModel.loadMoreIfNeeded(currentItem: property) }
                    }

                    DSPaginationFooter(isLoading: viewModel.isLoadingMore)
                }
                }
                }
            }
            .animation(DS.Motion.smooth, value: viewModel.filteredProperties.map(\.id))
        }
        .task { await viewModel.load() }
        // A reload rather than a per-row upsert: `Property` carries derived
        // aggregates (occupancy, revenue, open requests) that a single
        // `properties` row cannot supply, so splicing the row in would show
        // a correct name beside stale numbers. The engine has already
        // coalesced the burst, so this is one refetch per batch.
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .properties) {
                await viewModel.refresh()
            }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .units) {
                await viewModel.refresh()
            }
        }
        .navigationTitle("Properties")
        .overlay(alignment: .bottom) {
            if viewModel.isSelecting {
                BulkActionBar(
                    count: viewModel.selectionCount,
                    onArchive: archiveSelected,
                    onCancel: { viewModel.endSelecting() }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(DS.Motion.bouncy, value: viewModel.isSelecting)
        .dsConfirmation($pendingConfirmation)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .create:
                PropertyFormView(mode: .create) { viewModel.didSave($0) }
            case .edit(let property):
                PropertyFormView(
                    mode: .edit(propertyID: property.id),
                    existing: property
                ) { viewModel.didSave($0) }
            case .archived:
                ArchivedPropertiesView(viewModel: viewModel)
            }
        }
    }

    // MARK: Actions

    private func archive(_ property: Property) {
        Task {
            // Let the context menu finish closing, then play the exit on
            // the card, then remove it.
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.leave) { leaving[property.id] = .archive }
            try? await Task.sleep(for: LeaveStyle.duration)
            let outcome = await viewModel.archive(property)
            // Gone on success; back, and visible, if it failed or is undone.
            leaving[property.id] = nil
            toasts.report(outcome, success: "Archived") { archive(property) }
        }
    }

    private func archiveSelected() {
        Task {
            let outcome = await viewModel.archiveSelected()
            toasts.report(outcome, success: "Archived")
        }
    }

    /// Delete is irreversible, so it is the one row action that stops to
    /// ask. Archive does not — it has Undo instead, which is a better
    /// trade for something the user does often.
    private func confirmDelete(_ property: Property) {
        pendingConfirmation = DSConfirmation(
            title: "Delete \(property.name)?",
            message: "This can't be undone. Units and history are removed with it. Archive instead if you might want it back.",
            confirmTitle: "Delete"
        ) {
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.leave) { leaving[property.id] = .delete }
                try? await Task.sleep(for: LeaveStyle.duration)
                let outcome = await viewModel.delete(property)
                leaving[property.id] = nil
                toasts.report(outcome, success: "\(property.name) deleted")
            }
        }
    }

    // MARK: Header

    /// Loaded, and not one property: a new account.
    private var isBare: Bool {
        viewModel.hasLoaded && viewModel.isEmpty && viewModel.propertyCount == 0
    }

    private var eyebrow: String? {
        guard viewModel.hasLoaded else { return nil }
        return "\(viewModel.propertyCount) \(viewModel.propertyCount == 1 ? "home" : "homes") · \(viewModel.totalUnits) \(viewModel.totalUnits == 1 ? "unit" : "units")"
    }

    private var emptyUnits: Int { max(0, viewModel.totalUnits - viewModel.totalOccupied) }

    /// What Purr says: how many units sit empty, and where most of them are.
    private var stageLine: String {
        guard viewModel.hasLoaded else { return "One sec, counting your homes…" }
        guard viewModel.totalUnits > 0 else { return "Add your first home and I'll keep an eye on it." }
        guard emptyUnits > 0 else { return "Every unit is rented. Nice!" }
        let most = viewModel.filteredProperties.max { $0.vacantCount < $1.vacantCount }
        let unitWord = emptyUnits == 1 ? "unit sits" : "units sit"
        if let most, most.vacantCount > 1 {
            return "\(emptyUnits) \(unitWord) empty. \(most.name) has the most: \(most.vacantCount)."
        }
        return "\(emptyUnits) \(unitWord) empty."
    }

    @ViewBuilder private var headerButtons: some View {
        if viewModel.isSelecting {
            Button("Done") { viewModel.endSelecting() }
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.brandInk)
                .frame(minHeight: 44)
        } else {
            Menu {
                Button("Select", systemImage: "checkmark.circle") { viewModel.beginSelecting() }
                Button("Archived properties", systemImage: AppSymbol.archive.rawValue) { sheet = .archived }
                Divider()
                Button("All Tenants", systemImage: AppSymbol.tenants.rawValue) { router.push(.tenants) }
                Button("Listings", systemImage: "megaphone") { router.push(.listings) }
                Button("Money and taxes", systemImage: "chart.bar.doc.horizontal") { router.push(.accounting) }
                Button("Tenant insurance", systemImage: "checkmark.shield") { router.push(.insurance) }
                Button("Vendors", systemImage: "wrench.and.screwdriver") { router.push(.vendors) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.brandFixed(18, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DS.Colors.surfaceRaised))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3))
            }
            .accessibilityLabel("More")
            InkIconButton(symbol: "plus", label: "Add property", isHot: true) { sheet = .create }
        }
    }

    /// The hero: how much of the portfolio is rented, as a charge gauge.
    private var rentedCard: some View {
        InkBannerCard(title: "Rented · all homes") {
            Text(viewModel.totalUnits == 0 ? "no units yet" : emptyUnits == 0 ? "all full" : "\(emptyUnits) empty")
                .foregroundStyle(emptyUnits == 0 ? DS.Ink.gold : DS.Ink.shade)
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Text(viewModel.portfolioOccupancy, format: .percent.precision(.fractionLength(0)))
                        .font(DS.Typography.brandFixed(54, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .contentTransition(.numericText())
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 6) {
                        InkChip(text: "\(viewModel.totalOccupied) / \(viewModel.totalUnits) units")
                        InkChip(text: "\(viewModel.monthlyRevenueText) / mo", style: .gold)
                    }
                }
                ChargeGauge(total: 10, filled: Int((viewModel.portfolioOccupancy * 10).rounded()), segmentWidth: 25)
            }
        }
    }

    // MARK: Sort Menu

    private var sortMenu: some View {
        Menu {
            ForEach(PropertySortField.allCases) { option in
                Button {
                    viewModel.sortField = option
                } label: {
                    if viewModel.sortField == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            Image(systemName: DS.Icons.sort)
                .font(DS.Typography.brandFixed(15, weight: .semibold))
                .foregroundStyle(DS.Colors.brand)
                .frame(width: 48, height: 48)
                .inkPanel(radius: 16, lift: .ink)
        }
        .accessibilityLabel("Sort properties")
    }
}
