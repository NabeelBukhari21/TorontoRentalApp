//
//  TenantHomeView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Home: is my rent paid, when is it next due, how do I
//  pay, what's happening with my repairs, and how do I reach my landlord.
//

import SwiftUI

struct TenantHomeView: View {

    let viewModel: TenantPortalViewModel
    @Binding var selectedTab: TenantPortalView.PortalTab
    let onReportProblem: () -> Void

    @State private var openReport: Domain.Inspection?
    @State private var openEnvelope: EnvelopeDetail?
    @State private var payOnline: TenantPayOnlineViewModel?
    @State private var rentReporting: TenantRentReportingViewModel?
    @State private var insurance: TenantInsuranceViewModel?
    @Environment(\.container) private var container

    var body: some View {
        List {
            stage
            Group {
            if let ledger = viewModel.ledger {
                rentSection(ledger)
                TenantRewardsSection(
                    rewards: TenantRewardsCalculator.rewards(
                        from: ledger,
                        insuranceCovered: [.ok, .expiring].contains(insurance?.status?.state ?? .missing)),
                    tenantID: ledger.tenantID)
                if let payOnline {
                    TenantPayOnlineSection(viewModel: payOnline) { Task { await viewModel.load() } }
                }
                if let rentReporting {
                    TenantRentReportingSection(viewModel: rentReporting)
                }
                if let insurance {
                    TenantInsuranceSection(viewModel: insurance)
                }
            }
            if let account = viewModel.account {
                howToPaySection(account.landlord)
            }
            requestsSection
            if !viewModel.viewings.isEmpty {
                viewingsSection
            }
            if !viewModel.envelopes.isEmpty {
                TenantSignaturesSection(envelopes: viewModel.envelopes, tenantID: viewModel.account?.tenantID) { openEnvelope = $0 }
            }
            if !viewModel.conditionReports.isEmpty {
                TenantConditionReportsSection(reports: viewModel.conditionReports) { openReport = $0 }
            }
            if let lease = viewModel.lease {
                leaseSection(lease)
            }
            if let account = viewModel.account {
                contactSection(account.landlord)
            }
            }
            // Every section a paper panel, as in the staff app.
            .inkFormRows()
        }
        .inkList()
        .listStyle(.insetGrouped)
        .navigationTitle("Hi, \(viewModel.firstName)")
        .navigationSubtitle(viewModel.lease.map { "\($0.unitName) · \($0.propertyName)" } ?? "")
        .refreshable {
            async let portal: Void = viewModel.load()
            async let online: Void? = payOnline?.load()
            async let reporting: Void? = rentReporting?.load()
            async let insured: Void? = insurance?.load()
            _ = await (portal, online, reporting, insured)
        }
        .task {
            if payOnline == nil { payOnline = TenantPayOnlineViewModel(container: container) }
            if rentReporting == nil { rentReporting = TenantRentReportingViewModel(container: container) }
            if insurance == nil { insurance = TenantInsuranceViewModel(container: container) }
            async let online: Void? = payOnline?.load()
            async let reporting: Void? = rentReporting?.load()
            async let insured: Void? = insurance?.load()
            _ = await (online, reporting, insured)
        }
        .sheet(item: $openEnvelope, onDismiss: { Task { await viewModel.loadEnvelopes() } }) { detail in
            NavigationStack {
                TenantEnvelopeView(envelopeID: detail.envelope.id.description, tenantID: viewModel.account?.tenantID, container: container)
            }
        }
        .sheet(item: $openReport, onDismiss: { Task { await viewModel.loadConditionReports() } }) { report in
            NavigationStack {
                TenantConditionReportView(reportID: report.id.description, container: container)
            }
        }
    }

    // MARK: Stage

    /// Purr up top with the one thing that matters: is rent paid.
    private var stage: some View {
        let owing = (viewModel.ledger?.balance ?? 0) > 0
        return PurrStageSection(mood: owing ? .rentDue : .allCaughtUp, mark: owing ? .sweat : .sparkles) {
            if owing {
                ShoutBubble { Text("You have rent owing.") }
            } else {
                SayBubble { Text(viewModel.ledger == nil ? "Getting your home ready…" : "Your rent is up to date.") }
            }
        }
    }

