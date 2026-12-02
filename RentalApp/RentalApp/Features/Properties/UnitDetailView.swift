//
//  UnitDetailView.swift
//  RentalApp (Purrperty)
//
//  Properties — One unit: its details, who lives there, and its repairs.
//  Reached from a property's Units tab and from search.
//

import SwiftUI
import Observation
import OSLog

// MARK: - View Model

@MainActor
@Observable
final class UnitDetailViewModel {

    private let properties: PropertyRepositoryProtocol
    private let maintenance: MaintenanceRepositoryProtocol
    private let conditionReports: ConditionReportRepositoryProtocol
    private let listingsRepo: ListingRepositoryProtocol?
    let unitID: String

    private(set) var state: LoadState<UnitDetail> = .idle
    private(set) var requests: [MaintenanceTicket] = []
    private(set) var reports: [Domain.Inspection] = []
    private(set) var isStartingReport = false
    /// The unit's open listing, if it's advertised.
    private(set) var listing: Domain.Listing?
    var reportError: String?

    init(unitID: String, properties: PropertyRepositoryProtocol, maintenance: MaintenanceRepositoryProtocol,
         conditionReports: ConditionReportRepositoryProtocol, listings: ListingRepositoryProtocol? = nil) {
        self.listingsRepo = listings
        self.unitID = unitID
        self.properties = properties
        self.maintenance = maintenance
        self.conditionReports = conditionReports
    }

    /// Starts (or finds) the unit's listing and returns its id.
    func advertise() async -> String? {
        guard let listingsRepo else { return nil }
        do {
            let listing = try await listingsRepo.startListing(unitID: unitID)
            self.listing = listing
            return listing.id.description
        } catch {
            reportError = (error as? AppError)?.errorDescription ?? "The listing couldn't be started."
            return nil
        }
    }

    /// Starts a report and returns its id, to open it.
    func startReport(_ kind: Domain.Inspection.Kind) async -> String? {
        isStartingReport = true
        defer { isStartingReport = false }
        do {
            let report = try await conditionReports.start(kind, unitID: unitID)
            reports.insert(report, at: 0)
            return report.id.description
        } catch {
            reportError = (error as? AppError)?.errorDescription ?? "That report didn't start. Try again."
            return nil
        }
    }

    var detail: UnitDetail? { state.value }

    /// Open requests first, then the rest, newest first within each.
    var openRequests: [MaintenanceTicket] { requests.filter { $0.status != .done } }
    var closedRequests: [MaintenanceTicket] { requests.filter { $0.status == .done } }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await properties.unit(id: unitID))
            let query = MaintenanceQuery(
                filter: MaintenanceFilter(unitID: unitID),
                sort: SortOrder(.createdAt, .descending),
                page: PageRequest(page: 0, size: 100)
            )
            requests = try await maintenance.tickets(matching: query, forceRefresh: false).items
            reports = (try? await conditionReports.reports(unitID: unitID)) ?? reports
            listing = try? await listingsRepo?.openListing(unitID: unitID)
        } catch is CancellationError {
            // The screen went away mid-load; the next appearance tries again.
        } catch {
            AppLog.sync.failure("Unit load failed", error: error)
            if state.value == nil {
                state = .failed(error as? AppError ?? .unknown)
            }
        }
    }
}

// MARK: - View

struct UnitDetailView: View {

    @State private var viewModel: UnitDetailViewModel
    @State private var isEditing = false
    @Environment(\.container) private var container
    @Environment(AppRouter.self) private var router

    /// Builds against the app's shared graph.
    init(unitID: String) {
        self.init(unitID: unitID, container: .shared)
    }

