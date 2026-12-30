//
//  TenantRequestsView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Repairs: one big button to report something, then each
//  repair as a card that shows how far along it is. A repair's own page
//  says where it's at, who's coming and what's been said. Managing the
//  work is the landlord's.
//

import SwiftUI

struct TenantRequestsView: View {

    let viewModel: TenantPortalViewModel
    let onReportProblem: () -> Void
    @State private var showsFixed = false

    private var open: [MaintenanceTicket] { viewModel.openRequests }
    private var shown: [MaintenanceTicket] { showsFixed ? viewModel.closedRequests : open }

    var body: some View {
        MangaTabPage(title: "Repairs", mood: open.isEmpty ? .noRequests : .maintenanceHome, mark: open.isEmpty ? nil : .exclaim,
                     game: .tools, isRoomy: true, onRefresh: { await viewModel.load() }) {
            SayBubble { Text(line) }
        } content: {
            SakugaButton(title: "Something's Broken", symbol: "plus", isFullWidth: true, action: onReportProblem)
                .padding(.bottom, 4)
            if !viewModel.closedRequests.isEmpty {
                SakugaTabs(titles: ["Open \(open.count)", "Fixed \(viewModel.closedRequests.count)"],
                           selection: Binding(get: { showsFixed ? 1 : 0 }, set: { showsFixed = $0 == 1 }))
                    .padding(.top, 14).padding(.trailing, 5)
            }
            VStack(spacing: 16) {
                ForEach(shown) { ticket in
                    NavigationLink(value: TenantPortalView.Page.request(id: ticket.id)) { TenantRepairCard(ticket: ticket) }
                        .buttonStyle(SquishStyle(scale: 0.97))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            if shown.isEmpty, !viewModel.requests.isEmpty {
                Text(showsFixed ? "Fixed repairs collect here." : "Nothing open. Lovely.")
                    .font(DS.Typography.brand(.subheadline))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .animation(DS.Motion.smooth, value: shown.map(\.id))
    }

    private var line: String {
        if let visit = open.first(where: { $0.status == .scheduled })?.scheduledVisit {
            return "Someone's coming \(visit.formatted(.dateTime.weekday(.wide)))!"
        }
        switch open.count {
        case 0: return "Nothing broken. Catch!"
        case 1: return "On it! One repair on the go."
        default: return "On it! \(open.count) repairs on the go."
        }
    }
}

// MARK: - Card

/// A repair at a glance: what, and how many of its four steps are done.
struct TenantRepairCard: View {

    let ticket: MaintenanceTicket

    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: ticket.category.icon, accent: ticket.status == .done ? .mint : ticket.category.accent, size: 50)
            VStack(alignment: .leading, spacing: 6) {
                Text(ticket.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { i in
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(i <= ticket.status.tenantStep ? (ticket.status == .done ? DS.Colors.accentMint : DS.Colors.brand) : DS.Ink.tone)
                    }
                    Text(ticket.status.tenantTitle)
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .padding(.leading, 4)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward")
                .font(DS.Typography.brandFixed(14, weight: .bold))
                .foregroundStyle(DS.Colors.textSecondary)
        }
        .padding(14)
        .inkPanel(radius: 20, lift: ticket.status == .scheduled ? .hot : .soft)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ticket.title). \(ticket.status.tenantTitle)")
    }
}

// MARK: - Detail

struct TenantRequestDetailView: View {

    let requestID: String
    let viewModel: TenantPortalViewModel
    let onMessage: () -> Void
    let onReportAgain: () -> Void

    private var ticket: MaintenanceTicket? { viewModel.requests.first { $0.id == requestID } }

    var body: some View {
        Group {
            if let ticket {
                content(ticket)
            } else {
                ContentUnavailableView { PurrLabel("Request not found", mood: .notFound) }
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Repair")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ ticket: MaintenanceTicket) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PurrPlayStage(mood: ticket.purrMood, mark: ticket.status == .done ? .sparkles : nil, game: .tools, purrSize: 200) {
                    SayBubble { Text(ticket.status.tenantLine) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(ticket.title)
                        .font(DS.Typography.brand(.title2, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if !ticket.description.isEmpty {
                        Text(ticket.description)
                            .font(DS.Typography.brand(.body))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                InkStepTrack(names: ["Sent", "Working", "Visit", "Fixed"], current: ticket.status.tenantStep, isComplete: ticket.status == .done)
                if ticket.status != .done { who(ticket) }
                if !ticket.comments.isEmpty { updates(ticket) }
                HStack(spacing: 16) {
                    InkTile(symbol: "bubble.left.and.bubble.right.fill", accent: .sky, title: "Message landlord", action: onMessage)
                    if ticket.status == .done {
                        InkTile(symbol: "arrow.uturn.backward", accent: .cherry, title: "Still broken?", action: onReportAgain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    /// Who's coming and when, once that's known.
    @ViewBuilder private func who(_ ticket: MaintenanceTicket) -> some View {
        if ticket.vendor != nil || ticket.scheduledVisit != nil {
            InkBannerCard(title: ticket.status == .scheduled ? "Your visit" : "Who's on it", lift: .soft) {
                VStack(alignment: .leading, spacing: 14) {
                    if let visit = ticket.scheduledVisit, ticket.status == .scheduled {
                        HStack(spacing: 0) {
                            Text(visit.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()))
                                .font(DS.Typography.brand(.title3, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            SakugaHint(text: ticket.access?.permissionToEnter == true
                                       ? "You said they can come in (\(ticket.access?.window.rawValue.lowercased() ?? "any time"))."
                                       : "You'll get 24 hours' written notice first, unless it's an emergency.", glyph: "i")
                        }
                    }
                    if let vendor = ticket.vendor {
                        HStack(spacing: 12) {
                            DSAvatar(name: vendor.name, size: .medium)
                                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(vendor.name).font(DS.Typography.brand(.headline, weight: .bold)).foregroundStyle(DS.Colors.textPrimary)
                                Text(vendor.company).font(DS.Typography.brand(.subheadline)).foregroundStyle(DS.Colors.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if RepairVisitTrackingRows.applies(to: ticket) {
                        RepairVisitTrackingRows(ticket: ticket, tracker: viewModel.visitTracker)
                            .font(DS.Typography.brand(.subheadline, weight: .medium))
                    }
                }
            }
        }
    }

    /// What's been said, as speech.
    private func updates(_ ticket: MaintenanceTicket) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            InkLabel(text: "What's been said")
            ForEach(ticket.comments) { comment in
                let name = comment.isManager ? "Your landlord" : comment.author
                HStack(alignment: .top, spacing: 18) {
                    DSAvatar(name: name, size: .small)
                        .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(comment.text)
                            .font(DS.Typography.brand(.subheadline, weight: .medium))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(SayShape(tail: .leading, radius: 16).fill(DS.Ink.paper))
                            .overlay(SayShape(tail: .leading, radius: 16).stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)))
                        Text("\(name) · \(comment.time)")
                            .font(DS.Typography.brand(.caption))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Status Wording

extension TicketStatus {

    /// How a tenant would put it.
    var tenantTitle: String {
        switch self {
        case .new: "Sent"
        case .inProgress: "Being worked on"
        case .scheduled: "Visit booked"
        case .done: "Fixed"
        }
    }

    /// Which of Sent, Working, Visit, Fixed it's at.
    var tenantStep: Int {
        switch self {
        case .new: 0
        case .inProgress: 1
        case .scheduled: 2
        case .done: 3
        }
    }

    /// Progress, not a warning: work being done is good news.
    var role: StatusRole {
        switch self {
        case .new, .inProgress, .scheduled: .informational
        case .done: .positive
        }
    }

    /// Purr on where it's at.
    var tenantLine: String {
        switch self {
        case .new: "Your landlord has it. They'll be in touch."
        case .inProgress: "They're lining someone up."
        case .scheduled: "Someone's coming. I'll mind the door."
        case .done: "All fixed!"
        }
    }
}