    // MARK: Rent

    private func rentSection(_ ledger: TenantLedger) -> some View {
        Section {
            LabeledContent("Balance") {
                if ledger.balance > 0 {
                    Text("\(ledger.balance.formatted(.cad)) owing")
                        .foregroundStyle(.red)
                        .monospacedDigit()
                } else {
                    StatusLabel("Up to date", role: .positive)
                }
            }
            if let due = viewModel.nextRentDue {
                LabeledContent("Next rent") {
                    Text("\(ledger.monthlyRent.formatted(.cad)) on \(due.formatted(.dateTime.month(.abbreviated).day()))")
                        .monospacedDigit()
                }
            }
            Button("See Payments", systemImage: "list.bullet.rectangle") { selectedTab = .payments }
        } header: {
            Text("Rent")
        } footer: {
            if let since = ledger.oldestUnpaidMonth {
                Text("Rent has been owing since \(since.monthTitle). If you've already paid, it may not be recorded yet. Message your landlord to check.")
            }
        }
    }

    private func howToPaySection(_ landlord: LandlordContact) -> some View {
        Section {
            LabeledContent("Interac e-Transfer to") {
                Text(landlord.eTransferEmail)
                    .textSelection(.enabled)
            }
        } header: {
            Text("How to Pay")
        } footer: {
            Text("Put your unit number in the message. Your landlord records your payment when it arrives, and you can get a receipt for it from Payments.")
        }
    }

    // MARK: Requests

    private var requestsSection: some View {
        Section {
            if viewModel.openRequests.isEmpty {
                Text("No open requests.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.openRequests.prefix(3)) { ticket in
                    NavigationLink {
                        TenantRequestDetailView(ticket: ticket, tracker: viewModel.visitTracker)
                    } label: {
                        TenantRequestRow(ticket: ticket)
                    }
                }
                if viewModel.openRequests.count > 3 {
                    Button("See All \(viewModel.openRequests.count)") { selectedTab = .requests }
                }
            }
            Button("Report a Problem", systemImage: AppSymbol.add.rawValue, action: onReportProblem)
        } header: {
            Text("Repairs")
        }
    }

    // MARK: Viewings

    /// When people are coming to see the home. Times are Toronto time;
    /// who booked stays private.
    private var viewingsSection: some View {
        Section {
            ForEach(viewModel.viewings) { slot in
                LabeledContent {
                    Text(slot.isGroup ? "Open house" : "Viewing")
                } label: {
                    Text(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.wide).month(.abbreviated).day())))
                    Text(PropertyTime.range(slot.startsAt, slot.endsAt))
                }
            }
        } header: {
            Text("Viewings in your home")
        } footer: {
            Text("Since your tenancy is ending, your landlord can show your home between 8 a.m. and 8 p.m. If a time is hard for you, message them.")
        }
    }

    // MARK: Lease

    private func leaseSection(_ lease: LeaseSummary) -> some View {
        Section {
            LabeledContent("Home", value: "\(lease.unitName), \(lease.propertyName)")
            LabeledContent("Term", value: lease.termText)
            LabeledContent("Monthly rent") { Text(lease.rent, format: .cad) }
            LabeledContent("Last month's rent deposit") { Text(lease.deposit, format: .cad) }
        } header: {
            Text("Lease")
        } footer: {
            if viewModel.isRenewalDue {
                Text("Your lease ends soon. If you stay, it carries on month to month in Ontario; you don't have to sign a new one.")
            }
        }
    }

    // MARK: Contact

    private func contactSection(_ landlord: LandlordContact) -> some View {
        Section {
            Button("Message \(landlord.name)", systemImage: AppSymbol.messages.rawValue) { selectedTab = .messages }
            if let url = URL(string: "mailto:\(landlord.email)") {
                Link(destination: url) {
                    Label(landlord.email, systemImage: AppSymbol.email.rawValue)
                }
            }
            if let phone = landlord.phone,
               let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                Link(destination: url) {
                    Label(phone, systemImage: AppSymbol.phone.rawValue)
                }
            }
        } header: {
            Text("Your Landlord")
        }
    }
}
