//
//  CopilotRepository.swift
//  RentalApp (Purrperty)
//
//  Repositories — Copilot without a model. Its briefing and answers are
//  built from `CopilotFacts`: the demo's seed (`InMemoryCopilotRepository`)
//  or the live repositories (`LiveCopilotRepository`), with the same
//  builder, so the live app never talks about demo data. Every figure
//  comes from the records; nothing is estimated or invented. A model-
//  backed repository (`PortfolioCopilotTask`) conforms to the same protocol.
//

import Foundation

// MARK: - Facts

/// What Copilot knows: one snapshot of the workspace's records.
struct CopilotFacts {
    let roll: [RentRollRow]
    let tickets: [MaintenanceTicket]
    let tenants: [Tenant]
    let vacant: [VacantUnit]
    let properties: [Property]
    let propertyCount: Int
    let unitCount: Int
    let occupiedUnits: Int
    /// Rent due a month, whole dollars.
    let monthlyRevenue: Int

    var occupancyRate: Double { unitCount == 0 ? 0 : Double(occupiedUnits) / Double(unitCount) }
    var collectionRate: Double {
        let expected = roll.reduce(0) { $0 + $1.amountDue }
        return expected == 0 ? 1 : Double(roll.reduce(0) { $0 + min($1.amountPaid, $1.amountDue) }) / Double(expected)
    }

    /// The demo's seed.
    @MainActor
    static func demo(now: Date = .now) -> CopilotFacts {
        let summary = Projections.portfolioSummary()
        return CopilotFacts(
            roll: Projections.rentRoll(month: now), tickets: Projections.tickets(), tenants: Projections.tenants(),
            vacant: Projections.vacantUnits(), properties: Projections.properties(),
            propertyCount: summary.propertyCount, unitCount: summary.unitCount, occupiedUnits: summary.occupiedUnits,
            monthlyRevenue: Int(summary.monthlyRevenue * 1000)
        )
    }

    /// The live records, through the same repositories the screens read.
    @MainActor
    static func live(
        properties: PropertyRepositoryProtocol, tenants: TenantRepositoryProtocol,
        payments: PaymentRepositoryProtocol, maintenance: MaintenanceRepositoryProtocol,
        forceRefresh: Bool = false
    ) async throws -> CopilotFacts {
        async let roll = payments.rentRoll(for: .now, forceRefresh: forceRefresh)
        async let summary = properties.portfolioSummary(forceRefresh: forceRefresh)
        async let tickets = maintenance.tickets(
            matching: MaintenanceQuery(filter: MaintenanceFilter(), sort: SortOrder(.createdAt, .descending),
                                       page: PageRequest(page: 0, size: 1_000)),
            forceRefresh: forceRefresh)
        async let people = tenants.tenants(
            matching: TenantQuery(filter: .all, sort: SortOrder(.name), page: PageRequest(page: 0, size: 2_000)),
            forceRefresh: forceRefresh)
        async let homes = properties.properties(
            matching: PropertyQuery(filter: .all, sort: SortOrder(.name), page: PageRequest(page: 0, size: 500)),
            forceRefresh: forceRefresh)
        async let vacant = tenants.vacantUnits()
        let (r, s, t, p, h, v) = try await (roll, summary, tickets, people, homes, vacant)
        return CopilotFacts(
            roll: r.rows, tickets: t.items, tenants: p.items, vacant: v, properties: h.items,
            propertyCount: s.propertyCount, unitCount: s.totalUnits, occupiedUnits: s.occupiedUnits,
            monthlyRevenue: r.expected
        )
    }
}

// MARK: - Briefing

@MainActor
enum CopilotBriefingBuilder {

    static func briefing(from facts: CopilotFacts, quickActions: [AIQuickAction], activity: [AIActivityEntry]) -> CopilotBriefing {
        let factors = healthFactors(facts)
        let score = factors.isEmpty ? 0 : Int((factors.reduce(0) { $0 + $1.score } / Double(factors.count) * 100).rounded())
        return CopilotBriefing(
            narrative: narrative(facts),
            actions: actions(facts),
            maintenanceInsights: maintenanceInsights(facts),
            leaseInsights: leaseInsights(facts),
            healthScore: score,
            healthFactors: factors,
            quickActions: offered(quickActions, facts: facts),
            activity: activity
        )
    }

