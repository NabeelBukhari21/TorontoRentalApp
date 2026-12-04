//
//  ProAccountingRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Premium accounting on the demo backend: a building and
//  appliances for the first homes, a mortgage, and a sample bank ("Flinks
//  Capital (sample)") whose transactions look like a landlord's month.
//  Rules and sorting behave as the server's (apply_bank_rules,
//  sort_bank_transaction).
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryProAccountingRepository: ProAccountingRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "pro.assets") private var savedAssets: [Domain.CapitalAsset] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.loans") private var savedLoans: [Domain.Loan] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.connections") private var connections: [Domain.BankConnection] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.accounts") private var accounts: [Domain.BankAccount] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.transactions") private var transactions: [Domain.BankTransaction] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.rules") private var rules: [Domain.BankRule] = []
    @ObservationIgnored @WorkspaceLocal(saved: "pro.seeded") private var seeded = false
    private let accounting: InMemoryAccountingRepository

    init(accounting: InMemoryAccountingRepository) {
        self.accounting = accounting
    }

    // MARK: Assets

    func assets() async throws -> [Domain.CapitalAsset] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        return savedAssets.filter { $0.deletedAt == nil }.sorted { $0.acquiredOn < $1.acquiredOn }
    }

    func save(_ asset: Domain.CapitalAsset) async throws -> Domain.CapitalAsset {
        try await SimulatedLatency.wait(.write)
        if let problem = AssetDraftRules.problem(asset) { throw AppError.validation(problem) }
        var asset = asset
        asset.updatedAt = .now
        if let index = savedAssets.firstIndex(where: { $0.id == asset.id }) { savedAssets[index] = asset } else { savedAssets.append(asset) }
        return asset
    }

    func deleteAsset(id: String) async throws {
        try await SimulatedLatency.wait(.write)
        if let index = savedAssets.firstIndex(where: { $0.id.description == id }) { savedAssets[index].deletedAt = .now }
    }

    // MARK: Loans

    func loans() async throws -> [Domain.Loan] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        return savedLoans.filter { $0.deletedAt == nil }.sorted { $0.startsOn < $1.startsOn }
    }

    func save(_ loan: Domain.Loan) async throws -> Domain.Loan {
        try await SimulatedLatency.wait(.write)
        if let problem = LoanDraftRules.problem(loan) { throw AppError.validation(problem) }
        var loan = loan
        loan.updatedAt = .now
        if let index = savedLoans.firstIndex(where: { $0.id == loan.id }) { savedLoans[index] = loan } else { savedLoans.append(loan) }
        return loan
    }

    func deleteLoan(id: String) async throws {
        try await SimulatedLatency.wait(.write)
        if let index = savedLoans.firstIndex(where: { $0.id.description == id }) { savedLoans[index].deletedAt = .now }
    }

    // MARK: Bank feed

    func bankConnections() async throws -> [Domain.BankConnection] {
        try await SimulatedLatency.wait(.list)
        return connections
    }

    func bankAccounts() async throws -> [Domain.BankAccount] { accounts }

    func bankTransactions() async throws -> [Domain.BankTransaction] {
        try await SimulatedLatency.wait(.list)
        let live = Set(accounts.map(\.id))
        return transactions.filter { live.contains($0.accountID) }.sorted { $0.postedOn > $1.postedOn }
    }

    func bankRules() async throws -> [Domain.BankRule] { rules.sorted { $0.priority < $1.priority } }

    func save(_ rule: Domain.BankRule) async throws -> Domain.BankRule {
        try await SimulatedLatency.wait(.write)
        guard rule.matchText.trimmingCharacters(in: .whitespaces).count >= 2 else { throw AppError.validation("Match at least two letters.") }
        guard rule.action != .expense || rule.category != nil else { throw AppError.validation("Choose a category.") }
        if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule } else { rules.append(rule) }
        applyRules()
        return rule
    }

    func deleteRule(id: String) async throws {
        try await SimulatedLatency.wait(.write)
        rules.removeAll { $0.id.description == id }
    }

    func sort(_ transaction: Domain.BankTransaction, as status: Domain.BankTransaction.Status,
              category: ExpenseCategory?, propertyID: String?) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = transactions.firstIndex(where: { $0.id == transaction.id }) else { throw AppError.notFound("Transaction") }
        switch status {
        case .expense:
            guard let debit = transactions[index].debit, debit > 0 else { throw AppError.validation("Only money going out can be an expense.") }
            guard let category, category != .unknown else { throw AppError.validation("Choose a category.") }
            if let expenseID = transactions[index].expenseID {
                accounting.updateBankExpense(id: expenseID, category: category, propertyID: propertyID)
            } else {
                transactions[index].expenseID = accounting.addBankExpense(
                    amount: debit, on: transactions[index].postedOn, vendor: transactions[index].description,
                    category: category, propertyID: propertyID)
            }
        default:
            if let expenseID = transactions[index].expenseID { accounting.removeBankExpense(id: expenseID) }
        }
        transactions[index].status = status == .unknown ? .new : status
    }

    func connectURL() async throws -> URL? { nil }

    func link(loginID: String?, institution: String?) async throws {
        try await SimulatedLatency.wait(.write)
        try await Task.sleep(for: .seconds(1))
        let connection = Domain.BankConnection(
            id: .init(), organizationID: FakeBackend.shared.organization.id, provider: "flinks",
            institution: "Flinks Capital (sample)", status: .connected, lastSyncedAt: .now, lastError: nil, createdAt: .now)
        connections.append(connection)
        let account = Domain.BankAccount(id: .init(), connectionID: connection.id, title: "Rental chequing",
                                         lastFour: "4821", currency: "CAD", balance: 18_420.55)
        accounts.append(account)
        transactions += Self.sampleTransactions(account: account.id)
        applyRules()
    }

    func sync(connectionID: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = connections.firstIndex(where: { $0.id.description == connectionID }) else { throw AppError.notFound("Bank") }
        connections[index].lastSyncedAt = .now
        applyRules()
    }

    func disconnect(connectionID: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = connections.firstIndex(where: { $0.id.description == connectionID }) else { return }
        connections[index].status = .disconnected
        let gone = Set(accounts.filter { $0.connectionID == connections[index].id }.map(\.id))
        accounts.removeAll { gone.contains($0.id) }
    }

    // MARK: Rules

    private func applyRules() {
        let ordered = rules.sorted { $0.priority < $1.priority }
        for index in transactions.indices where transactions[index].status == .new {
            guard let rule = ordered.first(where: { $0.matches(transactions[index]) }) else { continue }
            if rule.action == .expense, let category = rule.category, let debit = transactions[index].debit {
                transactions[index].expenseID = accounting.addBankExpense(
                    amount: debit, on: transactions[index].postedOn, vendor: transactions[index].description,
                    category: category, propertyID: rule.propertyID?.description)
                transactions[index].status = .expense
            } else {
                transactions[index].status = .ignored
            }
            transactions[index].ruleID = rule.id.description
        }
    }

    // MARK: Demo seed

    private func seedIfNeeded() {
        guard !seeded, FakeBackend.workspace == .demo else { return }
        seeded = true
        let backend = FakeBackend.shared
        let calendar = Calendar.current
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d)) ?? .now }
        let org = backend.organization.id
        let homes = Array(backend.properties.prefix(2))
        if let first = homes.first {
            savedAssets.append(.init(id: .init(), organizationID: org, propertyID: first.id, name: "\(first.name) building", ccaClass: .class1,
                                     customRate: nil, capitalCost: 1_640_000, landCost: 910_000, acquiredOn: day(2021, 6, 15),
                                     availableOn: day(2021, 6, 15), openingUCC: nil, openingYear: nil, disposedOn: nil, proceeds: nil,
                                     expenseID: nil, createdAt: .now, updatedAt: .now, deletedAt: nil))
            savedAssets.append(.init(id: .init(), organizationID: org, propertyID: first.id, name: "Fridges and stoves (6 units)", ccaClass: .class8,
                                     customRate: nil, capitalCost: 14_400, landCost: nil, acquiredOn: day(2025, 4, 2),
                                     availableOn: day(2025, 4, 10), openingUCC: nil, openingYear: nil, disposedOn: nil, proceeds: nil,
                                     expenseID: nil, createdAt: .now, updatedAt: .now, deletedAt: nil))
            savedLoans.append(.init(id: .init(), organizationID: org, propertyID: first.id, lender: "RBC", principal: 1_180_000,
                                    annualRate: 0.0479, compounding: .semiAnnual, frequency: .monthly, amortizationMonths: 300,
                                    startsOn: day(2021, 7, 1), payment: nil, rentalShare: 1, createdAt: .now, updatedAt: .now, deletedAt: nil))
        }
        if homes.count > 1 {
            let second = homes[1]
            savedAssets.append(.init(id: .init(), organizationID: org, propertyID: second.id, name: "\(second.name) building", ccaClass: .class1,
                                     customRate: nil, capitalCost: 980_000, landCost: 640_000, acquiredOn: day(2015, 3, 1),
                                     availableOn: day(2015, 3, 1), openingUCC: 812_400, openingYear: 2024, disposedOn: nil, proceeds: nil,
                                     expenseID: nil, createdAt: .now, updatedAt: .now, deletedAt: nil))
        }
        rules = [
            .init(id: .init(), matchText: "E-TRANSFER", action: .ignored, category: nil, propertyID: nil, priority: 10),
            .init(id: .init(), matchText: "TORONTO HYDRO", action: .expense, category: .utilities, propertyID: homes.first?.id, priority: 20),
        ]
    }

    /// Two months of a landlord's chequing account, clearly a sample.
    static func sampleTransactions(account: Domain.Identifier<Domain.BankAccount>) -> [Domain.BankTransaction] {
        let calendar = Calendar.current
        let rows: [(Int, String, Decimal?, Decimal?)] = [
            (2, "E-TRANSFER RECEIVED RENT UNIT 101", nil, 2_190), (2, "E-TRANSFER RECEIVED RENT UNIT 102", nil, 2_350),
            (3, "PAD RBC MORTGAGE PMT", 6_727.32, nil), (6, "TORONTO HYDRO-ELECTRIC", 142.10, nil),
            (9, "ENBRIDGE GAS DISTRIBUTION", 318.44, nil), (12, "HOME DEPOT #7051", 66.04, nil),
            (15, "CITY OF TORONTO TAX", 2_140.00, nil), (21, "STAPLES #112", 38.97, nil),
            (28, "MONTHLY ACCOUNT FEE", 16.95, nil), (33, "E-TRANSFER RECEIVED RENT UNIT 101", nil, 2_190),
            (36, "TORONTO HYDRO-ELECTRIC", 131.62, nil), (40, "KIJIJI FEATURED AD", 24.99, nil),
            (44, "TRANSFER TO SAVINGS", 3_000, nil), (47, "LAKESHORE CPA", 452.00, nil),
        ]
        return rows.map { daysAgo, text, debit, credit in
            Domain.BankTransaction(id: .init(), accountID: account,
                                   postedOn: calendar.startOfDay(for: calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now),
                                   description: text, debit: debit, credit: credit, status: .new, expenseID: nil, ruleID: nil)
        }
    }
}

