//
//  PropertyDetailView.swift
//  RentalApp (Purrperty)
//
//  Properties — Detail screen: hero header with parallax feel,
//  animated segmented tabs (Overview / Units / Tenants / Maintenance /
//  Documents / Analytics), and directional tab transitions.
//

import SwiftUI

// MARK: - Tabs

enum PropertyDetailTab: Int, CaseIterable, Identifiable {
    case overview
    case units
    case tenants
    case maintenance
    case documents
    case analytics

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .units: "Units"
        case .tenants: "Tenants"
        case .maintenance: "Maintenance"
        case .documents: "Documents"
        case .analytics: "Analytics"
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .units: DS.Icons.unit
        case .tenants: DS.Icons.tenants
        case .maintenance: DS.Icons.maintenance
        case .documents: DS.Icons.documents
        case .analytics: DS.Icons.reports
        }
    }
}

// MARK: - Detail View

struct PropertyDetailView: View {

    let propertyID: String

    /// Builds against the app's shared graph.
    init(propertyID: String) {
        self.init(propertyID: propertyID, container: .shared)
    }

    init(propertyID: String, container: AppContainer) {
        self.propertyID = propertyID
        _viewModel = State(initialValue: PropertyDetailViewModel(
            propertyID: propertyID,
            repository: container.properties,
            sync: container.sync,
            messages: container.messages,
            payments: container.payments
        ))
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts
    @Environment(\.container) private var container
    @Environment(AppRouter.self) private var router
    @State private var viewModel: PropertyDetailViewModel
    @State private var showsEditSheet = false
    @State private var pendingConfirmation: DSConfirmation?
    @State private var selectedTab: PropertyDetailTab = .overview
    @State private var movesForward = true

    private var property: Property? { viewModel.property }

    var body: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()

            if let property {
                content(for: property)
            } else if let error = viewModel.error {
                DSErrorView(error: error) { await viewModel.retry() }
            } else {
                DSCardSkeleton(cards: 2).padding(DS.Spacing.lg)
            }
        }
        // The hero carries the way back; without one (loading, or a home
        // that's gone) the page still needs it.
        .overlay(alignment: .topLeading) {
            if viewModel.property == nil {
                InkIconButton(symbol: "chevron.left", label: "Back") { dismiss() }
                    .padding(.leading, DS.Spacing.lg)
                    .padding(.top, 6)
            }
        }
        // The hero scrolls up under the status bar; a strip of paper keeps
        // the clock readable over it.
        .overlay(alignment: .top) {
            GeometryReader { proxy in
                DS.Colors.background
                    .frame(height: proxy.safeAreaInsets.top)
                    .offset(y: -proxy.safeAreaInsets.top)
            }
            .frame(height: 0)
            .allowsHitTesting(false)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.load() }
        .task(id: selectedTab) { await viewModel.loadTab(selectedTab) }
        // Units and tenants change from other screens (a unit's own page,
        // a move-in): keep the header's numbers and the open tab current.
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .units) { await viewModel.refresh(showing: selectedTab) }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .leases) { await viewModel.refresh(showing: selectedTab) }
        }
        .dsConfirmation($pendingConfirmation)
        .sheet(isPresented: $showsEditSheet) {
            if let property {
                PropertyFormView(
                    mode: .edit(propertyID: property.id),
                    existing: property
                ) { _ in
                    // Re-read rather than splice: the detail screen shows
                    // derived figures (occupancy, revenue) that the form
                    // does not carry, so a spliced row would show stale
                    // aggregates next to fresh text.
                    Task { await viewModel.refresh() }
                }
            }
        }
    }

    // MARK: Actions

    private func archive(_ property: Property) {
        Task {
            do {
                try await viewModel.archive()
                toasts.success("\(property.name) archived", mood: .saved)
                dismiss()
            } catch {
                toasts.failure(AppError.from(error)) { archive(property) }
            }
        }
    }

    private func confirmDelete(_ property: Property) {
        pendingConfirmation = DSConfirmation(
            title: "Delete \(property.name)?",
            message: "This can't be undone. Units and history are removed with it.",
            confirmTitle: "Delete"
        ) {
            Task {
                do {
                    try await viewModel.delete()
                    toasts.success("\(property.name) deleted", mood: .goodbye)
                    dismiss()
                } catch {
                    toasts.failure(AppError.from(error))
                }
            }
        }
    }

    // MARK: Content

    private func content(for property: Property) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                hero(for: property)

                tabBar
                    .padding(.vertical, DS.Spacing.md)

                tabContent(for: property)
                    .id(selectedTab)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: movesForward ? .trailing : .leading)
                                .combined(with: .opacity),
                            removal: .move(edge: movesForward ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                    )
                    .padding(.horizontal, DS.Spacing.lg)
                    .padding(.bottom, DS.Spacing.huge)
            }
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Hero

    private func hero(for property: Property) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                InkIconButton(symbol: "chevron.left", label: "Back") { dismiss() }
                Spacer()
                Menu {
                    Button("Edit Property", systemImage: "pencil") { showsEditSheet = true }
                    Button("Home Guide", systemImage: "book.pages") {
                        router.push(.homeGuide(propertyID: property.id, unitID: nil))
                    }
                    Button("Archive", systemImage: "archivebox") { archive(property) }
                    Divider()
                    Button("Delete Property", systemImage: "trash", role: .destructive) { confirmDelete(property) }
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
            }
            // Clear of the paper strip under the clock.
            .padding(.top, 6)
            HStack(alignment: .center, spacing: 16) {
                BuildingPicture(kind: property.kind, size: 112)
                VStack(alignment: .leading, spacing: 6) {
                    Text(property.name)
                        .font(DS.Typography.brand(.title, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(property.address) · \(property.neighborhood)")
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        InkChip(text: property.kind.rawValue, symbol: property.kind.icon)
                        if property.isFull {
                            InkChip(text: "Full", style: .gold)
                        } else if property.vacantCount > 0 {
                            InkChip(text: "\(property.vacantCount) empty")
                        }
                    }
                }
            }
            ChargeGauge(total: min(property.unitCount, 10),
                        filled: property.unitCount > 10 ? Int((property.occupancyRate * 10).rounded()) : property.occupiedCount,
                        segmentWidth: property.unitCount <= 3 ? 60 : 26)
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.top, 60)
    }

    // MARK: Tab Bar

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            SakugaTabs(
                values: PropertyDetailTab.allCases, title: \.title,
                selection: Binding(get: { selectedTab }, set: { tab in
                    movesForward = tab.rawValue > selectedTab.rawValue
                    withAnimation(DS.Motion.smooth) { selectedTab = tab }
                })
            )
            .frame(width: CGFloat(PropertyDetailTab.allCases.count) * 112)
            // Room for the ears and the shadow.
            .padding(.top, 20)
            .padding(.bottom, 12)
            .padding(.horizontal, DS.Spacing.lg)
        }
        .scrollClipDisabled()
    }

    // MARK: Tab Content

    @ViewBuilder
    private func tabContent(for property: Property) -> some View {
        switch selectedTab {
        case .overview:
            PropertyOverviewTab(property: property, viewModel: viewModel)
        case .units:
            PropertyUnitsTab(property: property, viewModel: viewModel)
        case .tenants:
            PropertyTenantsTab(property: property, viewModel: viewModel)
        case .maintenance:
            PropertyMaintenanceTab(property: property, viewModel: viewModel)
        case .documents:
            PropertyDocumentsTab(property: property, viewModel: viewModel)
        case .analytics:
            PropertyAnalyticsTab(property: property, viewModel: viewModel)
        }
    }
}

// MARK: - Previews

#Preview("Property Detail") {
    PropertyDetailView(propertyID: "maple-duplex")
        .environment(AppRouter())
}
