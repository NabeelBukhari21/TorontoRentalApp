//
//  Accounting.swift
//  RentalApp (Purrperty)
//
//  Domain — Expenses, and income as earned, sorted onto the lines of CRA
//  Form T776 (Statement of Real Estate Rentals). Line numbers and labels
//  are from CRA's guide T4036, Rental Income. Tables:
//  supabase/migrations/20261210000100_accounting.sql.
//

import Foundation

extension Domain {

    struct Expense: Record, OrganizationScoped, SoftDeletable {

        typealias Subject = Expense
        static let tableName = "expenses"
        static let bucket = "receipts"

        let id: Identifier<Expense>
        let organizationID: Identifier<Organization>
        /// Nil: shared by the whole portfolio.
        var propertyID: Identifier<Property>?
        var category: ExpenseCategory
        var vendor: String?
        var description: String?
        /// What was paid, sales tax included.
        var amount: Decimal
        /// The GST/HST inside `amount`.
        var salesTax: Decimal?
        var spentOn: Date
        var receiptPath: String?
        var source: Source
        var maintenanceRequestID: String?
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        enum Source: String, FallbackDecodable {
            case manual, receipt, repair, bank, unknown
            var title: String {
                switch self {
                case .manual: "Added by you"
                case .receipt: "Scanned receipt"
                case .repair: "From a repair"
                case .bank: "From your bank feed"
                case .unknown: "Unknown"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, category, vendor, description, amount, source
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case salesTax = "sales_tax"
            case spentOn = "spent_on"
            case receiptPath = "receipt_path"
            case maintenanceRequestID = "maintenance_request_id"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }
}

/// An expense category, each on one T776 line (T4036, chapter 3).
enum ExpenseCategory: String, Domain.FallbackDecodable, CaseIterable, Identifiable {
    case advertising
    case insurance
    case interestBank = "interest_bank"
    case office
    case professionalFees = "professional_fees"
    case management
    case repairs
    case salaries
    case propertyTaxes = "property_taxes"
    case travel
    case utilities
    case motorVehicle = "motor_vehicle"
    case other
    /// Lasting improvements: claimed over years as CCA, not this year.
    case capital
    case unknown

    var id: String { rawValue }
    static let pickable: [ExpenseCategory] = allCases.filter { $0 != .unknown }

    /// The T776 line, or nil for capital (not a current expense).
    var t776Line: String? {
        switch self {
        case .advertising: "8521"
        case .insurance: "8690"
        case .interestBank: "8710"
        case .office: "8810"
        case .professionalFees: "8860"
        case .management: "8871"
        case .repairs: "8960"
        case .salaries: "9060"
        case .propertyTaxes: "9180"
        case .travel: "9200"
        case .utilities: "9220"
        case .motorVehicle: "9281"
        case .other, .unknown: "9270"
        case .capital: nil
        }
    }

    /// As CRA labels the line.
    var title: String {
        switch self {
        case .advertising: "Advertising"
        case .insurance: "Insurance"
        case .interestBank: "Interest and bank charges"
        case .office: "Office expenses"
        case .professionalFees: "Professional fees"
        case .management: "Management and administration fees"
        case .repairs: "Repairs and maintenance"
        case .salaries: "Salaries, wages, and benefits"
        case .propertyTaxes: "Property taxes"
        case .travel: "Travel"
        case .utilities: "Utilities"
        case .motorVehicle: "Motor vehicle expenses"
        case .other, .unknown: "Other expenses"
        case .capital: "Improvement (capital)"
        }
    }

    var symbol: String {
        switch self {
        case .advertising: "megaphone.fill"
        case .insurance: "shield.fill"
        case .interestBank: "building.columns.fill"
        case .office: "paperclip"
        case .professionalFees: "briefcase.fill"
        case .management: "person.2.fill"
        case .repairs: "wrench.and.screwdriver.fill"
        case .salaries: "person.badge.clock.fill"
        case .propertyTaxes: "building.2.fill"
        case .travel: "car.fill"
        case .utilities: "bolt.fill"
        case .motorVehicle: "fuelpump.fill"
        case .other, .unknown: "square.grid.2x2.fill"
        case .capital: "hammer.fill"
        }
    }

    /// What belongs here, in a line.
    var hint: String {
        switch self {
        case .advertising: "Listing ads, signs, posting fees."
        case .insurance: "Building and landlord insurance for the year it covers."
        case .interestBank: "Mortgage interest (not principal) and bank fees."
        case .office: "Supplies like stationery and postage."
        case .professionalFees: "Legal and accounting fees."
        case .management: "A property manager's or admin fees."
        case .repairs: "Fixes that put things back as they were."
        case .salaries: "Wages you paid someone to look after the property."
        case .propertyTaxes: "Municipal property tax."
        case .travel: "Travel to collect rent or do repairs."
        case .utilities: "Hydro, gas, water you pay for the rental."
        case .motorVehicle: "Running costs of a vehicle used for the rental."
        case .other, .unknown: "Anything that doesn't fit elsewhere."
        case .capital: "Improvements that last, like a new roof: claimed over years as CCA, not deducted now (T4036)."
        }
    }

    /// A best guess from the words on a receipt, for the scanner.
    static func guess(from text: String) -> ExpenseCategory? {
        let words = text.lowercased()
        let table: [(ExpenseCategory, [String])] = [
            (.utilities, ["hydro", "enbridge", "toronto water", "alectra", "electric", "gas bill", "utility"]),
            (.propertyTaxes, ["property tax", "tax bill", "city of toronto revenue"]),
            (.insurance, ["insurance", "policy", "premium"]),
            (.repairs, ["home depot", "rona", "lowe", "plumb", "electrical", "repair", "hardware", "paint"]),
            (.advertising, ["kijiji", "rentals.ca", "zumper", "advertis", "facebook ads"]),
            (.professionalFees, ["legal", "lawyer", "law office", "accounting", "cpa", "paralegal"]),
            (.office, ["staples", "office", "postage", "canada post"]),
            (.interestBank, ["bank fee", "service charge", "interest"]),
        ]
        return table.first { _, keys in keys.contains { words.contains($0) } }?.0
    }
}

/// One rent or other charge, by when it was earned (accrual, T4036).
struct IncomeEntry: Identifiable, Hashable, Sendable {
    enum Line: String, Sendable {
        /// 8141 Gross rents.
        case rent = "8141"
        /// 8230 Other income: parking, utilities, NSF fees.
        case other = "8230"
    }

    let id: String
    let propertyID: String?
    let propertyName: String
    let earnedOn: Date
    let line: Line
    let amount: Decimal
    /// What of it has come in.
    let collected: Decimal
    let label: String
}

/// What the expense form collects.
struct ExpenseDraft: Equatable, Sendable {
    var id: String?
    var propertyID: String?
    var category: ExpenseCategory = .repairs
    var vendor = ""
    var description = ""
    var amount: Decimal = 0
    var salesTax: Decimal?
    var spentOn = Date.now
    var receipt: Data?
    var receiptPath: String?
    var source: Domain.Expense.Source = .manual

    init() {}

    init(_ expense: Domain.Expense) {
        id = expense.id.description
        propertyID = expense.propertyID?.description
        category = expense.category
        vendor = expense.vendor ?? ""
        description = expense.description ?? ""
        amount = expense.amount
        salesTax = expense.salesTax
        spentOn = expense.spentOn
        receiptPath = expense.receiptPath
        source = expense.source
    }

    var problem: String? {
        if amount <= 0 { return "Add the amount." }
        if let tax = salesTax, tax >= amount { return "The tax is part of the total, so it's smaller than it." }
        if spentOn > Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now { return "That date is in the future." }
        return nil
    }
}
