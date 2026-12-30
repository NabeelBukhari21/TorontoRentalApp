//
//  MaintenanceInbox.swift
//  RentalApp (Purrperty)
//
//  Maintenance — The inbox: urgent requests first, as big cards you swipe
//  through; then the work as eared tabs (New, In progress, Scheduled,
//  Done), each request with a button to move it on.
//

import SwiftUI

// MARK: - Shared parts

extension TicketStatus {
    var accent: DSAccent {
        switch self {
        case .new: .sky
        case .scheduled: .blush
        case .inProgress: .gold
        case .done: .mint
        }
    }
}

/// The search field for requests, in the app's type.
struct MaintenanceSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(DS.Typography.brandFixed(15, weight: .bold)).foregroundStyle(DS.Colors.textSecondary)
            TextField("Search repairs, units, homes", text: $text)
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(minHeight: 50)
        .inkPanel(radius: 18, lift: .ink)
    }
}

/// Loading, failed or nothing found. Purr, on stage above, does the acting.
struct MaintenanceListStates: View {
    let viewModel: MaintenanceInboxViewModel

    var body: some View {
        if viewModel.isLoading {
            DSListSkeleton(rows: 5)
        } else if let error = viewModel.error {
            DSErrorView(error: error) { await viewModel.retry() }
        } else if viewModel.isEmpty {
            let searching = !viewModel.searchText.trimmingCharacters(in: .whitespaces).isEmpty
            VStack(spacing: 8) {
                Text(searching ? "No repairs match \u{201C}\(viewModel.searchText)\u{201D}" : "Nothing broken")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                Text(searching ? "Try a unit, a home or a word from the request." : "New requests from tenants show up here.")
                    .font(DS.Typography.brand(.subheadline))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
        }
    }
}

/// A little capsule: status, photos, who's on it.
private struct TicketPill: View {
    let text: String
    let symbol: String
    let accent: DSAccent

    var body: some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(DS.Typography.brand(.caption, weight: .bold))
            .foregroundStyle(accent == .cherry ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(accent == .cherry ? DS.Colors.brand : accent == .gold ? DS.Ink.gold : DS.Colors.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 2))
    }
}

/// Who's on it: the vendor's face and first name, or a nudge to find one.
private struct TicketVendorLabel: View {
    let ticket: MaintenanceTicket

    var body: some View {
        if let vendor = ticket.vendor {
            HStack(spacing: 5) {
                DSAvatar(name: vendor.name, size: .small)
                Text(vendor.name.split(separator: " ").first.map(String.init) ?? vendor.name)
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        } else if ticket.status != .done {
            TicketPill(text: "Needs a vendor", symbol: "person.fill.questionmark", accent: .cherry)
        }
    }
}

/// A request as a card: its kind as a tile in the priority's colour, what
/// and where, then its status, photos and who's on it.
struct MaintenanceTicketCard: View {
    let ticket: MaintenanceTicket
    /// Off where the tab it sits under already says its status.
    var showsStatus = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: ticket.category.icon, accent: ticket.priority.accent, size: 44, lifts: false)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ticket.title)
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text(ticket.createdAgo)
                            .font(DS.Typography.brand(.caption, weight: .semibold))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Text("\(ticket.unitName) · \(ticket.propertyName)")
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
            HStack(spacing: 6) {
                if ticket.priority == .urgent || ticket.priority == .high {
                    TicketPill(text: ticket.priority.title, symbol: ticket.priority.icon, accent: ticket.priority.accent)
                }
                if showsStatus {
                    TicketPill(text: ticket.status.title, symbol: ticket.status.icon, accent: ticket.status.accent)
                }
                if ticket.photoCount > 0 {
                    Label("\(ticket.photoCount)", systemImage: "camera.fill")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                TicketVendorLabel(ticket: ticket)
            }
        }
        .padding(14)
        .inkPanel(radius: 20, lift: ticket.priority == .urgent && ticket.status != .done ? .hot : .soft)
        .contentShape(.rect)
    }
}

// MARK: - Inbox

