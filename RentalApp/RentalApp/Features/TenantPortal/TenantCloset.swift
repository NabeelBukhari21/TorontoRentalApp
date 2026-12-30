//
//  TenantCloset.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — What badges unlock: each one earns Purr a costume he
//  can wear on the tenant's Home. Worked out from the badges, so the only
//  thing kept (on this phone) is which one he has on.
//

import Foundation
import Observation

extension TenantRewards.Badge.ID {
    /// Purr's costume for this badge, by name.
    var costumeTitle: String {
        switch self {
        case .firstOnTime: "Party hat"
        case .threeInARow: "Headphones"
        case .halfYear: "Gym kit"
        case .fullYear: "Grad cap"
        case .twoYears: "Crown"
        case .earlyBird: "Stargazer"
        case .covered: "Umbrella"
        case .fixer: "Hard hat"
        case .signed: "Drum kit"
        case .settled: "Cozy bed"
        }
    }

    /// The rig's own costume.
    var costume: PurrMood {
        switch self {
        case .firstOnTime: .partyTime
        case .threeInARow: .vibing
        case .halfYear: .workout
        case .fullYear: .graduation
        case .twoYears: .royalWave
        case .earlyBird: .stargazing
        case .covered: .rainyDay
        case .fixer: .builder
        case .signed: .drumRoll
        case .settled: .cozyBed
        }
    }
}

@MainActor
@Observable
final class TenantCloset {

    private let defaults: UserDefaults
    private var tenantID = ""
    /// The badge whose costume Purr has on; nil is just Purr.
    private(set) var worn: TenantRewards.Badge.ID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var key: String { "tenant.closet.\(tenantID)" }

    func open(for tenantID: String) {
        guard tenantID != self.tenantID else { return }
        self.tenantID = tenantID
        worn = defaults.string(forKey: key).flatMap(TenantRewards.Badge.ID.init(rawValue:))
    }

    func wear(_ badge: TenantRewards.Badge.ID?) {
        worn = badge
        defaults.set(badge?.rawValue, forKey: key)
    }

    /// Badges earned since the last look, once each. The first look notes
    /// what's already there quietly.
    func newlyEarned(in rewards: TenantRewards) -> [TenantRewards.Badge] {
        guard !tenantID.isEmpty else { return [] }
        let seenKey = "tenant.badgesSeen.\(tenantID)"
        let seen = defaults.stringArray(forKey: seenKey)
        let earned = rewards.earned
        defaults.set(Array(Set(seen ?? []).union(earned.map(\.id.rawValue))), forKey: seenKey)
        guard let seen else { return [] }
        return earned.filter { !seen.contains($0.id.rawValue) }
    }
}
