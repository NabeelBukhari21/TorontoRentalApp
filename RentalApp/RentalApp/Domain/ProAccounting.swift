//
//  ProAccounting.swift
//  RentalApp (Purrperty)
//
//  Domain — Premium accounting: capital assets for capital cost allowance
//  (CCA), mortgages and loans, and bank feeds. Tables:
//  supabase/migrations/20261211000100_pro_accounting.sql.
//

import Foundation

extension Domain {

    // MARK: - Capital assets

    struct CapitalAsset: Record, OrganizationScoped, SoftDeletable {
        typealias Subject = CapitalAsset
        static let tableName = "capital_assets"

        let id: Identifier<CapitalAsset>
        let organizationID: Identifier<Organization>
        var propertyID: Identifier<Property>?
        var name: String
        var ccaClass: CCAClass
        /// Only for `.other`: the class's rate, e.g. 0.08.
        var customRate: Decimal?
        /// The building's or item's cost, fees included. Never the land.
        var capitalCost: Decimal
        var landCost: Decimal?
        var acquiredOn: Date
        var availableOn: Date
        /// From last year's return: UCC at the start of `openingYear`.
        var openingUCC: Decimal?
        var openingYear: Int?
        var disposedOn: Date?
        var proceeds: Decimal?
        var expenseID: String?
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        var rate: Decimal { ccaClass == .other ? (customRate ?? 0) : ccaClass.rate }

        enum CodingKeys: String, CodingKey {
            case id, name, proceeds
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case ccaClass = "cca_class"
            case customRate = "custom_rate"
            case capitalCost = "capital_cost"
            case landCost = "land_cost"
            case acquiredOn = "acquired_on"
            case availableOn = "available_on"
            case openingUCC = "opening_ucc"
            case openingYear = "opening_year"
            case disposedOn = "disposed_on"
            case expenseID = "expense_id"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }

    // MARK: - Loans

    struct Loan: Record, OrganizationScoped, SoftDeletable {
        typealias Subject = Loan
        static let tableName = "loans"

        let id: Identifier<Loan>
        let organizationID: Identifier<Organization>
        var propertyID: Identifier<Property>?
        var lender: String
        var principal: Decimal
        /// Yearly, as a fraction: 0.0479 is 4.79%.
        var annualRate: Decimal
        var compounding: Compounding
        var frequency: Frequency
        var amortizationMonths: Int
        var startsOn: Date
        /// Nil: worked out from the rate and amortization.
        var payment: Decimal?
        /// The part of the loan used for the rental.
        var rentalShare: Decimal
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        enum Compounding: String, FallbackDecodable, CaseIterable, Identifiable {
            case semiAnnual = "semi_annual"
            case monthly, unknown
            var id: String { rawValue }
            var title: String {
                switch self {
                case .semiAnnual: "Semi-annually (fixed-rate mortgages)"
                case .monthly: "Monthly (variable rates, lines of credit)"
                case .unknown: "Unknown"
                }
            }
        }

