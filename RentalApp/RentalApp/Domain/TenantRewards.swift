//
//  TenantRewards.swift
//  RentalApp (Purrperty)
//
//  Domain — Tenant rewards: badges for paying rent on time and for looking
//  after the home, worked out from the tenant's own records, so they're
//  the same on any backend and nothing new is stored. Just for fun: there are no partner
//  perks, so Purr never promises any.
//

import Foundation

struct TenantRewards: Equatable, Sendable {

    struct Badge: Identifiable, Equatable, Sendable {
        enum ID: String, CaseIterable, Sendable {
            case firstOnTime, threeInARow, halfYear, fullYear, twoYears, earlyBird, covered, fixer, signed, settled
        }
        let id: ID
        let title: String
        let detail: String
        let symbol: String
        /// When it was earned; nil while still to earn.
        let earnedOn: Date?
        /// 0...1 toward earning it.
        let progress: Double
        /// False when `earnedOn` only means "has it", with no real date.
        var isDated = true

        var isEarned: Bool { earnedOn != nil }
    }

    /// On-time months in a row, ending with the latest settled month.
    let currentStreak: Int
    let longestStreak: Int
    let onTimeMonths: Int
    let badges: [Badge]

    /// The next streak milestone, with how far along.
    var nextMilestone: (target: Int, title: String)? {
        TenantRewardsCalculator.streakMilestones.first { $0.months > currentStreak }.map { ($0.months, $0.title) }
    }

    var earned: [Badge] { badges.filter(\.isEarned) }

    static let none = TenantRewards(currentStreak: 0, longestStreak: 0, onTimeMonths: 0, badges: [])
}

/// What the tenant has done besides paying rent.
struct TenantDeeds: Equatable, Sendable {
    var insuranceCovered = false
    var repairsFixed = 0
    var documentsSigned = 0
    var movedIn: Date?
}

enum TenantRewardsCalculator {

    static let streakMilestones: [(months: Int, id: TenantRewards.Badge.ID, title: String, detail: String, symbol: String)] = [
        (1, .firstOnTime, "First on time", "Paid a month's rent in full by the due date.", "star.fill"),
        (3, .threeInARow, "Three in a row", "Three months on time in a row.", "flame.fill"),
        (6, .halfYear, "Half-year hero", "Six months on time in a row.", "medal.fill"),
        (12, .fullYear, "A whole year", "Twelve months on time in a row.", "trophy.fill"),
        (24, .twoYears, "Two-year legend", "Twenty-four months on time in a row.", "crown.fill"),
    ]

    /// Months paid at least this many days early count toward Early bird.
    static let earlyDays = 3
    static let earlyBirdMonths = 3

    /// Works out the rewards. A month counts once it's settled: its due
    /// date has passed, or it's already paid in full. A month is on time
    /// when everything charged up to it was paid by its due date.
    static func rewards(from ledger: TenantLedger, deeds: TenantDeeds = TenantDeeds(),
                        today: Date = .now, calendar: Calendar = .current) -> TenantRewards {
        let charges = ledger.entries
            .filter { if case .rentCharge = $0.kind { return true } else { return false } }
            .sorted { $0.date < $1.date }
        let money = ledger.entries.sorted { $0.date < $1.date }

        func paid(by day: Date) -> Int {
            money.reduce(0) { total, entry in
                switch entry.kind {
                case .payment where entry.date <= day: return total - entry.amount
                case .returned where entry.date <= day: return total - entry.amount
                default: return total
                }
            }
        }
        func charged(through charge: LedgerEntry) -> Int {
            money.reduce(0) { total, entry in
                switch entry.kind {
                case .rentCharge, .feeCharge:
                    return entry.date <= charge.date ? total + entry.amount : total
                default: return total
                }
            }
        }

        let startOfToday = calendar.startOfDay(for: today)
        var months: [(due: Date, onTime: Bool, early: Bool)] = []
        for charge in charges {
            let dueEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: charge.date)) ?? charge.date
            let owedThrough = charged(through: charge)
            let onTime = paid(by: dueEnd.addingTimeInterval(-1)) >= owedThrough
            let settled = dueEnd <= startOfToday || onTime
            guard settled else { continue }
            let earlyCutoff = calendar.date(byAdding: .day, value: -earlyDays, to: dueEnd) ?? dueEnd
            months.append((charge.date, onTime, onTime && paid(by: earlyCutoff.addingTimeInterval(-1)) >= owedThrough))
        }

        var current = 0, longest = 0, run = 0
        var reached: [Int: Date] = [:]
        var earlyCount = 0, earlyDate: Date?
        for month in months {
            if month.onTime {
                run += 1
                longest = max(longest, run)
                for milestone in streakMilestones where run == milestone.months && reached[milestone.months] == nil {
                    reached[milestone.months] = month.due
                }
            } else {
                run = 0
            }
            if month.early {
                earlyCount += 1
                if earlyCount == earlyBirdMonths { earlyDate = month.due }
            }
        }
        current = run

        var badges = streakMilestones.map { milestone in
            TenantRewards.Badge(id: milestone.id, title: milestone.title, detail: milestone.detail, symbol: milestone.symbol,
                                earnedOn: reached[milestone.months],
                                progress: min(1, Double(max(current, reached[milestone.months] == nil ? current : milestone.months)) / Double(milestone.months)))
        }
        badges.append(.init(id: .earlyBird, title: "Early bird",
                            detail: "Paid \(earlyDays) or more days early, \(earlyBirdMonths) times.", symbol: "sunrise.fill",
                            earnedOn: earlyDate, progress: min(1, Double(earlyCount) / Double(earlyBirdMonths))))
        func deed(_ id: TenantRewards.Badge.ID, _ title: String, _ detail: String, _ symbol: String, done: Bool) {
            badges.append(.init(id: id, title: title, detail: detail, symbol: symbol,
                                earnedOn: done ? today : nil, progress: done ? 1 : 0, isDated: false))
        }
        deed(.covered, "Covered", "Tenant insurance on file.", "checkmark.shield.fill", done: deeds.insuranceCovered)
        deed(.fixer, "Good eye", "Reported a repair that got fixed.", "wrench.adjustable.fill", done: deeds.repairsFixed > 0)
        deed(.signed, "Signed, sealed", "Signed a document in the app.", "signature", done: deeds.documentsSigned > 0)
        if let movedIn = deeds.movedIn, let anniversary = calendar.date(byAdding: .year, value: 1, to: movedIn) {
            let days = max(0, calendar.dateComponents([.day], from: movedIn, to: today).day ?? 0)
            badges.append(.init(id: .settled, title: "Home sweet home", detail: "A year in your home.", symbol: "house.fill",
                                earnedOn: anniversary <= today ? anniversary : nil, progress: min(1, Double(days) / 365)))
        }
        return TenantRewards(currentStreak: current, longestStreak: longest,
                             onTimeMonths: months.filter(\.onTime).count, badges: badges)
    }
}
