//
//  AccountingRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Accounting on the demo backend. Income comes from the
//  rent roll, month by month, as earned. Expenses are what you add plus a
//  believable year of property tax, insurance, utilities and fees, and
//  every finished repair with a cost (worked out from the repairs each
//  time, so it follows them, as the server's trigger does).
//

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class InMemoryAccountingRepository: AccountingRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "accounting.expenses") private var saved: [Domain.Expense] = []
    /// Repair expenses re-categorized by staff, by request id.
    @ObservationIgnored @WorkspaceLocal(saved: "accounting.repairCategories") private var repairCategories: [String: ExpenseCategory] = [:]
    @ObservationIgnored @WorkspaceLocal(saved: "accounting.seeded") private var seeded = false
    @ObservationIgnored private var receipts: [String: Data] = [:]
    private let payments: PaymentRepositoryProtocol

    init(payments: PaymentRepositoryProtocol) {
        self.payments = payments
    }

    func income(year: Int) async throws -> [IncomeEntry] {
        let calendar = Calendar.current
        let now = Date.now
        let lastMonth = calendar.component(.year, from: now) == year ? calendar.component(.month, from: now) : 12
        guard year <= calendar.component(.year, from: now) else { return [] }
        let months = (1...lastMonth).compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 1)) }
        let ids = Dictionary(FakeBackend.shared.properties.map { ($0.name, $0.id.description) }, uniquingKeysWith: { a, _ in a })
        let payments = self.payments
        // The months are independent: read them together.
        let rolls = try await withThrowingTaskGroup(of: RentRoll.self) { group in
            for month in months { group.addTask { @MainActor in try await payments.rentRoll(for: month, forceRefresh: false) } }
            var found: [RentRoll] = []
            for try await roll in group { found.append(roll) }
            return found
        }
        return rolls.flatMap { roll in
            roll.rows.map { row in
                IncomeEntry(id: row.id, propertyID: ids[row.propertyName], propertyName: row.propertyName,
                            earnedOn: row.dueOn, line: .rent, amount: Decimal(row.amountDue),
                            collected: Decimal(min(row.amountPaid, row.amountDue)),
                            label: "\(row.tenantName) · \(row.unitName)")
            }
        }
        .sorted { $0.earnedOn > $1.earnedOn }
    }

    func expenses(year: Int) async throws -> [Domain.Expense] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        let calendar = Calendar.current
        return (saved.filter { $0.deletedAt == nil } + repairExpenses())
            .filter { calendar.component(.year, from: $0.spentOn) == year }
            .sorted { $0.spentOn > $1.spentOn }
    }

    func save(_ draft: ExpenseDraft) async throws -> Domain.Expense {
        try await SimulatedLatency.wait(.write)
        if let problem = draft.problem { throw AppError.validation(problem) }
        // A repair's cost follows the repair; only its category is yours.
        if let id = draft.id, let repair = repairExpenses().first(where: { $0.id.description == id }),
           let requestID = repair.maintenanceRequestID {
            guard draft.amount == repair.amount else { throw AppError.validation("Change the cost on the repair; this follows it.") }
            repairCategories[requestID] = draft.category
            return repairExpenses().first { $0.id == repair.id } ?? repair
        }
        let path = draft.receipt.map { data in
            let path = "\(FakeBackend.shared.organization.id)/\(UUID().uuidString.lowercased()).jpg"
            receipts[path] = data
            return path
        } ?? draft.receiptPath
        let existing = draft.id.flatMap { id in saved.firstIndex { $0.id.description == id } }
        let expense = Domain.Expense(
            id: existing.map { saved[$0].id } ?? .init(), organizationID: FakeBackend.shared.organization.id,
            propertyID: draft.propertyID.map { .init(stringLiteral: $0) }, category: draft.category,
            vendor: draft.vendor.trimmed, description: draft.description.trimmed, amount: draft.amount,
            salesTax: draft.salesTax, spentOn: draft.spentOn, receiptPath: path,
            source: draft.receipt != nil ? .receipt : draft.source, maintenanceRequestID: nil,
            createdAt: existing.map { saved[$0].createdAt } ?? .now, updatedAt: .now, deletedAt: nil)
        if let existing { saved[existing] = expense } else { saved.append(expense) }
        return expense
    }

    func delete(expenseID: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = saved.firstIndex(where: { $0.id.description == expenseID }) else {
            throw AppError.validation("Repair costs go away when the repair is cancelled.")
        }
        saved[index].deletedAt = .now
    }

    func receiptURL(_ expense: Domain.Expense) async throws -> URL {
        try await SimulatedLatency.wait(.detail)
        guard let path = expense.receiptPath else { throw AppError.notFound("Receipt") }
        let data = receipts[path] ?? Self.sampleReceipt(expense)
        let folder = FileManager.default.temporaryDirectory.appending(path: "receipts/\(expense.id)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Receipt.\(receipts[path] == nil ? "pdf" : "jpg")")
        try data.write(to: url, options: .completeFileProtection)
        return url
    }

    // MARK: Repairs (demo)

    /// A vendor's final cost on a repair made in the app, as the server's
    /// repair trigger records it.
    func addRepairInvoice(requestID: String, title: String, vendor: String?, amount: Decimal) {
        saved.removeAll { $0.maintenanceRequestID == requestID }
        saved.append(Domain.Expense(
            id: .init(), organizationID: FakeBackend.shared.organization.id, propertyID: nil, category: .repairs,
            vendor: vendor, description: String(title.prefix(500)), amount: amount, salesTax: nil, spentOn: .now,
            receiptPath: nil, source: .repair, maintenanceRequestID: requestID, createdAt: .now, updatedAt: .now, deletedAt: nil))
    }

    // MARK: Bank feed (demo)

    /// An expense from a sorted bank transaction; returns its id.
    func addBankExpense(amount: Decimal, on day: Date, vendor: String, category: ExpenseCategory, propertyID: String?) -> String {
        let expense = Domain.Expense(
            id: .init(), organizationID: FakeBackend.shared.organization.id,
            propertyID: propertyID.map { .init(stringLiteral: $0) }, category: category, vendor: String(vendor.prefix(120)),
            description: "From your bank feed", amount: amount, salesTax: nil, spentOn: day, receiptPath: nil,
            source: .bank, maintenanceRequestID: nil, createdAt: .now, updatedAt: .now, deletedAt: nil)
        saved.append(expense)
        return expense.id.description
    }

    func updateBankExpense(id: String, category: ExpenseCategory, propertyID: String?) {
        guard let index = saved.firstIndex(where: { $0.id.description == id }) else { return }
        saved[index].category = category
        saved[index].propertyID = propertyID.map { .init(stringLiteral: $0) }
        saved[index].deletedAt = nil
    }

    func removeBankExpense(id: String) {
        guard let index = saved.firstIndex(where: { $0.id.description == id }) else { return }
        saved[index].deletedAt = .now
    }

    // MARK: Repairs flow in

    private func repairExpenses() -> [Domain.Expense] {
        let backend = FakeBackend.shared
        return backend.requests.compactMap { request in
            guard request.status == .completed, request.deletedAt == nil, let cost = request.actualCost, cost.amount > 0 else { return nil }
            let day = request.resolvedAt ?? request.updatedAt
            let key = request.id.description
            return Domain.Expense(
                id: .init(request.id.rawValue), organizationID: request.organizationID, propertyID: request.propertyID,
                category: repairCategories[key] ?? .repairs,
                vendor: request.assignedVendorID.flatMap { id in backend.vendors.first { $0.id == id }?.companyName },
                description: request.title, amount: cost.amount, salesTax: nil, spentOn: day, receiptPath: nil,
                source: .repair, maintenanceRequestID: key, createdAt: day, updatedAt: day, deletedAt: nil)
        }
    }

    // MARK: Demo seed

    /// A plain year of running costs for the first few homes, last year and
    /// this year to date.
    private func seedIfNeeded() {
        guard !seeded, FakeBackend.workspace == .demo else { return }
        seeded = true
        let backend = FakeBackend.shared
        let calendar = Calendar.current
        let thisYear = calendar.component(.year, from: .now)
        let org = backend.organization.id
        func add(_ property: Domain.Property?, _ category: ExpenseCategory, _ vendor: String, _ what: String,
                 _ amount: Int, _ year: Int, _ month: Int, _ day: Int = 15, tax: Bool = false) {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)), date <= .now else { return }
            let total = Decimal(amount)
            saved.append(Domain.Expense(
                id: .init(), organizationID: org, propertyID: property?.id, category: category, vendor: vendor,
                description: what, amount: total, salesTax: tax ? (total * 13 / 113).rounded(2) : nil, spentOn: date,
                receiptPath: nil, source: .manual, maintenanceRequestID: nil, createdAt: date, updatedAt: date, deletedAt: nil))
        }
        for year in [thisYear - 1, thisYear] {
            for (index, property) in backend.properties.prefix(4).enumerated() {
                let units = max(1, backend.units.filter { $0.propertyID == property.id }.count)
                let tax = 900 + units * 310 + index * 140
                for month in [3, 5, 7, 9] { add(property, .propertyTaxes, "City of Toronto", "Property tax instalment", tax, year, month, 1) }
                add(property, .insurance, "Maple Mutual", "Building insurance, one year", 1_400 + units * 95, year, 1, 10)
                for month in 1...12 {
                    add(property, .utilities, "Toronto Hydro", "Common-area hydro", 60 + units * 9 + (month % 3) * 7, year, month, 20, tax: true)
                }
            }
            add(nil, .professionalFees, "Lakeshore CPA", "Preparing last year's rental statements", 950, year, 4, 12, tax: true)
            add(nil, .advertising, "Rentals.ca", "Featured listing", 79, year, 6, 3, tax: true)
            add(nil, .interestBank, "RBC", "Business account fees", 180, year, 12, 31)
        }
    }

    private static func sampleReceipt(_ expense: Domain.Expense) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 420)).pdfData { context in
            context.beginPage()
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)]
            ["\(expense.vendor ?? "Receipt")", expense.spentOn.formatted(date: .abbreviated, time: .omitted), "",
             expense.description ?? "", "", "TOTAL  \(expense.amount.formatted(.currency(code: "CAD")))", "", "(sample)"]
                .joined(separator: "\n").draw(in: CGRect(x: 24, y: 24, width: 252, height: 380), withAttributes: attrs)
        }
    }
}

extension Decimal {
    /// Rounded to `places` decimals, half up.
    func rounded(_ places: Int) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, places, .plain)
        return result
    }
}

private extension String {
    var trimmed: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