    /// Copilot only offers what has something to work on: nothing for an
    /// empty portfolio, and no renewal letter without tenants.
    static func offered(_ actions: [AIQuickAction], facts: CopilotFacts) -> [AIQuickAction] {
        guard facts.unitCount > 0 else { return [] }
        return actions.filter { $0.title != "Draft renewal letter" || !facts.tenants.isEmpty }
    }

    static func narrative(_ facts: CopilotFacts) -> String {
        let open = facts.tickets.filter { $0.status != .done }
        let urgent = open.filter { $0.priority == .urgent }.count
        let overdue = facts.tenants.filter { $0.status == .overdue }.count
        let renewals = facts.tenants.filter(\.isRenewalDue).count
        let hour = Calendar.current.component(.hour, from: .now)
        let greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        guard facts.unitCount > 0 else {
            return "\(greeting). Add a property and its units, and I'll keep track of rent, repairs and leases here."
        }
        return """
        \(greeting). Occupancy is \(Int((facts.occupancyRate * 100).rounded()))% across \
        \(facts.propertyCount) \(facts.propertyCount == 1 ? "property" : "properties") and \(facts.unitCount) units. \
        There \(open.count == 1 ? "is" : "are") \(open.count) open \(open.count == 1 ? "repair" : "repairs"), \(urgent) urgent. \
        \(overdue) tenant\(overdue == 1 ? " is" : "s are") behind on rent, and \
        \(renewals) lease\(renewals == 1 ? "" : "s") reach the renewal window within 60 days.
        """
    }

    static func actions(_ facts: CopilotFacts) -> [AIRecommendedAction] {
        var result: [AIRecommendedAction] = []
        if let late = facts.roll.filter(\.isOwing).max(by: { $0.totalOwing < $1.totalOwing }) {
            result.append(.init(
                icon: DS.Icons.payment, kind: .danger,
                title: "Send a rent reminder",
                detail: "\(late.tenantName) · \(late.unitName) · \(late.propertyName)",
                impact: "\(CopilotAnswers.cad(late.totalOwing)) owing",
                acceptedLabel: "Reminder queued"
            ))
        }
        if let urgent = facts.tickets.first(where: { $0.priority == .urgent && $0.status != .done && $0.vendor == nil }) {
            result.append(.init(
                icon: DS.Icons.maintenance, kind: .warning,
                title: "Find a vendor for \(urgent.unitName)",
                detail: urgent.title,
                impact: "Urgent repair",
                acceptedLabel: "Noted"
            ))
        }
        if let renewal = facts.tenants.first(where: \.isRenewalDue) {
            result.append(.init(
                icon: DS.Icons.lease, kind: .info,
                title: "Start renewal: \(renewal.name)",
                detail: "Lease ends \(renewal.leaseEnd) · \(renewal.onTimeRate)% on time",
                impact: "\(CopilotAnswers.cad(renewal.rent * 12))/yr lease",
                acceptedLabel: "Renewal noted"
            ))
        }
        return result
    }

    static func maintenanceInsights(_ facts: CopilotFacts) -> [AIInsightRow] {
        let open = facts.tickets.filter { $0.status != .done }
        var rows: [AIInsightRow] = []
        if let top = Dictionary(grouping: open, by: \.propertyName).max(by: { $0.value.count < $1.value.count }), top.value.count > 1 {
            rows.append(.init(icon: "drop.fill", kind: .warning,
                              text: "\(top.key) has \(top.value.count) open repairs, the most of any property."))
        }
        let unassigned = open.filter { $0.vendor == nil }.count
        rows.append(.init(icon: "person.badge.shield.checkmark.fill", kind: unassigned == 0 ? .success : .info,
                          text: unassigned == 0 ? "Every open repair has a vendor."
                                                : "\(unassigned) open \(unassigned == 1 ? "repair has" : "repairs have") no vendor yet."))
        return rows
    }

    static func leaseInsights(_ facts: CopilotFacts) -> [AIInsightRow] {
        let renewals = facts.tenants.filter(\.isRenewalDue)
        var rows: [AIInsightRow] = [
            .init(icon: DS.Icons.lease, kind: renewals.isEmpty ? .success : .warning,
                  text: renewals.isEmpty ? "No leases end in the next 60 days."
                                         : "\(renewals.count) \(renewals.count == 1 ? "lease reaches" : "leases reach") renewal within 60 days.")
        ]
        if !facts.tenants.isEmpty {
            let average = facts.tenants.reduce(0) { $0 + $1.rent } / facts.tenants.count
            rows.append(.init(icon: "chart.bar.fill", kind: .info,
                              text: "Average rent is \(CopilotAnswers.cad(average)) across \(facts.tenants.count) current tenancies."))
        }
        return rows
    }

