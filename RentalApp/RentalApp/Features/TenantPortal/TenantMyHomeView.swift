//
//  TenantMyHomeView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — My home: the lease in three numbers, the landlord a tap
//  away, and the paperwork, signed or not. Where to look things up, so
//  Home doesn't have to say it all.
//

import SwiftUI
import QuickLook

struct TenantMyHomeView: View {

    let viewModel: TenantPortalViewModel
    @Bindable var insurance: TenantInsuranceViewModel
    let onMessage: () -> Void

    @State private var openReport: Domain.Inspection?
    @State private var openEnvelope: EnvelopeDetail?
    @Environment(\.container) private var container
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PurrPlayStage(mood: .keysReady, game: .keys, purrSize: 190) {
                    SayBubble { Text(viewModel.lease.map { "\($0.unitName) at \($0.propertyName). Ours!" } ?? "Home sweet home.") }
                }
                if let lease = viewModel.lease { leaseCard(lease) }
                if !viewModel.viewings.isEmpty { viewings }
                if let landlord = viewModel.account?.landlord { contact(landlord) }
                papers
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(DS.Colors.background)
        .navigationTitle("My home")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openEnvelope, onDismiss: { Task { await viewModel.loadEnvelopes() } }) { detail in
            TenantEnvelopeView(envelopeID: detail.envelope.id.description, tenantID: viewModel.account?.tenantID, container: container)
        }
        .sheet(item: $openReport, onDismiss: { Task { await viewModel.loadConditionReports() } }) { report in
            NavigationStack { TenantConditionReportView(reportID: report.id.description, container: container) }
        }
        .quickLookPreview($insurance.previewURL)
    }

    // MARK: Lease

    private func leaseCard(_ lease: LeaseSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            InkLabel(text: "Lease", info: lease.end == nil
                     ? "You're month to month: your lease carries on until you or your landlord ends it properly."
                     : "When the term ends you can stay. In Ontario it carries on month to month; you don't have to sign a new one.")
            HStack(spacing: 12) {
                fact("Rent", lease.rent.formatted(.cad))
                fact("Deposit", lease.deposit.formatted(.cad))
                fact(lease.end == nil ? "Term" : "Ends", lease.end?.formatted(.dateTime.month(.abbreviated).year()) ?? "Monthly")
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 74)
        .inkPanel(radius: 18)
        .accessibilityElement(children: .combine)
    }

    // MARK: Viewings

    private var viewings: some View {
        VStack(alignment: .leading, spacing: 12) {
            InkLabel(text: "Viewings here", info: "Your tenancy is ending, so your landlord can show your home between 8 a.m. and 8 p.m. If a time is hard for you, message them.")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(viewModel.viewings) { slot in
                    HStack {
                        Text(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.wide).month(.abbreviated).day())))
                            .font(DS.Typography.brand(.headline, weight: .bold))
                        Spacer()
                        Text(PropertyTime.range(slot.startsAt, slot.endsAt))
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .inkPanel(radius: 18)
        }
    }

    // MARK: Landlord

    private func contact(_ landlord: LandlordContact) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            InkLabel(text: landlord.name)
            HStack(spacing: 14) {
                InkTile(symbol: "bubble.left.and.bubble.right.fill", accent: .sky, title: "Message", action: onMessage)
                if let phone = landlord.phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                    InkTile(symbol: "phone.fill", accent: .mint, title: "Call") { openURL(url) }
                        .accessibilityHint(phone)
                }
                if let url = URL(string: "mailto:\(landlord.email)") {
                    InkTile(symbol: "envelope.fill", accent: .gold, title: "Email") { openURL(url) }
                        .accessibilityHint(landlord.email)
                }
            }
        }
    }

    // MARK: Papers

    @ViewBuilder private var papers: some View {
        let hasInsurance = insurance.status?.policy != nil
        if !viewModel.envelopes.isEmpty || !viewModel.conditionReports.isEmpty || insurance.status != nil {
            VStack(alignment: .leading, spacing: 12) {
                InkLabel(text: "Papers")
                ForEach(viewModel.envelopes) { detail in
                    let toSign = viewModel.envelopesToSign.contains { $0.id == detail.id }
                    paper(detail.envelope.title, note: toSign ? "Sign" : detail.envelope.status == .completed ? "Signed" : "Waiting",
                          style: toSign ? .hot : detail.envelope.status == .completed ? .mint : .plain, symbol: "signature") { openEnvelope = detail }
                }
                ForEach(viewModel.conditionReports) { report in
                    let toSign = report.tenantSignedAt == nil
                    paper(report.kind == .moveOut ? "Move-out report" : "Move-in report", note: toSign ? "Sign" : "Signed",
                          style: toSign ? .hot : .mint, symbol: "checklist") { openReport = report }
                }
                if let status = insurance.status {
                    paper("Insurance", note: insuranceNote(status.state), style: status.state == .ok ? .mint : status.state.needsAttention && status.state != .submitted ? .hot : .plain,
                          symbol: "shield.fill") {
                        if hasInsurance, [.ok, .submitted].contains(status.state) {
                            Task { await insurance.preview() }
                        } else {
                            insurance.startAdding()
                        }
                    }
                    if !hasInsurance || status.state == .expired, let url = InsurancePartners.tenantQuoteURL {
                        Link(destination: url) {
                            Label("Need insurance? Get a quote from \(InsurancePartners.tenantPartnerName)", systemImage: "arrow.up.right")
                                .font(DS.Typography.brand(.subheadline, weight: .semibold))
                                .foregroundStyle(DS.Colors.brandInk)
                                .frame(minHeight: 44)
                        }
                        .accessibilityHint("Any insurer works")
                    }
                }
            }
        }
    }

    private func insuranceNote(_ state: InsuranceState) -> String {
        switch state {
        case .submitted: "Being checked"
        case .ok: "Covered"
        case .optional: "Optional"
        case .expiring: "Ends soon"
        case .expired: "Ended"
        case .rejected: "Send again"
        case .missing: "Add"
        }
    }

    private func paper(_ title: String, note: String, style: InkChip.Style, symbol: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, accent: style == .hot ? .cherry : .sky, size: 40, lifts: false)
                Text(title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                InkChip(text: note, style: style)
            }
            .padding(12)
            .inkPanel(radius: 18, lift: style == .hot ? .hot : .soft)
            .contentShape(.rect)
        }
        .buttonStyle(SquishStyle(scale: 0.98))
    }
}
