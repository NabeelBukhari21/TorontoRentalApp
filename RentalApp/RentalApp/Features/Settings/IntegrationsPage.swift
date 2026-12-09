//
//  IntegrationsPage.swift
//  RentalApp (Purrperty)
//
//  Settings — Integrations: every outside company Purrperty works with,
//  and where each one really stands. Live states come from the features
//  that use them (payouts, rent reporting, bank feeds) and from the
//  server's partner connections; each row says where to set it up.
//

import SwiftUI
import Observation

struct IntegrationRow: Identifiable, Hashable {
    enum State: Hashable { case connected, notSetUp, attention(String), always }
    let id: Domain.PartnerConnection.Kind
    let provider: PartnerProvider
    let state: State
    let whereToSetUp: String
    let icon: String
}

@MainActor
@Observable
final class IntegrationsViewModel {
    private(set) var rows: [IntegrationRow] = []
    private(set) var isLoaded = false
    private let lifecycle: LifecycleServices

    init(container: AppContainer) { lifecycle = container.lifecycle }

    func load() async {
        let server = (try? await lifecycle.partners.connections()) ?? []
        async let payouts = (try? await lifecycle.onlinePayments.payoutAccounts()) ?? []
        async let reporting = try? await lifecycle.rentReporting.overview()
        async let banks = (try? await lifecycle.proAccounting.bankConnections()) ?? []
        let (accounts, overview, connections) = await (payouts, reporting, banks)

        func serverState(_ kind: Domain.PartnerConnection.Kind) -> IntegrationRow.State {
            guard let row = server.first(where: { $0.kind == kind }) else { return .notSetUp }
            switch row.status {
            case .connected: return .connected
            case .error: return .attention(row.lastError ?? "Needs attention")
            case .pending: return .attention("Waiting on the provider")
            default: return .notSetUp
            }
        }

        rows = PartnerCatalog.kinds.map { kind in
            let provider = PartnerCatalog.defaultProvider(for: kind)
            let state: IntegrationRow.State
            let place: String
            let icon: String
            switch kind {
            case .payments:
                state = accounts.contains(where: \.isReady) ? .connected
                    : accounts.isEmpty ? .notSetUp : .attention("Stripe needs a few more details")
                place = "Rent ▸ Online payments"; icon = "creditcard.fill"
            case .rentReporting:
                state = overview?.isConnected == true ? .connected : .notSetUp
                place = "Rent ▸ Rent reporting"; icon = "chart.line.uptrend.xyaxis"
            case .bankFeeds:
                state = connections.contains { $0.status == .connected || $0.status == .syncing } ? .connected
                    : connections.contains { $0.status == .error } ? .attention("Sign in to your bank again") : .notSetUp
                place = "Properties ▸ Money and taxes"; icon = "building.columns.fill"
            case .insurance:
                state = .always
                place = "Tenants see it in their portal"; icon = "checkmark.shield.fill"
            case .screening:
                state = serverState(kind); place = "Applications"; icon = "person.text.rectangle"
            case .listingFeeds:
                state = serverState(kind); place = "Listings"; icon = "megaphone.fill"
            case .telephony:
                state = serverState(kind); place = "Listings ▸ phone number"; icon = "phone.fill"
            case .email:
                state = serverState(kind); place = "Set up with Purrperty's server"; icon = "envelope.fill"
            case .documentVerification:
                state = serverState(kind); place = "Applications ▸ documents"; icon = "doc.text.magnifyingglass"
            case .unknown:
                state = .notSetUp; place = ""; icon = "puzzlepiece.extension"
            }
            return IntegrationRow(id: kind, provider: provider, state: state, whereToSetUp: place, icon: icon)
        }
        isLoaded = true
    }

    var connectedCount: Int { rows.filter { $0.state == .connected }.count }
}

struct SettingsIntegrationsPage: View {
    @State private var viewModel: IntegrationsViewModel

    init() { self.init(container: .shared) }

    init(container: AppContainer) {
        _viewModel = State(initialValue: IntegrationsViewModel(container: container))
    }

    var body: some View {
        VStack(spacing: DS.Spacing.lg) {
            SettingsSectionCard(title: "Connected · \(viewModel.connectedCount) of \(viewModel.rows.count)") {
                ForEach(Array(viewModel.rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: DS.Spacing.md) {
                        SettingsIconTile(icon: row.icon, accent: row.state == .connected ? .mint : nil)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(row.provider.name).font(DS.Typography.subheadline).foregroundStyle(DS.Colors.textPrimary)
                                if row.provider.entitlement != nil {
                                    InkChip(text: "Premium", style: .gold)
                                }
                            }
                            Text(row.provider.purpose)
                                .font(DS.Typography.brandFixed(11, weight: .medium))
                                .foregroundStyle(DS.Colors.textTertiary)
                            Text(detail(row))
                                .font(DS.Typography.brandFixed(11, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        Spacer()
                        badge(row.state)
                    }
                    .padding(DS.Spacing.md + 2)
                    .accessibilityElement(children: .combine)
                    if index < viewModel.rows.count - 1 { SettingsRowDivider() }
                }
            }
            .dsEntrance(index: 0)

            DSCard(style: .raised) {
                Label("Keys for these services live on Purrperty's server, never in the app.", systemImage: "lock.fill")
                    .font(DS.Typography.footnote)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .dsEntrance(index: 1)
        }
        .task { await viewModel.load() }
    }

    private func detail(_ row: IntegrationRow) -> String {
        if case .attention(let why) = row.state { return why }
        return row.whereToSetUp
    }

    @ViewBuilder private func badge(_ state: IntegrationRow.State) -> some View {
        switch state {
        case .connected: DSBadge(text: "Connected", kind: .success)
        case .always: DSBadge(text: "Ready", kind: .success)
        case .attention: DSBadge(text: "Check", kind: .warning)
        case .notSetUp: DSBadge(text: "Not set up", kind: .neutral)
        }
    }
}
