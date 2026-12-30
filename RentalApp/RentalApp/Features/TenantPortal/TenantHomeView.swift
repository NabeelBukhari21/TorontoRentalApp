//
//  TenantHomeView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Home: Purr in whatever costume he's earned, is the rent
//  paid, the trophies, only what needs doing, and four big ways in. The
//  lease, the paperwork and the landlord's details live in My home.
//

import SwiftUI

struct TenantHomeView: View {

    let viewModel: TenantPortalViewModel
    let insurance: TenantInsuranceViewModel
    let rewards: TenantRewards?
    let closet: TenantCloset
    let onOpen: (TenantPortalView.Page) -> Void
    let onTab: (TenantPortalView.PortalTab) -> Void
    let onReportProblem: () -> Void
    let onAccount: () -> Void
    let onRefresh: () async -> Void

    @State private var openReport: Domain.Inspection?
    @State private var openEnvelope: EnvelopeDetail?
    @Environment(\.container) private var container

    private var owing: Int { max(0, viewModel.ledger?.balance ?? 0) }

    var body: some View {
        MangaTabPage(title: "Hi, \(viewModel.firstName)",
                     eyebrow: viewModel.lease.map { "\($0.unitName) · \($0.propertyName)" },
                     mood: mood, mark: mark, game: .keys, isRoomy: true, onRefresh: onRefresh) {
            if owing > 0 {
                ShoutBubble { Text("\(owing.formatted(.cad)) of rent is owing!") }
            } else {
                SayBubble { Text(line) }
            }
        } trailing: {
            InkIconButton(symbol: "person.fill", label: "Account and settings", action: onAccount)
        } content: {
            if let ledger = viewModel.ledger { rentCard(ledger) }
            if !quests.isEmpty { questList }
            if let rewards {
                Button { onOpen(.trophies) } label: { TenantTrophyCard(rewards: rewards) }
                    .buttonStyle(SquishStyle(scale: 0.98))
            }
            shortcuts
        }
        .sheet(item: $openEnvelope, onDismiss: { Task { await viewModel.loadEnvelopes() } }) { detail in
            TenantEnvelopeView(envelopeID: detail.envelope.id.description, tenantID: viewModel.account?.tenantID, container: container)
        }
        .sheet(item: $openReport, onDismiss: { Task { await viewModel.loadConditionReports() } }) { report in
            NavigationStack {
                TenantConditionReportView(reportID: report.id.description, container: container)
            }
        }
    }

    // MARK: Purr

    private var mood: PurrMood {
        if owing > 0 { return .rentDue }
        return closet.worn?.costume ?? .welcome
    }

    private var mark: EmotionMark? {
        if owing > 0 { return .sweat }
        return quests.isEmpty ? .sparkles : .exclaim
    }

    private var line: String {
        switch quests.count {
        case 0: "All good at home. Wanna play?"
        case 1: "One little thing needs you."
        default: "\(quests.count) little things need you."
        }
    }

    // MARK: Rent

    private func rentCard(_ ledger: TenantLedger) -> some View {
        Button { onTab(.rent) } label: {
            InkBannerCard(title: "Rent", lift: owing > 0 ? .hot : .ink) {
                if let days = daysToRent, owing == 0 { Text(days == 1 ? "due tomorrow" : "due in \(days) days") }
            } content: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(owing > 0 ? "You owe" : "Next up")
                            .font(DS.Typography.brand(.footnote, weight: .semibold))
                            .foregroundStyle(DS.Colors.textSecondary)
                        Text(owing > 0 ? owing : ledger.monthlyRent, format: .cad)
                            .font(DS.Typography.brandFixed(38, weight: .bold))
                            .foregroundStyle(owing > 0 ? DS.Colors.brandInk : DS.Colors.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if owing == 0, let due = viewModel.nextRentDue {
                            Text(due.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                                .font(DS.Typography.brand(.subheadline))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if owing > 0 {
                        HStack(spacing: 6) {
                            Text("Pay")
                            Image(systemName: "arrow.right")
                        }
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .inkPanel(radius: 16, lift: .ink, fill: DS.Colors.brand, drop: CGSize(width: 3, height: 4))
                    } else {
                        PaidSeal(size: 84)
                    }
                }
            }
        }
        .buttonStyle(SquishStyle(scale: 0.98))
        .accessibilityHint("Opens Rent")
    }

    private var daysToRent: Int? {
        viewModel.nextRentDue.flatMap {
            Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: $0).day
        }
    }

