//
//  PropertyDetailTabs.swift
//  RentalApp (Purrperty)
//
//  Properties — The six detail tab contents. Every row animates in
//  with the shared entrance cascade.
//

import SwiftUI
import Charts

// MARK: - Overview

struct PropertyOverviewTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(spacing: DS.Spacing.lg) {
            // The status sheet, the cast and what happened lately.
            if let status = viewModel.status {
                PropertyStatusCard(property: property, status: status,
                                   tenants: viewModel.tenantRows, conversations: viewModel.conversations)
            }
            PropertyCast(tenants: viewModel.tenantRows, vacant: property.vacantCount) { tenant in
                if let id = tenant.tenantID { router.push(.tenantDetail(tenantID: id)) }
            }
            PropertyLately(property: property, requests: viewModel.requestRows) { request in
                if let id = request.requestID { router.push(.maintenanceDetail(requestID: id)) }
            }

            // Key stats.
            HStack(spacing: DS.Spacing.md) {
                DSStatCard(
                    title: "Occupancy",
                    value: "\(Int(property.occupancyRate * 100))%",
                    icon: DS.Icons.occupancy,
                    trend: property.isFull ? "Full" : "\(property.vacantCount) vacant",
                    trendKind: property.isFull ? .success : .warning
                )
                DSStatCard(
                    title: "Revenue",
                    value: property.monthlyRevenue.cadThousands,
                    icon: DS.Icons.payment,
                    iconGradient: DS.Gradients.success,
                    trend: "/month",
                    trendKind: .info
                )
            }
            .dsEntrance(index: 0)

            // Map.
            PropertyMapPreview(property: property)
                .dsEntrance(index: 1)

            // About.
            DSCard(style: .raised) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Text("About").dsOverline()

                    aboutRow(icon: property.kind.icon, label: "Type", value: property.kind.rawValue)
                    aboutRow(icon: DS.Icons.unit, label: "Units", value: "\(property.unitCount)")
                    aboutRow(icon: "calendar", label: "Built", value: "\(property.yearBuilt)")
                    aboutRow(icon: DS.Icons.maintenance, label: "Open requests", value: "\(property.openRequests)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .dsEntrance(index: 2)
        }
    }

    private func aboutRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: DS.Spacing.md) {
            Image(systemName: icon)
                .font(DS.Typography.brandFixed(13, weight: .semibold))
                .foregroundStyle(DS.Colors.brandInk)
                .frame(width: 28, height: 28)
                .background(DS.Colors.brand.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))

            Text(label)
                .font(DS.Typography.footnote)
                .foregroundStyle(DS.Colors.textSecondary)

            Spacer()

            Text(value)
                .font(DS.Typography.subheadline)
                .foregroundStyle(DS.Colors.textPrimary)
        }
    }
}

// MARK: - Units

