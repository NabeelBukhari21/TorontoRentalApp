//
//  LiveDashboardRepository.swift
//  RentalApp (Purrperty)
//
//  Repositories — Home on the live records. Everything comes from the
//  repositories the tabs read (rent roll, properties, tenants, repairs)
//  and the team's activity log, so Home never shows a figure the other
//  screens don't. What there's no record for (a portfolio's market value,
//  authored insights) is left out rather than made up. The day plan is
//  built from real work: repair visits this week, rent to follow up,
//  leases to renew.
//

import Foundation

@MainActor
final class LiveDashboardRepository: DashboardRepositoryProtocol {

    private let payments: PaymentRepositoryProtocol
    private let properties: PropertyRepositoryProtocol
    private let maintenance: MaintenanceRepositoryProtocol
    private let tenants: TenantRepositoryProtocol
    private let activity: @MainActor () async throws -> [ActivityItem]
    /// Done tasks, by title: tasks are rebuilt from the records each time.
    private var doneTitles: Set<String> = []
    private var lastTasks: [UpcomingTask] = []

    init(
        payments: PaymentRepositoryProtocol,
        properties: PropertyRepositoryProtocol,
        maintenance: MaintenanceRepositoryProtocol,
        tenants: TenantRepositoryProtocol,
        activity: @escaping @MainActor () async throws -> [ActivityItem]
    ) {
        self.payments = payments
        self.properties = properties
        self.maintenance = maintenance
        self.tenants = tenants
        self.activity = activity
    }