    // MARK: Needs you

    /// One thing to do, or about to happen.
    private struct Quest: Identifiable {
        let id: String
        let symbol: String
        let accent: DSAccent
        let title: String
        let detail: String
        let open: () -> Void
    }

    private var quests: [Quest] {
        var list: [Quest] = viewModel.envelopesToSign.map { detail in
            Quest(id: "sign-\(detail.id)", symbol: "signature", accent: .cherry, title: "Sign a document",
                  detail: detail.envelope.title) { openEnvelope = detail }
        }
        list += viewModel.reportsToSign.map { report in
            Quest(id: "report-\(report.id)", symbol: "checklist", accent: .cherry,
                  title: report.kind == .moveOut ? "Check the move-out report" : "Check the move-in report",
                  detail: "Read it, then sign") { openReport = report }
        }
        if let state = insurance.status?.state, let ask = insuranceAsk(state) {
            list.append(Quest(id: "insurance", symbol: "shield.fill", accent: .gold, title: ask.title, detail: ask.detail) {
                insurance.startAdding()
            })
        }
        list += viewModel.openRequests.filter { $0.status == .scheduled }.map { ticket in
            Quest(id: "visit-\(ticket.id)", symbol: ticket.category.icon, accent: .sky, title: "Repair visit booked",
                  detail: ticket.scheduledVisit?.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()) ?? ticket.title) {
                onOpen(.request(id: ticket.id))
            }
        }
        list += viewModel.viewings.prefix(2).map { slot in
            Quest(id: "viewing-\(slot.id)", symbol: "eye.fill", accent: .sky, title: slot.isGroup ? "Open house here" : "Someone's viewing your home",
                  detail: "\(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.wide)))), \(PropertyTime.range(slot.startsAt, slot.endsAt))") {
                onOpen(.myHome)
            }
        }
        if viewModel.isRenewalDue, let end = viewModel.lease?.end {
            list.append(Quest(id: "renewal", symbol: "calendar.badge.clock", accent: .gold, title: "Your lease term ends soon",
                              detail: "\(end.formatted(.dateTime.month(.wide).day())). You can stay on.") { onOpen(.myHome) })
        }
        return list
    }

    private func insuranceAsk(_ state: InsuranceState) -> (title: String, detail: String)? {
        switch state {
        case .missing: ("Show your insurance", "Your lease asks for it")
        case .rejected: ("Send your insurance again", "Your landlord needs a new one")
        case .expired: ("Your insurance has ended", "Add the new one")
        case .expiring: ("Your insurance ends soon", "Add the new one when you have it")
        case .submitted, .ok, .optional: nil
        }
    }

    private var questList: some View {
        VStack(spacing: 14) {
            ForEach(quests) { quest in
                Button(action: quest.open) {
                    HStack(spacing: 14) {
                        IconTile(symbol: quest.symbol, accent: quest.accent, size: 46)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(quest.title)
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text(quest.detail)
                                .font(DS.Typography.brand(.subheadline))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .lineLimit(1)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right")
                            .font(DS.Typography.brandFixed(15, weight: .black))
                            .foregroundStyle(DS.Colors.brandInk)
                    }
                    .padding(14)
                    .inkPanel(radius: 20, lift: .hot)
                    .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.97))
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Ways in

    private var shortcuts: some View {
        InkTileGrid() {
            InkTile(symbol: "wrench.adjustable.fill", accent: .cherry, title: "Something's broken", action: onReportProblem)
            InkTile(symbol: "magnifyingglass", accent: .gold, title: "Ask about my home") { onTab(.guide) }
            InkTile(symbol: "bubble.left.and.bubble.right.fill", accent: .sky, title: "Message landlord") { onTab(.messages) }
            InkTile(symbol: "key.fill", accent: .mint, title: "My home") { onOpen(.myHome) }
        }
    }
}