struct MaintenanceInbox: View {
    @Bindable var viewModel: MaintenanceInboxViewModel
    let onOpen: (MaintenanceTicket) -> Void
    let onNew: () -> Void
    @State private var step: TicketStatus = .new
    @Environment(\.feedback) private var feedback
    @Environment(AppRouter.self) private var router

    /// The work in the app's order, the same as the request's own
    /// workflow: assigning a vendor puts it in progress, then a visit is
    /// booked, then it's done.
    private static let flow: [TicketStatus] = TicketStatus.allCases

    private var urgent: [MaintenanceTicket] {
        viewModel.filteredTickets.filter { $0.priority == .urgent && $0.status != .done }
    }

    var body: some View {
        MangaTabPage(title: "Maintenance", eyebrow: eyebrow, mood: mood, mark: urgent.isEmpty ? nil : .anger, game: .tools, isRoomy: isBare,
                     onRefresh: { await viewModel.refresh() }) {
            if let first = urgent.first {
                ShoutBubble {
                    Text("\(Text("\(urgent.count) urgent!").foregroundStyle(DS.Colors.brandInk)) Start with \(first.title.lowercased()) at \(first.propertyName).")
                        .lineLimit(3)
                }
            } else {
                SayBubble { Text(!viewModel.hasLoaded ? "One sec, checking the pipes…" : viewModel.openCount > 0 ? "Nothing urgent. \(viewModel.openCount) open, all in hand." : "Nothing broken. Enjoy it.") }
            }
        } trailing: {
            InkIconButton(symbol: "plus", label: "New request", isHot: true, action: onNew)
        } content: {
            // Nothing to search yet: Purr has the page.
            if !isBare { MaintenanceSearchField(text: $viewModel.searchText) }
            MaintenanceListStates(viewModel: viewModel)

            if isBare {
                SakugaButton(title: "Report a Repair", symbol: "plus", isFullWidth: true, action: onNew)
            }

            if !viewModel.isLoading, viewModel.error == nil, !viewModel.isEmpty {
                urgentSection
                    .onChange(of: urgent.map(\.id), initial: true) { _, ids in viewModel.noteUrgent(ids) }
                sectionTitle("The work", count: nil, accent: .sky)
                SakugaTabs(values: Self.flow,
                           title: { "\($0.title) \(viewModel.columnTickets($0).count)" },
                           selection: $step)
                    .padding(.top, 14).padding(.trailing, 5)
                stepList
            }
        }
        .animation(DS.Motion.smooth, value: viewModel.filteredTickets.map(\.id))
    }