/// The checks both backends make on an asset before saving it.
enum AssetDraftRules {
    static func problem(_ asset: Domain.CapitalAsset) -> String? {
        if asset.name.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if asset.capitalCost <= 0 { return "Add what it cost (without the land)." }
        if asset.availableOn < asset.acquiredOn { return "It can't be in use before you got it." }
        if asset.ccaClass == .other, (asset.customRate ?? 0) <= 0 || (asset.customRate ?? 0) > 1 { return "Add the class's rate." }
        if (asset.openingUCC == nil) != (asset.openingYear == nil) { return "Add both the UCC and the year it's from." }
        return nil
    }
}

enum LoanDraftRules {
    static func problem(_ loan: Domain.Loan) -> String? {
        if loan.lender.trimmingCharacters(in: .whitespaces).isEmpty { return "Who's the lender?" }
        if loan.principal <= 0 { return "Add the amount borrowed." }
        if loan.annualRate < 0 || loan.annualRate >= 0.5 { return "That rate doesn't look right." }
        if loan.amortizationMonths < 1 || loan.amortizationMonths > 600 { return "Amortization is 1 to 50 years." }
        if loan.rentalShare <= 0 || loan.rentalShare > 1 { return "The rental share is between 1% and 100%." }
        return nil
    }
}
