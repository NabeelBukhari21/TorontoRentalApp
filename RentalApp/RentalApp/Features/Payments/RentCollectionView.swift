//
//  RentCollectionView.swift
//  RentalApp (Purrperty)
//
//  Payments — The rent roll. How much of the month's rent is in, who
//  still owes, and the two things to do about it: record a payment that
//  arrived, or send a reminder.
//

import SwiftUI

/// Reads the container from the environment for the navigation module.
struct RentCollectionRoot: View {
    @Environment(\.container) private var container

    var body: some View {
        RentCollectionView(container: container)
    }
}

struct RentCollectionView: View {

    @State private var viewModel: RentCollectionViewModel
    @State private var recordTarget: RentRollRow?
    @State private var reminderTarget: RentRollRow?
    @State private var isShowingOnlineSetup = false
    @State private var isShowingRentReporting = false

    @Environment(\.container) private var container
    @Environment(\.toasts) private var toasts
    @Environment(AppRouter.self) private var router

    init(container: AppContainer) {
        _viewModel = State(initialValue: RentCollectionViewModel(
            payments: container.payments,
            reminders: RentReminderSender(
                messages: container.messages,
                payments: container.payments,
                analytics: container.analytics,
                sync: container.sync
            )
        ))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        List {
            // A CA$0 summary says nothing; the empty state below explains.
            if !viewModel.roll.rows.isEmpty || viewModel.isLoading {
                summarySection
            }

            // Filters only once there's rent to filter.
            if !viewModel.roll.rows.isEmpty {
                Section {
                    SakugaTabs(values: RentCollectionViewModel.Filter.allCases, title: \.rawValue, selection: $viewModel.filter)
                    .padding(.vertical, 18)
                    .padding(.trailing, 5)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            rowsSection
        }
        .inkList()
        .listStyle(.insetGrouped)
        .listSectionSpacing(6)
        .overlay { overlay }
        .searchable(text: $viewModel.searchText, prompt: "Tenant, unit or property")
        .navigationTitle("Rent")
        .navigationSubtitle(viewModel.month.monthTitle)
        .toolbar { toolbar }
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .sheet(isPresented: $isShowingOnlineSetup, onDismiss: { Task { await viewModel.load() } }) {
            NavigationStack { OnlinePaymentsSetupView(container: container) }
        }
        .sheet(isPresented: $isShowingRentReporting) {
            NavigationStack { RentReportingSetupView(container: container) }
        }
        .sheet(item: $recordTarget) { row in
            RecordPaymentView(tenantID: row.tenantID, month: row.oldestOwingMonth ?? viewModel.roll.month, container: container) {
                Task { await viewModel.load() }
            }
        }
        .confirmationDialog(
            "Send a reminder to \(reminderTarget?.firstName ?? "")?",
            isPresented: Binding(get: { reminderTarget != nil }, set: { if !$0 { reminderTarget = nil } }),
            titleVisibility: .visible,
            presenting: reminderTarget
        ) { row in
            Button("Send Reminder") { remind(row) }
            Button("Cancel", role: .cancel) {}
        } message: { row in
            Text(viewModel.reminderText(for: row))
        }
    }

    // MARK: Summary

    private var summarySection: some View {
        let roll = viewModel.roll

        return Section {
            InkBannerCard(title: "Rent · \(roll.month.formatted(.dateTime.month(.wide)))") {
                Text("\(roll.owingCount) owing")
            } content: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Collected")
                                .font(DS.Typography.brand(.footnote, weight: .semibold))
                                .foregroundStyle(DS.Colors.textSecondary)
                            Text(roll.collected, format: .cad)
                                .font(DS.Typography.brandFixed(40, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("of \(roll.expected.formatted(.cad))")
                                .font(DS.Typography.brand(.subheadline))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        Spacer(minLength: 0)
                        PurrMascot(mood: roll.owingCount > 0 ? .rentDue : (roll.collectionRate >= 1 ? .moneyDance : .paymentHistory),
                                   size: 86, isInteractive: false)
                            .padding(-8)
                    }
                    HPGauge(value: roll.collectionRate, height: 18)
                        .accessibilityLabel("Collected")
                    HStack(spacing: 10) {
                        stat("Due, unpaid", roll.outstanding.formatted(.cad), hot: roll.outstanding > 0)
                        stat("Earlier", roll.arrears.formatted(.cad), hot: roll.arrears > 0,
                             hint: "Ontario doesn't allow late fees on rent. A returned payment can cost a tenant up to $20, and unpaid rent starts with an N4 notice.")
                        stat("Owing", "\(roll.owingCount)", hot: roll.owingCount > 0)
                    }
                    Text("Record rent you get by e-Transfer, cash or cheque here; online payments record themselves.")
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 18))
        }
    }

    private func stat(_ label: String, _ value: String, hot: Bool, hint: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(hot ? DS.Colors.brandInk : DS.Colors.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .inkPanel(radius: 12, lift: hot ? .hot : .flat, line: 2, drop: CGSize(width: 2, height: 3))
        // The rules behind a number, a tap away, in the panel's corner.
        .overlay(alignment: .topTrailing) {
            if let hint { SakugaHint(text: hint).scaleEffect(0.75).offset(x: 12, y: -14) }
        }
    }

    // MARK: Rows

    @ViewBuilder
    private var rowsSection: some View {
        let rows = viewModel.visibleRows
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    InkLinkRow(value: AppRoute.tenantLedger(tenantID: row.tenantID), lift: row.isOwing ? .hot : .soft) {
                        RentRollRowView(row: row)
                    }
                    .swipeActions(edge: .trailing) { actions(for: row) }
                    .contextMenu { actions(for: row) }
                }
            } header: {
                Text("\(rows.count) \(rows.count == 1 ? "tenant" : "tenants")")
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .textCase(nil)
            }
        } else if !viewModel.isLoading, viewModel.loadError == nil, viewModel.roll.rows.isEmpty {
            // Nobody has a lease yet: say how rent starts, not "nothing here".
            Section {
                DSEmptyState(
                    icon: AppSymbol.rent.rawValue,
                    title: "No rent to track yet",
                    message: "Rent shows up here once a tenant has a lease.",
                    mood: .paymentHistory,
                    actionTitle: "Add Tenant",
                    action: { router.present(.newTenant) },
                    isCompact: true
                )
                .listRowBackground(Color.clear)
            }
        } else if !viewModel.isLoading, viewModel.loadError == nil {
            // A row, not an overlay: it must not cover the summary.
            Section {
                ContentUnavailableView {
                    if viewModel.searchText.isEmpty {
                        PurrLabel("Nothing Here", mood: .paymentHistory)
                    } else {
                        PurrLabel("No Results for \u{201C}\(viewModel.searchText)\u{201D}", mood: .noResults)
                    }
                } description: {
                    Text(viewModel.searchText.isEmpty
                        ? "No rent is \(viewModel.filter == .paid ? "paid" : "listed") for \(viewModel.month.monthTitle) with this filter."
                        : "Check the spelling or try a new search.")
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private func actions(for row: RentRollRow) -> some View {
        if row.isOwing {
            Button("Record Payment", systemImage: "checkmark.circle") { recordTarget = row }
                .tint(.green)
        }
        if viewModel.canRemind(row) {
            Button("Send Reminder", systemImage: "bell") { reminderTarget = row }
                .tint(.orange)
        }
        if viewModel.canShareReminder(row) {
            ShareLink(item: viewModel.reminderText(for: row)) {
                Label("Share Reminder", systemImage: "bell")
            }
            .tint(.orange)
        }
    }

    // MARK: Overlay

    @ViewBuilder
    private var overlay: some View {
        if viewModel.isLoading {
            ProgressView()
        } else if let error = viewModel.loadError {
            ContentUnavailableView {
                PurrLabel("Couldn't Load Rent", mood: .error)
            } description: {
                Text(error.errorDescription ?? "")
            } actions: {
                Button("Try Again") { Task { await viewModel.load() } }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        @Bindable var viewModel = viewModel

        ToolbarItem(placement: .topBarTrailing) {
            Menu("Rent tools", systemImage: "creditcard") {
                Button("Online payments", systemImage: "creditcard") { isShowingOnlineSetup = true }
                Button("Rent reporting", systemImage: "chart.line.uptrend.xyaxis") { isShowingRentReporting = true }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Month", systemImage: AppSymbol.calendar.rawValue) {
                Picker("Month", selection: $viewModel.month) {
                    ForEach(viewModel.monthOptions, id: \.self) { month in
                        Text(month.monthTitle).tag(month)
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func remind(_ row: RentRollRow) {
        Task {
            if let failure = await viewModel.sendReminder(to: row) {
                toasts.failure(.validation(failure))
            } else {
                toasts.success("Reminder sent to \(row.firstName)", mood: .messageSent)
            }
        }
    }
}

// MARK: - Previews

#Preview("Rent") {
    NavigationStack {
        RentCollectionView(container: .preview)
    }
}
