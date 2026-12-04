//
//  ProAccountingMath.swift
//  RentalApp (Purrperty)
//
//  Accounting — The sums behind capital cost allowance and loans. Pure
//  functions, so each rule is in one place:
//
//  CCA (CRA T4036 chapter 4; "Classes of depreciable property";
//  "Accelerated investment incentive"):
//   • Each year: the class rate times the undepreciated capital cost (UCC).
//   • The year it becomes available for use: half the normal amount (the
//     half-year rule), unless it's an accelerated investment incentive
//     property: acquired after November 20, 2018 and available for use
//     before 2028. Then the first year is three times the normal first-year
//     amount if available before 2024, two times from 2024 to 2027.
//   • CCA can't create or increase a rental loss, and claiming it is
//     optional, up to the maximum.
//  These are estimates of the maximum: an accountant confirms the claim.
//
//  Loans: a fixed-rate Canadian mortgage compounds semi-annually (Interest
//  Act); others monthly. Only interest is deductible (T776 line 8710).
//

import Foundation

// MARK: - CCA

struct CCAYear: Hashable, Sendable, Identifiable {
    let year: Int
    let openingUCC: Decimal
    /// The most that can be claimed this year.
    let maxCCA: Decimal
    let closingUCC: Decimal
    /// Which rule set the first-year amount, when it's the first year.
    let firstYearRule: FirstYearRule?
    var id: Int { year }

    enum FirstYearRule: Hashable, Sendable {
        case halfYear, enhancedTriple, enhancedDouble, fullYear, fromLastReturn
        var explanation: String {
            switch self {
            case .halfYear: "First year: half the normal amount (the half-year rule)."
            case .enhancedTriple: "First year: three times the normal amount (accelerated investment incentive, available before 2024)."
            case .enhancedDouble: "First year: twice the normal amount (accelerated investment incentive, available 2024 to 2027)."
            case .fullYear: "First year: the full rate (this class isn't subject to the half-year rule)."
            case .fromLastReturn: "Started from the UCC on your last return."
            }
        }
    }
}

enum CCASchedule {

    /// November 20, 2018: the accelerated investment incentive covers
    /// property acquired after this day and available for use before 2028.
    static let incentiveStart = DateComponents(calendar: .init(identifier: .gregorian), year: 2018, month: 11, day: 20).date!

    /// Year by year, up to and including `through`, assuming the maximum was
    /// claimed each earlier year. Empty before the asset is in use, and from
    /// the year it was sold (recapture or a terminal loss is for an
    /// accountant to work out).
    static func years(for asset: Domain.CapitalAsset, through: Int, calendar: Calendar = .current) -> [CCAYear] {
        let rate = asset.rate
        guard rate > 0 else { return [] }
        let availableYear = calendar.component(.year, from: asset.availableOn)
        let soldYear = asset.disposedOn.map { calendar.component(.year, from: $0) }
        let startYear = asset.openingYear ?? availableYear
        var ucc = asset.openingUCC ?? asset.capitalCost
        var years: [CCAYear] = []
        for year in startYear...max(startYear, through) where year <= through {
            if let soldYear, year >= soldYear { break }
            var rule: CCAYear.FirstYearRule?
            var cca: Decimal
            if year == startYear, asset.openingUCC != nil {
                rule = .fromLastReturn
                cca = ucc * rate
            } else if year == availableYear {
                (cca, rule) = firstYear(asset, rate: rate, availableYear: availableYear)
            } else {
                cca = ucc * rate
            }
            cca = min(cca, ucc).rounded(2)
            years.append(CCAYear(year: year, openingUCC: ucc.rounded(2), maxCCA: cca, closingUCC: (ucc - cca).rounded(2), firstYearRule: rule))
            ucc -= cca
        }
        return years
    }

    static func firstYear(_ asset: Domain.CapitalAsset, rate: Decimal, availableYear: Int) -> (Decimal, CCAYear.FirstYearRule) {
        let cost = asset.capitalCost
        guard asset.ccaClass.halfYearApplies else { return (cost * rate, .fullYear) }
        let normalFirstYear = cost * rate / 2
        let incentive = asset.acquiredOn > incentiveStart && availableYear < 2028
        guard incentive else { return (normalFirstYear, .halfYear) }
        return availableYear < 2024 ? (normalFirstYear * 3, .enhancedTriple) : (normalFirstYear * 2, .enhancedDouble)
    }
}

/// The year's CCA across assets, with the rental-loss limit.
struct CCASummary: Hashable, Sendable {
    let year: Int
    let lines: [(asset: Domain.CapitalAsset, year: CCAYear)]
    /// Net rental income before CCA, all the homes in scope together.
    let netBeforeCCA: Decimal

    init(year: Int, assets: [Domain.CapitalAsset], netBeforeCCA: Decimal) {
        self.year = year
        self.netBeforeCCA = netBeforeCCA
        lines = assets.compactMap { asset in
            CCASchedule.years(for: asset, through: year).last.flatMap { $0.year == year ? (asset, $0) : nil }
        }
    }