    /// No requests at all, rather than none matching.
    private var isBare: Bool {
        !viewModel.isLoading && viewModel.error == nil && viewModel.isEmpty
            && viewModel.searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var eyebrow: String? {
        guard viewModel.hasLoaded else { return nil }
        return viewModel.openCount == 0 ? "Nothing open" : "\(viewModel.openCount) open · \(viewModel.averageResolutionText) to fix"
    }

    private var mood: PurrMood {
        viewModel.urgentCount > 0 ? .urgentIssue : viewModel.openCount > 0 ? .builder : .noRequests
    }

    // MARK: Urgent

    @ViewBuilder private var urgentSection: some View {
        if urgent.isEmpty {
            HStack(spacing: 10) {
                IconTile(symbol: "checkmark", accent: .mint, size: 40, lifts: false)
                Text("Nothing urgent right now.")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .inkPanel(radius: 20)
        } else {
            sectionTitle("Urgent first", count: urgent.count, accent: .cherry)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(urgent) { ticket in
                        Button { onOpen(ticket) } label: { urgentCard(ticket) }
                            .buttonStyle(SquishStyle(scale: 0.96))
                            .zoomSource(for: .maintenanceDetail(requestID: ticket.id))
                            .shakeOnce(viewModel.arrivedUrgent.contains(ticket.id), canPlay: router.activeSheet == nil) {
                                viewModel.spendArrival(ticket.id)
                            }
                    }
                }
                .padding(.horizontal, 1)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private func sectionTitle(_ title: String, count: Int?, accent: DSAccent) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            if let count {
                Text(count, format: .number)
                    .font(DS.Typography.brandFixed(13))
                    .foregroundStyle(accent.ink)
                    .padding(.horizontal, 8).frame(minHeight: 22)
                    .background(accent.tint, in: Capsule())
            }
            Spacer()
        }
        .padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
    }

    /// An urgent request, big: what, where, what the tenant said, who's on it.
    private func urgentCard(_ ticket: MaintenanceTicket) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                IconTile(symbol: ticket.category.icon, accent: .cherry, size: 50)
                Spacer()
                Text(ticket.createdAgo)
                    .font(DS.Typography.brand(.caption, weight: .bold))
                    .foregroundStyle(DS.Colors.brandInk)
            }
            Text(ticket.title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text("\(ticket.unitName) · \(ticket.propertyName)")
                .font(DS.Typography.brand(.subheadline, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
                .lineLimit(1)
            Text(ticket.description)
                .font(DS.Typography.brand(.footnote))
                .foregroundStyle(DS.Colors.textSecondary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            HStack(spacing: 6) {
                TicketPill(text: ticket.status.title, symbol: ticket.status.icon, accent: ticket.status.accent)
                Spacer(minLength: 0)
                TicketVendorLabel(ticket: ticket)
            }
        }
        .padding(16)
        .frame(width: 270, alignment: .leading)
        .inkPanel(radius: 22, lift: .hot)
    }

    // MARK: Steps

    @ViewBuilder private var stepList: some View {
        let tickets = viewModel.columnTickets(step)
        if tickets.isEmpty {
            HStack(spacing: 10) {
                IconTile(symbol: step.icon, accent: step.accent, size: 40, lifts: false)
                Text("Nothing \(step.title.lowercased()) right now.")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .inkPanel(radius: 20)
        }
        LazyVStack(spacing: 6) {
            ForEach(tickets) { ticket in
                VStack(spacing: 0) {
                    Button { onOpen(ticket) } label: { MaintenanceTicketCard(ticket: ticket, showsStatus: false) }
                        // Urgent ones already zoom from the row above.
                        .zoomSource(for: .maintenanceDetail(requestID: ticket.id), isEnabled: ticket.priority != .urgent)
                        .buttonStyle(SquishStyle(scale: 0.97))
                        .contextMenu { moveMenu(ticket) }
                    moveBar(ticket)
                }
                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
            }
        }
    }

    /// Under each card: send it on to the next step, or anywhere else.
    /// A slim link row, so the list shows more requests per screen; the
    /// same moves are on a long press of the card.
    private func moveBar(_ ticket: MaintenanceTicket) -> some View {
        let index = Self.flow.firstIndex(of: ticket.status) ?? 0
        let next = index + 1 < Self.flow.count ? Self.flow[index + 1] : nil
        return HStack(spacing: 8) {
            if let next {
                Button {
                    move(ticket, to: next)
                } label: {
                    Label("Move to \(next.title)", systemImage: "arrow.right")
                        .font(DS.Typography.brand(.footnote, weight: .bold))
                        .foregroundStyle(DS.Colors.brandInk)
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.94))
            }
            Spacer(minLength: 0)
            Menu {
                moveMenu(ticket, except: next)
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.brandFixed(15, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 44, height: 32)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Move somewhere else")
        }
        .padding(.horizontal, 14).padding(.top, 2)
    }

    @ViewBuilder
    private func moveMenu(_ ticket: MaintenanceTicket, except next: TicketStatus? = nil) -> some View {
        ForEach(Self.flow.filter { $0 != ticket.status && $0 != next }) { status in
            Button("Move to \(status.title)", systemImage: status.icon) { move(ticket, to: status) }
        }
    }

    private func move(_ ticket: MaintenanceTicket, to status: TicketStatus) {
        feedback?.play(status == .done ? .stamp : .tap)
        Task { await viewModel.move(ticket.id, to: status) }
    }
}
