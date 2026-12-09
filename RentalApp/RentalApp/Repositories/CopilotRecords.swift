//
//  CopilotRecords.swift
//  RentalApp (Purrperty)
//
//  Repositories — Copilot reads the newer records too: leads, viewings,
//  applications, signatures, tenant insurance, vendor quotes, expenses,
//  online rent and rent reporting. A decorator over any Copilot
//  repository: questions about these are answered from the repositories
//  (so the same on the demo and on Supabase, under the same access rules);
//  everything else goes to the repository it wraps.
//

import Foundation

@MainActor
final class RecordsAwareCopilot: CopilotRepositoryProtocol {

    private let base: CopilotRepositoryProtocol
    private let lifecycle: LifecycleServices

    init(base: CopilotRepositoryProtocol, lifecycle: LifecycleServices) {
        self.base = base
        self.lifecycle = lifecycle
    }

    func briefing(forceRefresh: Bool) async throws -> CopilotBriefing {
        try await base.briefing(forceRefresh: forceRefresh)
    }

    func run(_ quickAction: AIQuickAction) async throws -> AIActivityEntry {
        try await base.run(quickAction)
    }

    func ask(_ question: String, history: [CopilotTurn]) async throws -> String {
        if let topic = Topic(question), let answer = try? await answer(topic) { return answer }
        return try await base.ask(question, history: history)
    }

    // MARK: Topics

    enum Topic {
        case leads, viewings, applications, signatures, insurance, expenses, onlineRent, rentReporting

        init?(_ question: String) {
            let q = question.lowercased()
            func has(_ words: String...) -> Bool { words.contains { q.contains($0) } }
            if has("insur") { self = .insurance }
            else if has("showing", "viewing", "tour") { self = .viewings }
            else if has("application", "applicant", "screen") { self = .applications }
            else if has("lead", "inquir", "enquir", "prospect") { self = .leads }
            else if has("sign", "signature", "envelope") { self = .signatures }
            else if has("expense", "spent", "spend", "cost", "tax", "t776") { self = .expenses }
            else if has("rent reporting", "credit", "frontlobby") { self = .rentReporting }
            else if has("online", "stripe", "autopay", "card", "debit") { self = .onlineRent }
            else { return nil }
        }
    }

    private func answer(_ topic: Topic) async throws -> String {
        switch topic {
        case .leads:
            let leads = try await lifecycle.leads.leads(listingID: nil)
            let new = leads.filter { $0.status == .new }
            guard !leads.isEmpty else { return "No leads yet. They come in from your listings." }
            let names = new.prefix(3).map(\.name)
            return "\(leads.count) leads in all, \(new.count) new\(names.isEmpty ? "" : ": \(list(names))\(new.count > 3 ? ", and more" : "")"). Reply from Listings ▸ Leads."

        case .viewings:
            let week = Date.now.addingTimeInterval(7 * 86_400)
            let slots = try await lifecycle.showings.slots(listingID: nil).filter { $0.startsAt > .now && $0.startsAt < week }
            guard !slots.isEmpty else { return "No viewings are scheduled in the next 7 days." }
            let bookings = try await lifecycle.showings.bookings(slotIDs: slots.map(\.id.description))
            let first = slots.min { $0.startsAt < $1.startsAt }!
            return "\(slots.count) viewing \(slots.count == 1 ? "time" : "times") in the next 7 days with \(bookings.count) \(bookings.count == 1 ? "booking" : "bookings"). The next is \(first.startsAt.formatted(.dateTime.weekday(.wide).hour().minute()))."

        case .applications:
            let apps = try await lifecycle.applications.applications(listingID: nil)
            let toReview = apps.filter { $0.application.status == .submitted }
            guard !apps.isEmpty else { return "No applications yet." }
            return "\(toReview.count) \(toReview.count == 1 ? "application is" : "applications are") waiting for you to review, of \(apps.count) in all."

        case .signatures:
            let out = try await lifecycle.signatures.envelopes(subjectKind: nil, subjectID: nil).filter { $0.envelope.status == .sent }
            guard !out.isEmpty else { return "Nothing is waiting to be signed." }
            return "\(out.count) \(out.count == 1 ? "document is" : "documents are") out for signing: \(list(out.prefix(3).map(\.envelope.title)))\(out.count > 3 ? ", and more" : "")."

        case .insurance:
            let rows = try await lifecycle.insurance.compliance()
            let missing = rows.filter { $0.state == .missing || $0.state == .expired }
            let toCheck = rows.filter { $0.state == .submitted }
            let ending = rows.filter { $0.state == .expiring }
            if missing.isEmpty && toCheck.isEmpty && ending.isEmpty { return "Every lease that needs tenant insurance has it." }
            var parts: [String] = []
            if !toCheck.isEmpty { parts.append("\(toCheck.count) to check") }
            if !missing.isEmpty { parts.append("\(missing.count) missing or ended (\(list(missing.prefix(3).map(\.tenantName))))") }
            if !ending.isEmpty { parts.append("\(ending.count) ending within 30 days") }
            return "Tenant insurance: \(list(parts)). See Properties ▸ Tenant insurance."

        case .expenses:
            let year = Calendar.current.component(.year, from: .now)
            let expenses = try await lifecycle.accounting.expenses(year: year).filter { $0.deletedAt == nil }
            guard !expenses.isEmpty else { return "No expenses recorded for \(year) yet." }
            let total = expenses.reduce(Decimal(0)) { $0 + $1.amount }
            let byCategory = Dictionary(grouping: expenses, by: \.category)
                .map { ($0.key, $0.value.reduce(Decimal(0)) { $0 + $1.amount }) }.sorted { $0.1 > $1.1 }
            let top = byCategory.prefix(3).map { "\($0.0.title) \(money($0.1))" }
            return "\(money(total)) of expenses in \(year) so far. The biggest: \(list(top)). Money and taxes has the T776 lines."

        case .onlineRent:
            let settings = try await lifecycle.onlinePayments.settings()
            guard settings.acceptsOnline else { return "Online rent is off. Turn it on from Rent ▸ Online payments; tenants never pay a fee." }
            let recent = try await lifecycle.onlinePayments.recentPayments()
            let processing = recent.filter { $0.status == .processing }
            return "Tenants can pay online. \(recent.count) online \(recent.count == 1 ? "payment" : "payments") so far\(processing.isEmpty ? "" : ", \(processing.count) still clearing")."

        case .rentReporting:
            let overview = try await lifecycle.rentReporting.overview()
            guard overview.isConnected else { return "Rent reporting isn't offered yet. Connect FrontLobby from Rent ▸ Rent reporting; tenants choose for themselves." }
            return "\(overview.enrolled.count) \(overview.enrolled.count == 1 ? "tenant has" : "tenants have") opted in to rent reporting, and \(overview.monthsSent) on-time months have been reported."
        }
    }

    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: "CAD").precision(.fractionLength(0)))
    }

    private func list(_ items: [String]) -> String {
        switch items.count {
        case 0: ""
        case 1: items[0]
        case 2: "\(items[0]) and \(items[1])"
        default: items.dropLast().joined(separator: ", ") + ", and " + items.last!
        }
    }
}