struct PropertyUnitsTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel

    @Environment(\.toasts) private var toasts

    @State private var sheet: UnitSheet?
    @State private var pendingConfirmation: DSConfirmation?

    private enum UnitSheet: Identifiable {
        case create
        case edit(PropertyUnit)

        var id: String {
            switch self {
            case .create: "create"
            case .edit(let unit): "edit-\(unit.id)"
            }
        }
    }

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            Button {
                sheet = .create
            } label: {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: DS.Icons.add)
                        .font(DS.Typography.brandFixed(12, weight: .bold))
                    Text("Add Unit")
                        .font(DS.Typography.brandFixed(15, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.md)
                .foregroundStyle(DS.Colors.brandInk)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                        .fill(DS.Ink.paper)
                )
                .overlay(
                    // A panel still to be drawn: inked, but dashed.
                    RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                        .strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 6]))
                )
            }
            .buttonStyle(DSPressStyle())

            if viewModel.units.isEmpty {
                Text("No units yet. Add the first one to start tracking occupancy.")
                    .font(DS.Typography.footnote)
                    .foregroundStyle(DS.Colors.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, DS.Spacing.lg)
            }

            ForEach(Array(viewModel.units.enumerated()), id: \.element.id) { index, unit in
                DSCard(style: .raised, padding: DS.Spacing.lg) {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: DS.Icons.unit)
                            .font(DS.Typography.brandFixed(15, weight: .semibold))
                            .foregroundStyle(unit.status.kind.color)
                            .frame(width: 38, height: 38)
                            .background(unit.status.kind.tint)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .strokeBorder(DS.Ink.line, lineWidth: 2)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(unit.displayName)
                                .font(DS.Typography.headline)
                                .foregroundStyle(DS.Colors.textPrimary)

                            Text("\(unit.beds) bd · \(unit.baths) ba" + (unit.sqft > 0 ? " · \(unit.sqft.formatted()) sq ft" : ""))
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Colors.textSecondary)

                            if let tenant = unit.tenantName {
                                Text(tenant)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Colors.textTertiary)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: DS.Spacing.xs) {
                            Text("$\(unit.rent)")
                                .font(DS.Typography.subheadline.monospacedDigit())
                                .foregroundStyle(DS.Colors.textPrimary)

                            DSBadge(text: unit.status.rawValue, kind: unit.status.kind)
                        }
                    }
                }
                .opensRoute(.unitDetail(unitID: unit.id))
                .contextMenu {
                    Button {
                        sheet = .edit(unit)
                    } label: {
                        Label("Edit Unit", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive) {
                        confirmDelete(unit)
                    } label: {
                        Label("Delete Unit", systemImage: "trash")
                    }
                }
                .dsEntrance(index: index)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(DS.Motion.smooth, value: viewModel.units.map(\.id))
        .dsConfirmation($pendingConfirmation)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .create:
                UnitFormView(mode: .create(propertyID: property.id)) {
                    viewModel.didSaveUnit($0)
                }
            case .edit(let unit):
                UnitFormView(mode: .edit(unitID: unit.id), existing: unit) {
                    viewModel.didSaveUnit($0)
                }
            }
        }
    }

    /// A unit with a live lease cannot be deleted — the server refuses and
    /// the message says why, so the dialog does not promise otherwise.
    private func confirmDelete(_ unit: PropertyUnit) {
        pendingConfirmation = DSConfirmation(
            title: "Delete \(unit.name)?",
            message: unit.tenantName == nil
                ? "This removes the unit from the property."
                : "\(unit.tenantName!) currently occupies this unit. End the lease first.",
            confirmTitle: "Delete"
        ) {
            Task {
                let outcome = await viewModel.deleteUnit(unit)
                toasts.report(outcome, success: "\(unit.name) deleted")
            }
        }
    }
}

// MARK: - Tenants

struct PropertyTenantsTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel

    var body: some View {
        let tenants = viewModel.tenantRows

        return VStack(spacing: DS.Spacing.md) {
            if tenants.isEmpty {
                DSEmptyState(
                    icon: DS.Icons.tenants,
                    title: "No tenants yet",
                    message: "Tenants appear here once units are leased.",
                    mood: .vacancy
                )
            } else {
                ForEach(Array(tenants.enumerated()), id: \.element.id) { index, tenant in
                    DSCard(style: .raised, padding: DS.Spacing.lg) {
                        HStack(spacing: DS.Spacing.md) {
                            DSAvatar(name: tenant.name, size: .medium, status: tenant.rentKind == .success ? .success : .danger)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(tenant.name)
                                    .font(DS.Typography.headline)
                                    .foregroundStyle(DS.Colors.textPrimary)

                                Text("\(tenant.unit) · Lease ends \(tenant.leaseEnds)")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Colors.textSecondary)
                            }

                            Spacer()

                            DSBadge(text: tenant.rentStatus, kind: tenant.rentKind)
                        }
                    }
                    .opensRoute(tenant.tenantID.map { .tenantDetail(tenantID: $0) })
                    .dsEntrance(index: index)
                }
            }
        }
    }
}

// MARK: - Maintenance