    init(unitID: String, container: AppContainer) {
        _viewModel = State(initialValue: UnitDetailViewModel(
            unitID: unitID,
            properties: container.properties,
            maintenance: container.maintenance,
            conditionReports: container.lifecycle.conditionReports,
            listings: container.lifecycle.listings
        ))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4)
                    .padding(DS.Spacing.lg)
                    .frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let detail):
                content(detail)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle(viewModel.detail?.unit.displayName ?? "Unit")
        .navigationSubtitle(viewModel.detail?.propertyName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let unit = viewModel.detail?.unit {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { isEditing = true }
                        .accessibilityHint("Edit \(unit.displayName)")
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let unit = viewModel.detail?.unit {
                UnitFormView(mode: .edit(unitID: unit.id), existing: unit) { _ in
                    Task { await viewModel.load() }
                }
            }
        }
        .task { await viewModel.load() }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) { await viewModel.load() }
        }
    }

    private func content(_ detail: UnitDetail) -> some View {
        let unit = detail.unit
        return ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                summary(detail).dsEntrance(index: 0)
                guideLink(detail).dsEntrance(index: 1)
                if detail.unit.status != .occupied || viewModel.listing != nil {
                    advertiseLink.dsEntrance(index: 1)
                }
                tenantPanel(unit).dsEntrance(index: 1)
                conditionReports.dsEntrance(index: 2)
                repairs.dsEntrance(index: 2)
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
        .refreshable { await viewModel.load() }
    }

    // MARK: Summary

    /// Rent up top, the unit's facts as chips, and the way back to its home.
    private func summary(_ detail: UnitDetail) -> some View {
        let unit = detail.unit
        return InkBannerCard(title: unit.tenantName == nil ? "Asking rent" : "Rent", lift: .ink) {
            InkChip(text: unit.status.rawValue, style: unit.status.chipStyle)
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(unit.rent, format: .cad)
                        .font(DS.Typography.brand(.largeTitle, weight: .bold).monospacedDigit())
                        .foregroundStyle(DS.Ink.line)
                    Text("/ mo")
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                .accessibilityElement(children: .combine)

                FlowChips(items: facts(unit))

                NavigationLink(value: AppRoute.propertyDetail(propertyID: detail.propertyID)) {
                    HStack(spacing: DS.Spacing.sm) {
                        Image(systemName: DS.Icons.properties)
                            .font(DS.Typography.brandFixed(14, weight: .bold))
                        Text(detail.propertyName)
                            .font(DS.Typography.brand(.subheadline, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(DS.Typography.brandFixed(12, weight: .bold))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .foregroundStyle(DS.Ink.line)
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.sm + 2)
                    .inkPanel(radius: 12, lift: .flat, line: 2.5)
                }
                .buttonStyle(DSPressStyle())
                .accessibilityLabel("Property, \(detail.propertyName)")
            }
        }
    }

    private func facts(_ unit: PropertyUnit) -> [String] {
        var items = [unit.beds == 0 ? "Studio" : "\(unit.beds) bed", "\(unit.baths) bath"]
        if unit.sqft > 0 { items.append("\(unit.sqft.formatted()) sq ft") }
        return items
    }

    // MARK: Advertise

    private var advertiseLink: some View {
        Button {
            Task {
                if let id = await viewModel.advertise() { router.push(.listing(listingID: id)) }
            }
        } label: {
            HStack(spacing: DS.Spacing.md) {
                Image(systemName: "megaphone.fill")
                    .font(DS.Typography.brandFixed(16, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Ink.gold))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.listing == nil ? "Advertise this unit" : "Its listing · \(viewModel.listing!.status.title)")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Ink.line)
                    Text(viewModel.listing == nil
                         ? "Purr writes the listing from the unit's details and checks the wording."
                         : viewModel.listing!.daysOnMarket().map { "Live \($0) days · \(viewModel.listing!.viewCount) views" } ?? "Not live yet")
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(DS.Typography.brandFixed(13, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkPanel(radius: 18, lift: viewModel.listing == nil ? .hot : .soft)
        }
        .buttonStyle(DSPressStyle(scale: 0.98))
    }

    // MARK: Home Guide

    private func guideLink(_ detail: UnitDetail) -> some View {
        InkLinkCard(value: AppRoute.homeGuide(propertyID: detail.propertyID, unitID: detail.unit.id)) {
            HStack(spacing: DS.Spacing.md) {
                Image(systemName: "book.pages.fill")
                    .font(DS.Typography.brandFixed(16, weight: .bold))
                    .foregroundStyle(DS.Colors.textOnBrand)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Colors.brand))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Home Guide")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Ink.line)
                    Text("Wi-Fi, garbage day, who to call. Purr answers tenants from it.")
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Tenant

    @ViewBuilder
    private func tenantPanel(_ unit: PropertyUnit) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            sectionTitle("Who lives here")
            if let name = unit.tenantName {
                let row = HStack(spacing: DS.Spacing.md) {
                    AvatarView(name: name, size: .title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Ink.line)
                        Text("Tenant")
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                if let tenantID = unit.tenantID {
                    InkLinkCard(value: AppRoute.tenantDetail(tenantID: tenantID)) { row }
                } else {
                    row
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .inkPanel(radius: 18, lift: .soft)
                }
            } else {
                MascotGuide(
                    mood: .vacancy,
                    message: "Empty for now. Add a tenant from Tenants once it's leased.",
                    mascotSize: 80
                )
            }
        }
    }

    // MARK: Condition reports

    private var conditionReports: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            sectionTitle("Condition reports")
            ForEach(viewModel.reports.prefix(4)) { report in
                InkLinkCard(value: AppRoute.conditionReport(reportID: report.id.description),
                            lift: report.isFullySigned ? .flat : .soft) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(report.kind == .moveOut ? "Move-out report" : "Move-in report")
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Ink.line)
                        HStack(spacing: DS.Spacing.sm) {
                            InkChip(text: report.isFullySigned ? "Signed" : report.tenantSignedAt != nil ? "Tenant signed" : "Draft",
                                    style: report.isFullySigned ? .mint : .plain)
                            Text(report.createdAt.formatted(date: .abbreviated, time: .omitted))
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: DS.Spacing.sm) {
                DSButton(title: "Move-in", icon: "arrow.down.to.line", variant: .secondary, isFullWidth: true,
                         isLoading: viewModel.isStartingReport) { start(.moveIn) }
                DSButton(title: "Move-out", icon: "arrow.up.to.line", variant: .secondary, isFullWidth: true,
                         isLoading: viewModel.isStartingReport) { start(.moveOut) }
            }
            .disabled(viewModel.isStartingReport)
            Text("Walk the unit room by room with photos. You and the tenant both sign.")
                .font(DS.Typography.brand(.caption, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
        }
        .alert("Couldn't start the report", isPresented: Binding(
            get: { viewModel.reportError != nil },
            set: { if !$0 { viewModel.reportError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.reportError ?? "")
        }
    }

    private func start(_ kind: Domain.Inspection.Kind) {
        Task {
            if let id = await viewModel.startReport(kind) {
                router.push(.conditionReport(reportID: id))
            }
        }
    }

    // MARK: Repairs

    private var repairs: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                sectionTitle("Repairs")
                if !viewModel.openRequests.isEmpty {
                    InkChip(text: "\(viewModel.openRequests.count) open", style: .hot)
                }
            }
            if viewModel.requests.isEmpty {
                Text("No repair requests for this unit.")
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            ForEach(viewModel.openRequests + viewModel.closedRequests) { ticket in
                InkLinkCard(value: AppRoute.maintenanceDetail(requestID: ticket.id),
                           lift: ticket.status == .done ? .flat : .soft) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ticket.title)
                            .font(DS.Typography.brand(.headline, weight: .semibold))
                            .foregroundStyle(DS.Ink.line)
                            .lineLimit(2)
                        HStack(spacing: DS.Spacing.sm) {
                            DSBadge(text: ticket.status.title, kind: ticket.status.kind)
                            Text(ticket.createdAgo)
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The unit's facts as plain ink chips, wrapping onto a second line when needed.
private struct FlowChips: View {
    let items: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            VStack(alignment: .leading, spacing: 6) { chips }
        }
    }
    private var chips: some View {
        ForEach(items, id: \.self) { InkChip(text: $0) }
    }
}

// MARK: - Status Role

extension PropertyUnit.UnitStatus {
    var chipStyle: InkChip.Style {
        switch self {
        case .occupied: .mint
        case .vacant: .gold
        case .notice: .hot
        }
    }

    var role: StatusRole {
        switch self {
        case .occupied: .positive
        case .vacant: .caution
        case .notice: .informational
        }
    }
}

// MARK: - Previews

#Preview("Unit") {
    NavigationStack {
        UnitDetailView(unitID: "preview", container: .preview)
    }
    .environment(AppRouter())
}
