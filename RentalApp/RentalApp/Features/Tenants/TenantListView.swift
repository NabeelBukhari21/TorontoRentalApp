//
//  TenantListView.swift
//  RentalApp (Purrperty)
//
//  Tenants — Directory: summary strip, animated search, status
//  filters, sort, and tenant rows that animate through changes.
//

import SwiftUI

struct TenantListView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.container) private var container
    @State private var viewModel: TenantListViewModel

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: TenantListViewModel(repository: container.tenants))
    }

    var body: some View {
        ZStack {
            DSAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: DS.Spacing.lg) {

                    // Summary strip.
                    DSCard(style: .raised, padding: DS.Spacing.lg) {
                        HStack(spacing: DS.Spacing.lg) {
                            summaryItem(value: "\(viewModel.totalCount)", label: "Tenants")
                            divider
                            summaryItem(value: "\(viewModel.activeCount)", label: "Active")
                            divider
                            summaryItem(value: "\(viewModel.renewalsSoonCount)", label: "Renewing")
                            divider
                            summaryItem(
                                value: "\(viewModel.overdueCount)",
                                label: "Overdue",
                                valueColor: viewModel.overdueCount > 0 ? DS.Colors.danger : DS.Colors.textPrimary
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .dsEntrance(index: 0)

                    // Search + sort.
                    HStack(spacing: DS.Spacing.md) {
                        DSSearchBar(text: $viewModel.searchText, placeholder: "Search tenants, units…")

                        Menu {
                            ForEach(TenantSortField.allCases) { option in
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
                                .frame(width: 46, height: 46)
                                .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                        .strokeBorder(DS.Colors.outline, lineWidth: 1)
                                )
                        }
                        .accessibilityLabel("Sort tenants")
                    }
                    .dsEntrance(index: 1)

                    // Filter tabs.
                    SakugaTabs(values: TenantFilter.allCases, title: \.rawValue,
                               selection: Binding(get: { viewModel.filter }, set: { viewModel.filter = $0 }))
                        .padding(.top, 14).padding(.trailing, 5)
                    .dsEntrance(index: 2)

                    // Rows.
                    if viewModel.isLoading {
                        DSListSkeleton(rows: 6)
                    } else if let error = viewModel.error {
                        DSErrorView(error: error) { await viewModel.retry() }
                    } else if viewModel.isEmpty {
                        DSEmptyState(
                            icon: DS.Icons.tenants,
                            // Only blame the search when there is one.
                            title: isNarrowed ? "No tenants found" : "No tenants yet",
                            message: isNarrowed
                                ? "Try a different search or filter."
                                : "Add your first tenant to track their lease and rent.",
                            mood: .tenants,
                            actionTitle: "Add Tenant",
                            action: { router.present(.newTenant) }
                        )
                        .padding(.top, DS.Spacing.xxl)
                    } else {
                        LazyVStack(spacing: DS.Spacing.md) {
                            ForEach(Array(viewModel.filteredTenants.enumerated()), id: \.element.id) { index, tenant in
                                TenantRow(tenant: tenant) {
                                    router.push(.tenantDetail(tenantID: tenant.id))
                                }
                                .dsEntrance(index: min(3 + index, 12))
                                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                                .task { await viewModel.loadMoreIfNeeded(currentItem: tenant) }
                            }

                            DSPaginationFooter(isLoading: viewModel.isLoadingMore)
                        }
                    }
                }
                .padding(DS.Spacing.lg)
                .animation(DS.Motion.smooth, value: viewModel.filteredTenants.map(\.id))
            }
            .purrRefreshable { await viewModel.refresh() }
        }
        .task { await viewModel.load() }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .tenants) {
                await viewModel.refresh()
            }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .leases) {
                await viewModel.refresh()
            }
        }
        .navigationTitle("Tenants")
        .navigationSubtitle("\(viewModel.activeCount) active leases")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add tenant", systemImage: AppSymbol.invite.rawValue) {
                    router.present(.newTenant)
                }
            }
        }
    }

    /// True when a search or filter is hiding tenants.
    private var isNarrowed: Bool {
        !viewModel.searchText.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.filter != .all
    }

    private var divider: some View {
        Rectangle()
            .fill(DS.Colors.outline)
            .frame(width: 0.5, height: 32)
    }

    private func summaryItem(
        value: String,
        label: String,
        valueColor: Color = DS.Colors.textPrimary
    ) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(DS.Typography.statValueSmall)
                .foregroundStyle(valueColor)

            Text(label)
                .font(DS.Typography.brandFixed(10.5, weight: .medium))
                .foregroundStyle(DS.Colors.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
