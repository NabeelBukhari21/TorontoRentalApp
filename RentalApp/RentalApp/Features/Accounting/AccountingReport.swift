//
//  AccountingReport.swift
//  RentalApp (Purrperty)
//
//  Accounting — Profit and loss by month, and the T776 lines, from income
//  as earned and expenses. Pure values, so the sums are easy to check.
//  Line numbers and labels follow CRA's guide T4036.
//

import Foundation

/// Which homes a report covers.
enum PropertyScope: Hashable, Sendable {
    case all
    case property(id: String, name: String)
    /// Costs not tied to one home, like an accountant's fee.
    case shared

    var title: String {
        switch self {
        case .all: "All properties"
        case .property(_, let name): name
        case .shared: "Shared costs"
        }
    }
}

struct AccountingReport: Sendable {

    struct Month: Identifiable, Hashable, Sendable {
        let month: Int
        var earned: Decimal = 0
        var collected: Decimal = 0
        var expenses: Decimal = 0
        var id: Int { month }
        var net: Decimal { earned - expenses }
    }

    /// One T776 expense line and what's on it.
    struct ExpenseLine: Identifiable, Hashable, Sendable {
        let category: ExpenseCategory
        let total: Decimal
        var id: ExpenseCategory { category }
    }

    let year: Int
    let scope: PropertyScope
    let income: [IncomeEntry]
    let expenses: [Domain.Expense]
    /// Premium: loans and capital assets in scope.
    let loans: [Domain.Loan]
    let assets: [Domain.CapitalAsset]

    init(year: Int, scope: PropertyScope, income: [IncomeEntry], expenses: [Domain.Expense],
         loans: [Domain.Loan] = [], assets: [Domain.CapitalAsset] = []) {
        self.year = year
        self.scope = scope
        switch scope {
        case .all:
            self.income = income
            self.expenses = expenses
            self.loans = loans
            self.assets = assets
        case .property(let id, _):
            self.income = income.filter { $0.propertyID == id }
            self.expenses = expenses.filter { $0.propertyID?.description == id }
            self.loans = loans.filter { $0.propertyID?.description == id }
            self.assets = assets.filter { $0.propertyID?.description == id }
        case .shared:
            self.income = []
            self.expenses = expenses.filter { $0.propertyID == nil }
            self.loans = loans.filter { $0.propertyID == nil }
            self.assets = assets.filter { $0.propertyID == nil }
        }
    }

    // MARK: Income (T776 Part 3)

    /// Line 8141, gross rents.
    var grossRents: Decimal { income.filter { $0.line == .rent }.reduce(0) { $0 + $1.amount } }
    /// Line 8230, other income.
    var otherIncome: Decimal { income.filter { $0.line == .other }.reduce(0) { $0 + $1.amount } }
    /// Line 8299, total gross rental income.
    var grossIncome: Decimal { grossRents + otherIncome }
    /// Earned but not in yet: still income on the accrual method.
    var uncollected: Decimal { income.reduce(0) { $0 + ($1.amount - $1.collected) } }

    // MARK: Expenses (T776 Part 4)

    /// Current expenses only; capital is kept apart.
    var currentExpenses: [Domain.Expense] { expenses.filter { $0.category != .capital } }

    /// Interest on loans for the year (the rental share), on line 8710.
    /// Principal isn't deductible.
    var loanInterest: Decimal { loans.reduce(0) { $0 + LoanSchedule.deductibleInterest($1, year: year) } }

    var expenseLines: [ExpenseLine] {
        var totals = Dictionary(grouping: currentExpenses) { $0.category == .unknown ? .other : $0.category }
            .mapValues { $0.reduce(Decimal(0)) { $0 + $1.amount } }
        if loanInterest > 0 { totals[.interestBank, default: 0] += loanInterest }
        return totals.map { ExpenseLine(category: $0.key, total: $0.value) }
            .sorted { ($0.category.t776Line ?? "") < ($1.category.t776Line ?? "") }
    }

