//
//  MaintenanceDesigns.swift
//  RentalApp (Purrperty)
//
//  Maintenance — Three designs for the inbox, being compared, on the same
//  `MaintenanceInboxViewModel` as the current one:
//    1. Cards: the numbers as tiles, priority tabs, a card per request.
//    2. Triage: urgent requests first, big; then who needs a vendor,
//       what's booked or under way, and what's done.
//    3. Board: the workflow as tabs (New, Scheduled, In progress, Done),
//       with a Move button on each request.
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
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .bold)).foregroundStyle(DS.Colors.textSecondary)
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
    var showsPriority = true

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
                if showsPriority, ticket.priority == .urgent || ticket.priority == .high {
                    TicketPill(text: ticket.priority.title, symbol: ticket.priority.icon, accent: ticket.priority.accent)
                }
                TicketPill(text: ticket.status.title, symbol: ticket.status.icon, accent: ticket.status.accent)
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

/// Loads the next page once the end of the list scrolls into view.
private struct MaintenanceLoadMore: View {
    let viewModel: MaintenanceInboxViewModel

    var body: some View {
        if let last = viewModel.filteredTickets.last {
            DSPaginationFooter(isLoading: viewModel.isLoadingMore)
                .task(id: last.id) { await viewModel.loadMoreIfNeeded(currentItem: last) }
        }
    }
}

// MARK: - 1 · Cards

