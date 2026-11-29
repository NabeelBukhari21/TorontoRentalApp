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

/// The big title, the counts under it, Purr, and the new-request button.
struct MaintenanceHeader: View {
    let viewModel: MaintenanceInboxViewModel
    let onNew: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Maintenance")
                    .font(DS.Typography.brand(34, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(subtitle)
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(viewModel.urgentCount > 0 ? DS.Colors.brandInk : DS.Colors.textSecondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            PurrMascot(mood: viewModel.urgentCount > 0 ? .urgentIssue : viewModel.openCount > 0 ? .builder : .noRequests,
                       size: 84, isInteractive: false)
                .padding(-8)
            Button(action: onNew) {
                IconTile(symbol: "plus", accent: .cherry, size: 44)
            }
            .buttonStyle(SquishStyle(scale: 0.9))
            .accessibilityLabel("New request")
        }
    }

    private var subtitle: String {
        if viewModel.openCount == 0 { return "Nothing open" }
        return viewModel.urgentCount > 0
            ? "\(viewModel.openCount) open · \(viewModel.urgentCount) urgent"
            : "\(viewModel.openCount) open"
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
        .frame(minHeight: 48)
        .background(DS.Colors.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Colors.outline, lineWidth: 1))
    }
}

/// Loading, failed or nothing found.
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
                PurrMascot(mood: searching ? .noResults : .noRequests, size: 120, isInteractive: false)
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
            .foregroundStyle(accent.ink)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(accent.tint, in: Capsule())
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
        .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(ticket.priority == .urgent && ticket.status != .done ? ticket.priority.accent.fill.opacity(0.55) : DS.Colors.outline,
                          lineWidth: ticket.priority == .urgent && ticket.status != .done ? 1.5 : 1))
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

    /// The work in the app's order, the same as the request's own
    /// workflow: assigning a vendor puts it in progress, then a visit is
    /// booked, then it's done.
    private static let flow: [TicketStatus] = TicketStatus.allCases

    private var urgent: [MaintenanceTicket] {
        viewModel.filteredTickets.filter { $0.priority == .urgent && $0.status != .done }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MaintenanceHeader(viewModel: viewModel, onNew: onNew)
                MaintenanceSearchField(text: $viewModel.searchText)
                MaintenanceListStates(viewModel: viewModel)

                if !viewModel.isLoading, viewModel.error == nil, !viewModel.isEmpty {
                    urgentSection
                    sectionTitle("The work", count: nil, accent: .sky)
                    SakugaTabs(values: Self.flow,
                               title: { "\($0.title) \(viewModel.columnTickets($0).count)" },
                               selection: $step)
                        .padding(.top, 14).padding(.trailing, 5)
                    stepList
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .purrRefreshable { await viewModel.refresh() }
        .animation(DS.Motion.smooth, value: viewModel.filteredTickets.map(\.id))
    }

    // MARK: Urgent

    @ViewBuilder private var urgentSection: some View {
        if urgent.isEmpty {
            HStack(spacing: 10) {
                PurrMascot(mood: .resolved, size: 56, isInteractive: false).padding(-6)
                Text("Nothing urgent right now.")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(DSAccent.mint.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            sectionTitle("Urgent first", count: urgent.count, accent: .cherry)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(urgent) { ticket in
                        Button { onOpen(ticket) } label: { urgentCard(ticket) }
                            .buttonStyle(SquishStyle(scale: 0.96))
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
        .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(DSAccent.cherry.fill.opacity(0.45), lineWidth: 1.5))
        .dsShadow(DS.Shadows.soft)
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
            .background(step.accent.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        LazyVStack(spacing: 10) {
            ForEach(tickets) { ticket in
                VStack(spacing: 0) {
                    Button { onOpen(ticket) } label: { MaintenanceTicketCard(ticket: ticket, showsStatus: false) }
                        .buttonStyle(SquishStyle(scale: 0.97))
                    moveBar(ticket)
                }
                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
            }
        }
    }

    /// Under each card: send it on to the next step, or anywhere else.
    private func moveBar(_ ticket: MaintenanceTicket) -> some View {
        let index = Self.flow.firstIndex(of: ticket.status) ?? 0
        let next = index + 1 < Self.flow.count ? Self.flow[index + 1] : nil
        return HStack(spacing: 8) {
            if let next {
                Button {
                    move(ticket, to: next)
                } label: {
                    Label("Move to \(next.title)", systemImage: "arrow.right")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(DS.Colors.brand, in: Capsule())
                }
                .buttonStyle(SquishStyle(scale: 0.94))
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(Self.flow.filter { $0 != ticket.status && $0 != next }) { status in
                    Button("Move to \(status.title)", systemImage: status.icon) { move(ticket, to: status) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.brandFixed(15, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 44, height: 36)
                    .background(DS.Colors.surfaceRaised, in: Capsule())
                    .overlay(Capsule().strokeBorder(DS.Colors.outline, lineWidth: 1))
            }
            .accessibilityLabel("Move somewhere else")
        }
        .padding(.horizontal, 10).padding(.top, 8)
    }

    private func move(_ ticket: MaintenanceTicket, to status: TicketStatus) {
        feedback?.play(status == .done ? .stamp : .tap)
        Task { await viewModel.move(ticket.id, to: status) }
    }
}