    var totalExpenses: Decimal { currentExpenses.reduce(0) { $0 + $1.amount } + loanInterest }

    /// Capital cost allowance for the year, limited so it can't make a loss.
    var cca: CCASummary { CCASummary(year: year, assets: assets, netBeforeCCA: netBeforeAdjustments) }
    /// After CCA: what's left once the allowed CCA is claimed.
    var netAfterCCA: Decimal { netBeforeAdjustments - cca.allowed }
    /// Line 9369, net income (loss) before adjustments.
    var netBeforeAdjustments: Decimal { grossIncome - totalExpenses }
    /// Improvements: claimed over years as CCA (step 12), not deducted now.
    var capitalSpent: Decimal { expenses.filter { $0.category == .capital }.reduce(0) { $0 + $1.amount } }
    /// GST/HST inside the expenses, for anyone registered.
    var salesTaxPaid: Decimal { currentExpenses.reduce(0) { $0 + ($1.salesTax ?? 0) } }

    // MARK: By month

    var months: [Month] {
        let calendar = Calendar.current
        var months = (1...12).map { Month(month: $0) }
        for entry in income {
            let index = calendar.component(.month, from: entry.earnedOn) - 1
            months[index].earned += entry.amount
            months[index].collected += entry.collected
        }
        for expense in currentExpenses {
            months[calendar.component(.month, from: expense.spentOn) - 1].expenses += expense.amount
        }
        for loan in loans {
            for (month, interest) in LoanSchedule.deductibleInterestByMonth(loan, year: year) {
                months[month - 1].expenses += interest
            }
        }
        return months
    }

    // MARK: CSV

    /// Every line, for a spreadsheet or an accountant.
    func entriesCSV(propertyNames: [String: String]) -> String {
        var rows = [["Date", "Type", "Property", "T776 line", "Category", "Description", "Amount", "GST/HST", "Collected"]]
        for entry in income.sorted(by: { $0.earnedOn < $1.earnedOn }) {
            rows.append([Self.day(entry.earnedOn), "Income", entry.propertyName, entry.line.rawValue,
                         entry.line == .rent ? "Gross rents" : "Other income", entry.label,
                         Self.money(entry.amount), "", Self.money(entry.collected)])
        }
        for expense in expenses.sorted(by: { $0.spentOn < $1.spentOn }) {
            rows.append([Self.day(expense.spentOn), expense.category == .capital ? "Capital" : "Expense",
                         expense.propertyID.flatMap { propertyNames[$0.description] } ?? "Shared",
                         expense.category.t776Line ?? "", expense.category.title,
                         [expense.vendor, expense.description].compactMap { $0 }.joined(separator: " · "),
                         Self.money(expense.amount), expense.salesTax.map(Self.money) ?? "", ""])
        }
        return Self.csv(rows)
    }

    /// The year by month.
    var monthlyCSV: String {
        var rows = [["Month", "Earned", "Collected", "Expenses", "Net"]]
        let names = Calendar.current.monthSymbols
        for month in months {
            rows.append(["\(names[month.month - 1]) \(year)", Self.money(month.earned), Self.money(month.collected),
                         Self.money(month.expenses), Self.money(month.net)])
        }
        rows.append(["Total", Self.money(grossIncome), Self.money(grossIncome - uncollected),
                     Self.money(totalExpenses), Self.money(netBeforeAdjustments)])
        return Self.csv(rows)
    }

    /// Quoted where needed (commas, quotes, line breaks), CRLF line ends.
    static func csv(_ rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                // A leading = + - @ would run as a formula in a spreadsheet.
                var value = field
                if let first = value.first, "=+-@".contains(first), Decimal(string: value) == nil { value = "'" + value }
                return value.contains(where: { ",\"\n\r".contains($0) }) ? "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" : value
            }
            .joined(separator: ",")
        }
        .joined(separator: "\r\n") + "\r\n"
    }

    private static func day(_ date: Date) -> String { SupabaseCoding.dateOnlyString(date) }

    private static func money(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(Locale(identifier: "en_CA")))
    }
}