struct PropertyMaintenanceTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel

    var body: some View {
        let requests = viewModel.requestRows

        return VStack(spacing: DS.Spacing.md) {
            if requests.isEmpty {
                DSEmptyState(
                    icon: "checkmark.seal.fill",
                    title: "All clear",
                    message: "No open maintenance requests for this property.",
                    mood: .noRequests
                )
            } else {
                ForEach(Array(requests.enumerated()), id: \.element.id) { index, request in
                    DSCard(style: .raised, padding: DS.Spacing.lg) {
                        HStack(spacing: DS.Spacing.md) {
                            ZStack {
                                Circle()
                                    .fill(request.kind.tint)
                                    .frame(width: 38, height: 38)

                                Image(systemName: DS.Icons.maintenance)
                                    .font(DS.Typography.brandFixed(14, weight: .semibold))
                                    .foregroundStyle(request.kind.color)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(request.title)
                                    .font(DS.Typography.headline)
                                    .foregroundStyle(DS.Colors.textPrimary)
                                    .lineLimit(1)

                                Text("\(request.unit) · \(request.time)")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Colors.textSecondary)
                            }

                            Spacer()

                            DSBadge(
                                text: request.status,
                                kind: request.kind,
                                icon: request.kind == .danger ? DS.Icons.warning : nil
                            )
                        }
                    }
                    .opensRoute(request.requestID.map { .maintenanceDetail(requestID: $0) })
                    .dsEntrance(index: index)
                }
            }
        }
    }
}

// MARK: - Documents

struct PropertyDocumentsTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            ForEach(Array(viewModel.documentRows.enumerated()), id: \.element.id) { index, doc in
                DSCard(style: .raised, padding: DS.Spacing.lg) {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: doc.icon)
                            .font(DS.Typography.brandFixed(15, weight: .semibold))
                            .foregroundStyle(DS.Colors.brandInk)
                            .frame(width: 38, height: 38)
                            .background(DS.Colors.brand.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.name)
                                .font(DS.Typography.headline)
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(1)

                            Text(doc.detail)
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Colors.textSecondary)
                        }

                        Spacer()

                        Image(systemName: "arrow.down.circle")
                            .font(DS.Typography.brandFixed(18, weight: .regular))
                            .foregroundStyle(DS.Colors.textTertiary)
                    }
                }
                .dsEntrance(index: index)
            }
        }
    }
}

// MARK: - Analytics

struct PropertyAnalyticsTab: View {

    let property: Property
    let viewModel: PropertyDetailViewModel

    private var occupancy: [OccupancyTrendPoint] { viewModel.occupancyTrend }
    private var rent: [RentMonthPoint] { viewModel.rentMonths }

    var body: some View {
        VStack(spacing: DS.Spacing.lg) {
            if occupancy.isEmpty && rent.allSatisfy({ $0.expected == 0 }) {
                DSEmptyState(
                    icon: "chart.bar.xaxis",
                    title: "No history yet",
                    message: "Add units and leases and record rent, and this fills in month by month.",
                    mood: .analytics
                )
            } else {
                occupancyCard.dsEntrance(index: 0)
                rentCard.dsEntrance(index: 1)
                factsCard.dsEntrance(index: 2)
            }
        }
    }

    // MARK: Occupancy

