//
//  AccountingViewModel.swift
//  RentalApp (Purrperty)
//
//  Accounting — One year's money: income as earned, expenses, the profit
//  and loss by month, the T776 lines (Premium), and CSV exports.
//

import Foundation
import Observation

@MainActor
@Observable
final class AccountingViewModel {

    var year: Int {
        didSet { if year != oldValue { Task { await load() } } }
    }
    var scope: PropertyScope = .all
    private(set) var state: LoadState<Bool> = .idle
    private(set) var income: [IncomeEntry] = []
    private(set) var expenses: [Domain.Expense] = []
    private(set) var loans: [Domain.Loan] = []
    private(set) var assets: [Domain.CapitalAsset] = []
    private(set) var properties: [(id: String, name: String)] = []
    var errorMessage: String?
    var previewURL: URL?

    private let repository: AccountingRepositoryProtocol
    let pro: ProAccountingRepositoryProtocol
    /// For matching e-Transfers in the bank feed to the rent roll.
    let payments: PaymentRepositoryProtocol
    private let propertyRepository: PropertyRepositoryProtocol
    let premium: PremiumGate

    init(container: AppContainer) {
        repository = container.lifecycle.accounting
        pro = container.lifecycle.proAccounting
        payments = container.payments
        propertyRepository = container.properties
        premium = container.premium
        year = Calendar.current.component(.year, from: .now)
    }

    var report: AccountingReport {
        AccountingReport(year: year, scope: scope, income: income, expenses: expenses, loans: loans, assets: assets)
    }

    /// This year and the six before it.
    var years: [Int] {
        let now = Calendar.current.component(.year, from: .now)
        return Array((now - 6...now).reversed())
    }

    var propertyNames: [String: String] { Dictionary(properties.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }

    func propertyName(_ expense: Domain.Expense) -> String {
        expense.propertyID.flatMap { propertyNames[$0.description] } ?? "Shared"
    }

    // MARK: Loading

    func load() async {
        if state.value == nil { state = .loading }
        let year = self.year
        do {
            async let incomeRead = repository.income(year: year)
            async let expensesRead = repository.expenses(year: year)
            async let propertiesRead = propertyRepository.properties(
                matching: PropertyQuery(filter: .all, sort: SortOrder(.name)), forceRefresh: false)
            let (income, expenses) = try await (incomeRead, expensesRead)
            guard year == self.year else { return }
            self.income = income
            self.expenses = expenses
            properties = ((try? await propertiesRead.items) ?? []).map { ($0.id, $0.name) }
            await loadPro()
            state = .loaded(true)
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    /// Loans and assets (Premium); a plan without them just has none.
    func loadPro() async {
        async let loansRead = pro.loans()
        async let assetsRead = pro.assets()
        loans = (try? await loansRead) ?? loans
        assets = (try? await assetsRead) ?? assets
    }

    /// After the bank feed sorts things into expenses.
    func reloadExpenses() async {
        if let fresh = try? await repository.expenses(year: year) { expenses = fresh }
    }

    // MARK: Expenses

    func save(_ draft: ExpenseDraft) async -> Bool {
        do {
            let saved = try await repository.save(draft)
            if let index = expenses.firstIndex(where: { $0.id == saved.id }) {
                expenses[index] = saved
            } else if Calendar.current.component(.year, from: saved.spentOn) == year {
                expenses.append(saved)
            }
            expenses.removeAll { Calendar.current.component(.year, from: $0.spentOn) != year }
            expenses.sort { $0.spentOn > $1.spentOn }
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    func delete(_ expense: Domain.Expense) async {
        do {
            try await repository.delete(expenseID: expense.id.description)
            expenses.removeAll { $0.id == expense.id }
        } catch {
            errorMessage = message(error)
        }
    }

    func openReceipt(_ expense: Domain.Expense) async {
        do {
            previewURL = try await repository.receiptURL(expense)
        } catch {
            errorMessage = message(error)
        }
    }

    // MARK: Exports

    /// Writes a CSV where the share sheet can pick it up.
    func exportFile(_ kind: ExportKind) -> URL? {
        let report = self.report
        let text = kind == .entries ? report.entriesCSV(propertyNames: propertyNames) : report.monthlyCSV
        let scopeName = report.scope.title.replacingOccurrences(of: "/", with: "-")
        let name = "\(kind == .entries ? "Rental entries" : "Profit and loss") \(year) - \(scopeName).csv"
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        do {
            try Data(text.utf8).write(to: url, options: .completeFileProtection)
            return url
        } catch {
            errorMessage = "The file couldn't be made."
            return nil
        }
    }

    enum ExportKind { case monthly, entries }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
    }
}