struct MaintenanceCardsDesign: View {
    @Bindable var viewModel: MaintenanceInboxViewModel
    let onOpen: (MaintenanceTicket) -> Void
    let onNew: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MaintenanceHeader(viewModel: viewModel, onNew: onNew)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    stat("\(viewModel.openCount)", "Open", symbol: "tray.full.fill", accent: .sky)
                    stat("\(viewModel.urgentCount)", "Urgent", symbol: "flame.fill", accent: .cherry)
                    stat("\(viewModel.unassignedCount)", "Need a vendor", symbol: "person.fill.questionmark", accent: .gold)
                    stat(viewModel.averageResolutionText, "To fix, on average", symbol: "clock.fill", accent: .mint)
                }
                MaintenanceSearchField(text: $viewModel.searchText)
                SakugaTabs(values: [nil] + TicketPriority.allCases.map(Optional.some),
                           title: { $0?.title ?? "All" },
                           selection: $viewModel.priorityFilter)
                    .padding(.top, 14).padding(.trailing, 5)
                MaintenanceListStates(viewModel: viewModel)
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.filteredTickets) { ticket in
                        Button { onOpen(ticket) } label: { MaintenanceTicketCard(ticket: ticket) }
                            .buttonStyle(SquishStyle(scale: 0.97))
                    }
                    MaintenanceLoadMore(viewModel: viewModel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .purrRefreshable { await viewModel.refresh() }
        .animation(DS.Motion.smooth, value: viewModel.filteredTickets.map(\.id))
    }

    private func stat(_ value: String, _ label: String, symbol: String, accent: DSAccent) -> some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, accent: accent, size: 38, lifts: false)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(DS.Typography.brand(.title2, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .contentTransition(.numericText())
                Text(label)
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(accent.tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 2 · Triage

struct MaintenanceTriageDesign: View {
    @Bindable var viewModel: MaintenanceInboxViewModel
    let onOpen: (MaintenanceTicket) -> Void
    let onNew: () -> Void

    private var open: [MaintenanceTicket] { viewModel.filteredTickets.filter { $0.status != .done } }
    private var urgent: [MaintenanceTicket] { open.filter { $0.priority == .urgent } }
    private var needVendor: [MaintenanceTicket] { open.filter { $0.priority != .urgent && $0.vendor == nil } }
    private var underWay: [MaintenanceTicket] { open.filter { $0.priority != .urgent && $0.vendor != nil } }
    private var done: [MaintenanceTicket] { viewModel.filteredTickets.filter { $0.status == .done } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MaintenanceHeader(viewModel: viewModel, onNew: onNew)
                MaintenanceSearchField(text: $viewModel.searchText)
                MaintenanceListStates(viewModel: viewModel)

                if !viewModel.isLoading, viewModel.error == nil, !viewModel.isEmpty {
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
                    if !needVendor.isEmpty {
                        sectionTitle("Needs a vendor", count: needVendor.count, accent: .gold)
                        compactList(needVendor)
                    }
                    if !underWay.isEmpty {
                        sectionTitle("Booked & in progress", count: underWay.count, accent: .sky)
                        compactList(underWay)
                    }
                    if !done.isEmpty {
                        sectionTitle("Done", count: done.count, accent: .mint)
                        compactList(done)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .purrRefreshable { await viewModel.refresh() }
        .animation(DS.Motion.smooth, value: viewModel.filteredTickets.map(\.id))
        // Sorting into sections needs every request, not the first page,
        // or the counts disagree with the header's. Board mode loads all.
        .onAppear { viewModel.mode = .board }
        .onDisappear { viewModel.mode = .list }
    }

    private func sectionTitle(_ title: String, count: Int, accent: DSAccent) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            Text(count, format: .number)
                .font(DS.Typography.brandFixed(13))
                .foregroundStyle(accent.ink)
                .padding(.horizontal, 8).frame(minHeight: 22)
                .background(accent.tint, in: Capsule())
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

    private func compactList(_ tickets: [MaintenanceTicket]) -> some View {
        VStack(spacing: 0) {
            ForEach(tickets) { ticket in
                Button { onOpen(ticket) } label: {
                    HStack(spacing: 12) {
                        IconTile(symbol: ticket.category.icon, accent: ticket.priority.accent, size: 34, lifts: false)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ticket.title)
                                .font(DS.Typography.brand(.subheadline, weight: .semibold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(1)
                            Text("\(ticket.unitName) · \(ticket.propertyName)")
                                .font(DS.Typography.brand(.caption))
                                .foregroundStyle(DS.Colors.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let vendor = ticket.vendor {
                            DSAvatar(name: vendor.name, size: .small)
                        } else {
                            Text(ticket.createdAgo)
                                .font(DS.Typography.brand(.caption2))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    .frame(minHeight: 58)
                    .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.98))
                if ticket.id != tickets.last?.id { Divider().padding(.leading, 46) }
            }
        }
        .padding(.horizontal, 14)
        .dsSurface(cornerRadius: 22)
    }
}

// MARK: - 3 · Board

struct MaintenanceBoardDesign: View {
    @Bindable var viewModel: MaintenanceInboxViewModel
    let onOpen: (MaintenanceTicket) -> Void
    let onNew: () -> Void
    @State private var column: TicketStatus = .new
    @Environment(\.feedback) private var feedback

    /// The workflow in the order work happens.
    private static let flow: [TicketStatus] = [.new, .scheduled, .inProgress, .done]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MaintenanceHeader(viewModel: viewModel, onNew: onNew)
                MaintenanceSearchField(text: $viewModel.searchText)
                SakugaTabs(values: Self.flow,
                           title: { "\($0.title) \(viewModel.columnTickets($0).count)" },
                           selection: $column)
                    .padding(.top, 14).padding(.trailing, 5)
                MaintenanceListStates(viewModel: viewModel)

                let tickets = viewModel.columnTickets(column)
                if !viewModel.isLoading, viewModel.error == nil, !viewModel.isEmpty, tickets.isEmpty {
                    HStack(spacing: 10) {
                        IconTile(symbol: column.icon, accent: column.accent, size: 40, lifts: false)
                        Text("Nothing \(column.title.lowercased()) right now.")
                            .font(DS.Typography.brand(.headline, weight: .semibold))
                            .foregroundStyle(DS.Colors.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(column.accent.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                LazyVStack(spacing: 10) {
                    ForEach(tickets) { ticket in
                        VStack(spacing: 0) {
                            Button { onOpen(ticket) } label: { MaintenanceTicketCard(ticket: ticket) }
                                .buttonStyle(SquishStyle(scale: 0.97))
                            moveBar(ticket)
                        }
                        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .purrRefreshable { await viewModel.refresh() }
        .animation(DS.Motion.smooth, value: viewModel.columnTickets(column).map(\.id))
        // The board counts every request, so it needs every page.
        .onAppear { viewModel.mode = .board }
        .onDisappear { viewModel.mode = .list }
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
                    .font(.system(size: 15, weight: .bold))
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
