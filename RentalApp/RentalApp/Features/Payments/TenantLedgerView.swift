//
//  TenantLedgerView.swift
//  RentalApp (Purrperty)
//
//  Payments — A tenant's account: balance, what to do when they owe, and
//  every charge and payment, newest first, with a receipt for each
//  payment.
//

import SwiftUI

/// Reads the container from the environment for the navigation module.
struct TenantLedgerRoot: View {
    let tenantID: String
    @Environment(\.container) private var container

    var body: some View {
        TenantLedgerView(tenantID: tenantID, container: container)
    }
}

struct TenantLedgerView: View {

    @State private var viewModel: TenantLedgerViewModel
    @State private var isRecording = false
    @State private var isConfirmingReminder = false

    @Environment(\.container) private var container
    @Environment(\.toasts) private var toasts

    init(tenantID: String, container: AppContainer) {
        _viewModel = State(initialValue: TenantLedgerViewModel(
            tenantID: tenantID,
            payments: container.payments,
            reminders: RentReminderSender(
                messages: container.messages,
                payments: container.payments,
                analytics: container.analytics,
                sync: container.sync
            ),
            landlordName: container.profile.orgName
        ))
    }

    var body: some View {
        Group {
            if let ledger = viewModel.ledger {
                list(ledger)
            } else if let error = viewModel.loadError {
                ContentUnavailableView {
                    PurrLabel("Couldn't Load Payments", mood: .error)
                } description: {
                    Text(error.errorDescription ?? "")
                } actions: {
                    Button("Try Again") { Task { await viewModel.load() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Payments")
        .navigationSubtitle(viewModel.ledger?.tenantName ?? "")
        .toolbar {
            if viewModel.ledger != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Record Payment", systemImage: AppSymbol.add.rawValue) { isRecording = true }
                }
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(isPresented: $isRecording) {
            RecordPaymentView(tenantID: viewModel.tenantID, month: viewModel.monthToRecord, container: container) {
                Task { await viewModel.load() }
            }
        }
        .confirmationDialog("Send a reminder to \(viewModel.firstName)?", isPresented: $isConfirmingReminder, titleVisibility: .visible) {
            Button("Send Reminder") { remind() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(viewModel.reminderText)
        }
    }

    // MARK: List

    private func list(_ ledger: TenantLedger) -> some View {
        List {
            Section {
                InkBannerCard(title: "Account", lift: ledger.balance > 0 ? .hot : .ink) {
                    Text(ledger.unitName)
                } content: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(ledger.balance > 0 ? "Owing" : "Balance")
                                    .font(DS.Typography.brand(.footnote, weight: .semibold))
                                    .foregroundStyle(DS.Colors.textSecondary)
                                Text(ledger.balance > 0 ? ledger.balance.formatted(.cad) : "Up to date")
                                    .font(DS.Typography.brandFixed(34, weight: .bold))
                                    .foregroundStyle(ledger.balance > 0 ? DS.Colors.brandInk : DS.Colors.textPrimary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            Spacer(minLength: 0)
                            PurrMascot(mood: ledger.balance > 0 ? .rentOverdue : .streak, size: 80, isInteractive: false)
                                .padding(-8)
                        }
                        Text(ledger.balance > 0 ? "Rent is owing on this account." : "Nothing is owing. All rent so far is recorded.")
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                        HStack(spacing: 10) {
                            fact("Monthly rent", ledger.monthlyRent.formatted(.cad))
                            fact("LMR deposit", ledger.depositHeld.formatted(.cad))
                        }
                        Text("\(ledger.unitName), \(ledger.propertyName)")
                            .font(DS.Typography.brand(.caption))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 18))
            }

            if viewModel.isOwing {
                owingSection(ledger)
            }

            Section {
                if ledger.entries.isEmpty {
                    Text("No charges or payments yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(ledger.entries) { entry in
                    LedgerEntryRow(entry: entry)
                        .inkRow(lift: entry.isPayment ? .soft : .flat)
                        .contextMenu {
                            if entry.isPayment {
                                ShareLink("Share Receipt", item: viewModel.receipt(for: entry))
                            }
                        }
                        .swipeActions {
                            if entry.isPayment {
                                ShareLink(item: viewModel.receipt(for: entry)) {
                                    Label("Receipt", systemImage: AppSymbol.share.rawValue)
                                }
                                .tint(.blue)
                            }
                        }
                }
            } header: {
                Text("Activity")
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .textCase(nil)
            } footer: {
                Text("Swipe a payment to share a receipt. Ontario landlords must give a free receipt for rent when a tenant asks.")
            }
        }
        .inkList()
        .listStyle(.insetGrouped)
        .listSectionSpacing(6)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
            Text(value)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 12, lift: .flat, line: 2)
    }

    private func owingSection(_ ledger: TenantLedger) -> some View {
        Section {
            VStack(spacing: 10) {
                DSButton(title: "Record Payment", icon: "checkmark.circle.fill", isFullWidth: true) { isRecording = true }
                HStack(spacing: 10) {
                    if viewModel.canRemind {
                        DSButton(title: "Send Reminder", icon: "bell.fill", variant: .secondary, isFullWidth: true) { isConfirmingReminder = true }
                    }
                    ShareLink(item: viewModel.reminderText) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(DS.Typography.subheadline.weight(.semibold))
                            .foregroundStyle(DS.Colors.brandInk)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .inkPanel(radius: DS.Radius.md, line: 2.5, drop: CGSize(width: 2, height: 3))
                    }
                }
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 18))
        } footer: {
            if let since = ledger.oldestUnpaidMonth {
                Text("Rent has been owing since \(since.monthTitle). In Ontario you can serve Form N4 once rent is late; its termination date must be at least \(OntarioTenancyRules.n4NoticeDays) days later, and it's void if the tenant pays everything owing before then.")
            }
        }
    }

    // MARK: Actions

    private func remind() {
        Task {
            if let failure = await viewModel.sendReminder() {
                toasts.failure(.validation(failure))
            } else {
                toasts.success("Reminder sent to \(viewModel.firstName)", mood: .messageSent)
            }
        }
    }
}

// MARK: - Previews

#Preview("Payments") {
    NavigationStack {
        TenantLedgerView(tenantID: "preview", container: .preview)
    }
}