    var maximum: Decimal { lines.reduce(0) { $0 + $1.year.maxCCA } }
    /// CCA can't create or increase a rental loss (T4036).
    var allowed: Decimal { max(0, min(maximum, netBeforeCCA)) }
    var isLimitedByLoss: Bool { allowed < maximum }

    static func == (lhs: CCASummary, rhs: CCASummary) -> Bool {
        lhs.year == rhs.year && lhs.maximum == rhs.maximum && lhs.netBeforeCCA == rhs.netBeforeCCA
    }
    func hash(into hasher: inout Hasher) { hasher.combine(year); hasher.combine(maximum) }
}

// MARK: - Loans

struct LoanYear: Hashable, Sendable, Identifiable {
    let year: Int
    let interest: Decimal
    let principal: Decimal
    let closingBalance: Decimal
    var id: Int { year }
}

enum LoanSchedule {

    /// The rate for one payment period, from the yearly rate and how it
    /// compounds.
    static func periodicRate(_ loan: Domain.Loan) -> Double {
        let annual = NSDecimalNumber(decimal: loan.annualRate).doubleValue
        let compoundsPerYear: Double = loan.compounding == .semiAnnual ? 2 : 12
        return pow(1 + annual / compoundsPerYear, compoundsPerYear / Double(loan.frequency.perYear)) - 1
    }

    /// The regular payment: as entered, or the amortized one.
    static func payment(_ loan: Domain.Loan) -> Decimal {
        if let payment = loan.payment { return payment }
        let principal = NSDecimalNumber(decimal: loan.principal).doubleValue
        let rate = periodicRate(loan)
        let count = Double(loan.amortizationMonths) / 12 * Double(loan.frequency.perYear)
        let value = rate == 0 ? principal / count : principal * rate / (1 - pow(1 + rate, -count))
        return Decimal(value).rounded(2)
    }

    /// One payment: when, and how it splits.
    struct Payment: Sendable {
        let date: Date
        let interest: Double
        let principal: Double
        let balance: Double
    }

    /// Every payment up to the end of `through`.
    static func payments(for loan: Domain.Loan, through: Int, calendar: Calendar = .current) -> [Payment] {
        let rate = periodicRate(loan)
        let pay = NSDecimalNumber(decimal: payment(loan)).doubleValue
        var balance = NSDecimalNumber(decimal: loan.principal).doubleValue
        var out: [Payment] = []
        var index = 1
        while balance > 0.005, index <= 52 * 60 {
            let date = paymentDate(loan, index: index, calendar: calendar)
            if calendar.component(.year, from: date) > through { break }
            let interest = balance * rate
            let principal = min(max(pay - interest, 0), balance)
            balance -= principal
            out.append(Payment(date: date, interest: interest, principal: principal, balance: balance))
            if pay <= interest { break }   // a payment that doesn't cover the interest never ends
            index += 1
        }
        return out
    }

    /// Interest and principal by calendar year, through `through`.
    static func years(for loan: Domain.Loan, through: Int, calendar: Calendar = .current) -> [LoanYear] {
        let grouped = Dictionary(grouping: payments(for: loan, through: through, calendar: calendar)) {
            calendar.component(.year, from: $0.date)
        }
        return grouped.keys.sorted().map { year in
            let rows = grouped[year]!
            return LoanYear(year: year, interest: Decimal(rows.reduce(0) { $0 + $1.interest }).rounded(2),
                            principal: Decimal(rows.reduce(0) { $0 + $1.principal }).rounded(2),
                            closingBalance: Decimal(rows.last?.balance ?? 0).rounded(2))
        }
    }

    /// The deductible interest in each month (1-12) of `year`.
    static func deductibleInterestByMonth(_ loan: Domain.Loan, year: Int, calendar: Calendar = .current) -> [Int: Decimal] {
        let rows = payments(for: loan, through: year, calendar: calendar).filter { calendar.component(.year, from: $0.date) == year }
        return Dictionary(grouping: rows) { calendar.component(.month, from: $0.date) }
            .mapValues { (Decimal($0.reduce(0) { $0 + $1.interest }) * loan.rentalShare).rounded(2) }
    }

    /// The deductible interest in `year`: the rental share of it.
    static func deductibleInterest(_ loan: Domain.Loan, year: Int) -> Decimal {
        deductibleInterestByMonth(loan, year: year).values.reduce(0, +)
    }

    private static func paymentDate(_ loan: Domain.Loan, index: Int, calendar: Calendar) -> Date {
        switch loan.frequency {
        case .monthly, .unknown:
            calendar.date(byAdding: .month, value: index, to: loan.startsOn) ?? loan.startsOn
        case .semiMonthly:
            // Twice a month: the start day, then half a month later.
            calendar.date(byAdding: .day, value: index.isMultiple(of: 2) ? 0 : 15,
                          to: calendar.date(byAdding: .month, value: index / 2, to: loan.startsOn) ?? loan.startsOn) ?? loan.startsOn
        case .biweekly:
            calendar.date(byAdding: .day, value: 14 * index, to: loan.startsOn) ?? loan.startsOn
        case .weekly:
            calendar.date(byAdding: .day, value: 7 * index, to: loan.startsOn) ?? loan.startsOn
        }
    }
}