        enum Frequency: String, FallbackDecodable, CaseIterable, Identifiable {
            case monthly
            case semiMonthly = "semi_monthly"
            case biweekly, weekly, unknown
            var id: String { rawValue }
            var perYear: Int {
                switch self {
                case .monthly, .unknown: 12
                case .semiMonthly: 24
                case .biweekly: 26
                case .weekly: 52
                }
            }
            var title: String {
                switch self {
                case .monthly: "Monthly"
                case .semiMonthly: "Twice a month"
                case .biweekly: "Every two weeks"
                case .weekly: "Weekly"
                case .unknown: "Monthly"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, lender, principal, compounding, frequency, payment
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case annualRate = "annual_rate"
            case amortizationMonths = "amortization_months"
            case startsOn = "starts_on"
            case rentalShare = "rental_share"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }

    // MARK: - Bank feeds

    struct BankConnection: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "bank_connections"
        let id: Identifier<BankConnection>
        let organizationID: Identifier<Organization>
        var provider: String
        var institution: String?
        var status: Status
        var lastSyncedAt: Date?
        var lastError: String?
        let createdAt: Date

        enum Status: String, FallbackDecodable {
            case connected, syncing, error, disconnected, unknown
            var title: String {
                switch self {
                case .connected: "Connected"
                case .syncing: "Syncing…"
                case .error: "Needs attention"
                case .disconnected: "Disconnected"
                case .unknown: "Unknown"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, provider, institution, status
            case organizationID = "organization_id"
            case lastSyncedAt = "last_synced_at"
            case lastError = "last_error"
            case createdAt = "created_at"
        }
    }

    struct BankAccount: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "bank_accounts"
        let id: Identifier<BankAccount>
        let connectionID: Identifier<BankConnection>
        var title: String?
        var lastFour: String?
        var currency: String?
        var balance: Decimal?

        enum CodingKeys: String, CodingKey {
            case id, title, currency, balance
            case connectionID = "connection_id"
            case lastFour = "last_four"
        }
    }

    struct BankTransaction: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "bank_transactions"
        let id: Identifier<BankTransaction>
        let accountID: Identifier<BankAccount>
        var postedOn: Date
        var description: String
        var debit: Decimal?
        var credit: Decimal?
        var status: Status
        var expenseID: String?
        var ruleID: String?

        enum Status: String, FallbackDecodable {
            case new, expense, ignored, unknown
        }

        /// Money out is negative.
        var amount: Decimal { (credit ?? 0) - (debit ?? 0) }
        var isMoneyOut: Bool { (debit ?? 0) > 0 }

        enum CodingKeys: String, CodingKey {
            case id, description, debit, credit, status
            case accountID = "account_id"
            case postedOn = "posted_on"
            case expenseID = "expense_id"
            case ruleID = "rule_id"
        }
    }

    struct BankRule: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "bank_rules"
        let id: Identifier<BankRule>
        var matchText: String
        var action: BankTransaction.Status
        var category: ExpenseCategory?
        var propertyID: Identifier<Property>?
        var priority: Int

        func matches(_ transaction: BankTransaction) -> Bool {
            transaction.description.localizedCaseInsensitiveContains(matchText)
                && (action == .ignored || transaction.isMoneyOut)
        }

        enum CodingKeys: String, CodingKey {
            case id, action, category, priority
            case matchText = "match_text"
            case propertyID = "property_id"
        }
    }
}

/// CRA capital cost allowance classes a landlord usually needs. Rates from
/// CRA's "Classes of depreciable property" page; others go in `.other`
/// with the rate CRA gives for them.
enum CCAClass: String, Domain.FallbackDecodable, CaseIterable, Identifiable {
    case class1 = "1"
    case class3 = "3"
    case class6 = "6"
    case class8 = "8"
    case class10 = "10"
    case class10_1 = "10.1"
    case class12 = "12"
    case class50 = "50"
    case other
    case unknown

    var id: String { rawValue }
    static let pickable: [CCAClass] = [.class1, .class3, .class6, .class8, .class10, .class10_1, .class12, .class50, .other]

    var rate: Decimal {
        switch self {
        case .class1: 0.04
        case .class3: 0.05
        case .class6: 0.10
        case .class8: 0.20
        case .class10, .class10_1: 0.30
        case .class12: 1
        case .class50: 0.55
        case .other, .unknown: 0
        }
    }

    var title: String {
        switch self {
        case .other, .unknown: "Other class"
        default: "Class \(rawValue)"
        }
    }

    var hint: String {
        switch self {
        case .class1: "Most buildings bought after 1987."
        case .class3: "Most buildings bought before 1988."
        case .class6: "Some frame, log or metal buildings, e.g. bought before 1979."
        case .class8: "Furniture, appliances, equipment, tools of $500 or more."
        case .class10: "Vehicles and computer hardware."
        case .class10_1: "A passenger vehicle above CRA's cost limit; one per class."
        case .class12: "Small tools and items under $500."
        case .class50: "Computers and their software, bought after March 18, 2007."
        case .other, .unknown: "Any other class: enter the rate CRA gives for it."
        }
    }

    /// Most of Class 12 isn't subject to the half-year rule (T4036).
    var halfYearApplies: Bool { self != .class12 }
}