    static func healthFactors(_ facts: CopilotFacts) -> [AIHealthFactor] {
        guard facts.unitCount > 0 else { return [] }
        let resolved = facts.tickets.filter { $0.status == .done }.count
        let maintenance = facts.tickets.isEmpty ? 1.0 : Double(resolved) / Double(facts.tickets.count)
        return [
            .init(name: "Occupancy", score: facts.occupancyRate, kind: facts.occupancyRate > 0.9 ? .success : .warning),
            .init(name: "Collections", score: facts.collectionRate, kind: facts.collectionRate > 0.9 ? .success : .warning),
            .init(name: "Maintenance", score: maintenance, kind: maintenance > 0.85 ? .success : .warning)
        ]
    }
}

// MARK: - Demo

@MainActor
final class InMemoryCopilotRepository: CopilotRepositoryProtocol {

    private let cache: RepositoryCache

    init(cache: RepositoryCache) {
        self.cache = cache
    }

    private static let namespace = "copilot"

    func briefing(forceRefresh: Bool) async throws -> CopilotBriefing {
        // The copilot is the slowest surface in the app, so its simulated
        // latency is the longest; that's what the analyzing state is for.
        try await Task.sleep(for: .milliseconds(900))
        try Task.checkCancellation()

        return await cache.fetch(key: Self.namespace, forceRefresh: forceRefresh) {
            let facts = CopilotFacts.demo()
            let activity: [AIActivityEntry] = facts.tickets.prefix(3).map {
                .init(icon: DS.Icons.maintenance, text: "Sorted \($0.title.lowercased())", time: $0.createdAgo)
            }
            return CopilotBriefingBuilder.briefing(from: facts, quickActions: Self.quickActions, activity: activity)
        }
    }

    func run(_ quickAction: AIQuickAction) async throws -> AIActivityEntry {
        try await Task.sleep(for: .seconds(1.1))
        return AIActivityEntry(icon: quickAction.icon, text: quickAction.logText, time: "Now")
    }

    func ask(_ question: String, history: [CopilotTurn]) async throws -> String {
        try await Task.sleep(for: .milliseconds(700))
        try Task.checkCancellation()
        return CopilotAnswers.answer(question, facts: CopilotFacts.demo())
    }

    private static let quickActions: [AIQuickAction] = [
        .init(icon: "doc.badge.plus", title: "Draft renewal letter", logText: "Drafted renewal letter"),
        .init(icon: "text.append", title: "Summarize my week", logText: "Generated weekly operations summary"),
        .init(icon: DS.Icons.reports, title: "Generate report", logText: "Built portfolio report (PDF)")
    ]
}

// MARK: - Live

/// Copilot on the live records. No quick actions: without a model there's
/// nothing behind them yet, and Copilot only offers what exists.
@MainActor
final class LiveCopilotRepository: CopilotRepositoryProtocol {

    private let properties: PropertyRepositoryProtocol
    private let tenants: TenantRepositoryProtocol
    private let payments: PaymentRepositoryProtocol
    private let maintenance: MaintenanceRepositoryProtocol

    init(properties: PropertyRepositoryProtocol, tenants: TenantRepositoryProtocol,
         payments: PaymentRepositoryProtocol, maintenance: MaintenanceRepositoryProtocol) {
        self.properties = properties
        self.tenants = tenants
        self.payments = payments
        self.maintenance = maintenance
    }

    private func facts(forceRefresh: Bool = false) async throws -> CopilotFacts {
        try await CopilotFacts.live(properties: properties, tenants: tenants, payments: payments,
                                    maintenance: maintenance, forceRefresh: forceRefresh)
    }

    func briefing(forceRefresh: Bool) async throws -> CopilotBriefing {
        CopilotBriefingBuilder.briefing(from: try await facts(forceRefresh: forceRefresh), quickActions: [], activity: [])
    }

    func run(_ quickAction: AIQuickAction) async throws -> AIActivityEntry {
        throw AppError.validation("That isn't available yet.")
    }

    func ask(_ question: String, history: [CopilotTurn]) async throws -> String {
        CopilotAnswers.answer(question, facts: try await facts())
    }
}