    func snapshot(forceRefresh: Bool) async throws -> DashboardSnapshot {
        let now = Date.now
        async let roll = payments.rentRoll(for: now, forceRefresh: forceRefresh)
        async let portfolio = properties.portfolioSummary(forceRefresh: forceRefresh)
        async let people = tenants.summary(forceRefresh: forceRefresh)
        async let renewing = tenants.tenants(
            matching: TenantQuery(filter: .all, sort: SortOrder(.name), page: PageRequest(page: 0, size: 2_000)),
            forceRefresh: forceRefresh)
        async let board = maintenance.tickets(
            matching: MaintenanceQuery(filter: MaintenanceFilter(), sort: SortOrder(.priority),
                                       page: PageRequest(page: 0, size: 1_000)),
            forceRefresh: forceRefresh)
        let (thisMonth, summary, tenantSummary, tenantList, tickets) = try await (roll, portfolio, people, renewing, board)
        let recent = (try? await activity()) ?? []

        // Rent collected, month by month, for the last six months.
        var revenue: [RevenuePoint] = []
        for offset in (1...5).reversed() {
            guard let month = Calendar.current.date(byAdding: .month, value: -offset, to: now),
                  let past = try? await payments.rentRoll(for: month, forceRefresh: false) else { continue }
            revenue.append(RevenuePoint(month: month.formatted(.dateTime.month(.abbreviated)), amount: Double(past.collected) / 1_000))
        }
        revenue.append(RevenuePoint(month: now.formatted(.dateTime.month(.abbreviated)), amount: Double(thisMonth.collected) / 1_000))

        let open = tickets.items.filter { $0.status != .done }
        let urgent = open.filter { $0.priority == .urgent }.count
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let doneThisWeek = tickets.items.filter { $0.status == .done && ($0.resolvedAt ?? .distantPast) > weekAgo }.count
        let vacant = summary.totalUnits - summary.occupiedUnits
        let previous = revenue.dropLast().last?.amount ?? 0
        let trend = previous > 0 ? (Double(thisMonth.collected) / 1_000 - previous) / previous : 0

        let stats = [
            DashboardStat(title: "Occupancy", value: summary.occupancyRate.formatted(.percent.precision(.fractionLength(0))),
                          icon: DS.Icons.occupancy, gradient: DS.Gradients.brand,
                          trend: "\(vacant) vacant", trendKind: .info),
            DashboardStat(title: "Open Requests", value: "\(open.count)",
                          icon: DS.Icons.maintenance, gradient: DS.Gradients.warm,
                          trend: urgent > 0 ? "\(urgent) urgent" : "None urgent", trendKind: urgent > 0 ? .danger : .success),
            DashboardStat(title: "Rent Collected",
                          value: thisMonth.expected == 0 ? "—" : thisMonth.collectionRate.formatted(.percent.precision(.fractionLength(0))),
                          icon: DS.Icons.payment, gradient: DS.Gradients.success,
                          trend: thisMonth.expected == 0 ? "None due" : thisMonth.owingCount == 0 ? "All paid" : "\(thisMonth.owingCount) owing",
                          trendKind: thisMonth.expected == 0 ? .info : thisMonth.owingCount == 0 ? .success : .warning),
            DashboardStat(title: "Tenants", value: "\(tenantSummary.total)",
                          icon: DS.Icons.tenants, gradient: DS.Gradients.ai,
                          trend: "\(tenantSummary.renewalsSoon) renewing", trendKind: .info)
        ]

        let tasks = dayPlan(roll: thisMonth, tickets: open, tenants: tenantList.items, now: now)
        lastTasks = tasks

        return DashboardSnapshot(
            portfolio: PortfolioSummary(
                greetingName: "",
                portfolioValue: "—",
                monthlyRevenue: Double(thisMonth.expected) / 1_000,
                revenueTrend: previous > 0 ? trend.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())) : "—",
                propertyCount: summary.propertyCount,
                unitCount: summary.totalUnits,
                occupancyRate: summary.occupancyRate,
                occupiedUnits: summary.occupiedUnits,
                vacantUnits: vacant,
                turnoverUnits: 0
            ),
            revenue: revenue,
            stats: stats,
            insights: [],
            maintenanceCounts: [
                .init(label: "New", count: open.filter { $0.status == .new }.count, kind: .info),
                .init(label: "In Progress", count: open.filter { $0.status == .inProgress }.count, kind: .warning),
                .init(label: "Scheduled", count: open.filter { $0.status == .scheduled }.count, kind: .neutral),
                .init(label: "Done this week", count: doneThisWeek, kind: .success)
            ],
            activity: recent,
            tasks: tasks
        )
    }

    func toggleTask(_ id: UUID) async throws {
        guard let task = lastTasks.first(where: { $0.id == id }) else { return }
        if doneTitles.contains(task.title) { doneTitles.remove(task.title) } else { doneTitles.insert(task.title) }
    }

    /// Real work for the next few days: visits, rent to chase, renewals.
    private func dayPlan(roll: RentRoll, tickets: [MaintenanceTicket], tenants: [Tenant], now: Date) -> [UpcomingTask] {
        let weekAhead = now.addingTimeInterval(7 * 86_400)
        var tasks: [UpcomingTask] = tickets
            .compactMap { ticket in ticket.scheduledVisit.map { (ticket, $0) } }
            .filter { $0.1 >= Calendar.current.startOfDay(for: now) && $0.1 <= weekAhead }
            .sorted { $0.1 < $1.1 }
            .prefix(3)
            .map { ticket, visit in
                UpcomingTask(title: "Repair visit: \(ticket.title)", due: RecordPresentation.dueLabel(visit, now: now),
                             icon: DS.Icons.maintenance, isUrgent: ticket.priority == .urgent)
            }
        tasks += roll.rows.filter(\.isOwing).sorted { $0.totalOwing > $1.totalOwing }.prefix(2).map { row in
            UpcomingTask(title: "Follow up on \(row.firstName)'s rent", due: RecordPresentation.dueLabel(now, now: now),
                         icon: DS.Icons.payment, isUrgent: !row.arrears.isEmpty)
        }
        tasks += tenants.filter(\.isRenewalDue).prefix(2).map { tenant in
            UpcomingTask(title: "Start \(tenant.name)'s renewal", due: "Lease ends \(tenant.leaseEnd)",
                         icon: DS.Icons.lease, isUrgent: false)
        }
        return tasks.map { task in
            var copy = task
            copy.isDone = doneTitles.contains(task.title)
            return copy
        }
    }
}