    private var occupancyCard: some View {
        InkBannerCard(title: "Occupancy · 12 months", lift: .soft) {
            if let latest = occupancy.last {
                Text(latest.rate, format: .percent.precision(.fractionLength(0)))
            }
        } content: {
            Chart(occupancy) { point in
                AreaMark(x: .value("Month", point.month), y: .value("Rented", point.rate * 100))
                    .foregroundStyle(DS.Ink.shade.opacity(0.45))
                LineMark(x: .value("Month", point.month), y: .value("Rented", point.rate * 100))
                    .foregroundStyle(DS.Colors.brand)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Month", point.month), y: .value("Rented", point.rate * 100))
                    .symbol {
                        Circle().fill(DS.Ink.paper).overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2)).frame(width: 8, height: 8)
                    }
            }
            // A fixed scale: a dip from 60% to 55% shouldn't look like a cliff.
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                    AxisGridLine().foregroundStyle(DS.Ink.tone)
                    AxisValueLabel {
                        if let percent = value.as(Int.self) {
                            Text("\(percent)%").font(DS.Typography.brandFixed(10, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                    AxisValueLabel().font(DS.Typography.brandFixed(10, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .frame(height: 150)
            .accessibilityLabel("Occupancy over the last 12 months")
        }
    }

    // MARK: Rent

    @ViewBuilder
    private var rentCard: some View {
        if rent.isEmpty {
            // Still loading: sketch the card rather than show CA$0.
            InkBannerCard(title: "Rent collected · 6 months", lift: .soft) {
                VStack(alignment: .leading, spacing: 10) {
                    DSSkeleton(shape: .rect(height: 150))
                    DSSkeleton(shape: .line(width: 180))
                }
            }
            .accessibilityLabel("Loading rent collected")
        } else {
            loadedRentCard
        }
    }

    private var loadedRentCard: some View {
        let total = rent.reduce(0) { $0 + $1.collected }
        return InkBannerCard(title: "Rent collected · 6 months", lift: .soft) {
            Text(compact(total))
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                Chart(rent) { point in
                    // What was due, as a dashed outline; what came in, filled.
                    BarMark(x: .value("Month", point.month), y: .value("Due", point.expected), stacking: .unstacked)
                        .foregroundStyle(DS.Ink.tone.opacity(0.6))
                        .cornerRadius(5)
                    BarMark(x: .value("Month", point.month), y: .value("Collected", point.collected), stacking: .unstacked)
                        .foregroundStyle(point.collected >= point.expected && point.expected > 0 ? DS.Ink.gold : DS.Colors.brand)
                        .cornerRadius(5)
                        .annotation(position: .top, spacing: 4) {
                            Text(compact(point.collected))
                                .font(DS.Typography.brandFixed(10, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                        }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().font(DS.Typography.brandFixed(10, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
                .frame(height: 150)
                .accessibilityLabel("Rent collected over the last 6 months")

                HStack(spacing: 14) {
                    legend(DS.Ink.gold, "All in")
                    legend(DS.Colors.brand, "Some owing")
                    legend(DS.Ink.tone, "Due")
                }
            }
        }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(DS.Ink.line, lineWidth: 1.5))
                .frame(width: 14, height: 10)
            Text(label).font(DS.Typography.brand(.caption, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
        }
    }

    // MARK: Facts

    /// What the numbers say, without guessing past them.
    private var factsCard: some View {
        let month = rent.last
        return HStack(alignment: .top, spacing: 12) {
            PurrMascot(mood: .analytics, size: 64, isInteractive: false)
                .padding(-6)
            VStack(alignment: .leading, spacing: 6) {
                if let month, month.expected > 0 {
                    Text("This month: \(compact(month.collected)) of \(compact(month.expected)) collected.")
                }
                Text("\(property.unitCount - property.vacantCount) of \(property.unitCount) units rented\(property.vacantCount > 0 ? ", \(property.vacantCount) empty" : "").")
                if let first = occupancy.first, let last = occupancy.last {
                    let change = Int(((last.rate - first.rate) * 100).rounded())
                    Text(change == 0 ? "Occupancy is level with a year ago."
                         : "Occupancy is \(abs(change)) points \(change > 0 ? "up" : "down") on a year ago.")
                }
            }
            .font(DS.Typography.brand(.subheadline, weight: .medium))
            .foregroundStyle(DS.Colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .inkPanel(radius: 18)
    }

    private func compact(_ dollars: Int) -> String {
        Double(dollars).formatted(.currency(code: "CAD").notation(.compactName).precision(.fractionLength(0...1)))
    }
}

// MARK: - Row Navigation

private struct OpensRoute: ViewModifier {
    let route: AppRoute?
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        if let route {
            Button { router.push(route) } label: { content }
                .buttonStyle(DSPressStyle())
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens details")
        } else {
            content
        }
    }
}

private extension View {
    /// Makes a card open a screen when tapped, if it has one to open.
    func opensRoute(_ route: AppRoute?) -> some View {
        modifier(OpensRoute(route: route))
    }
}
