//
//  Team.swift
//  RentalApp (Purrperty)
//
//  Domain — The team: who's on it, what they can reach (every property or
//  some), seats by plan, and the activity log. Tables:
//  supabase/migrations/20261216000100_team.sql.
//

import Foundation

struct TeamMemberAccess: Identifiable, Hashable, Sendable {
    /// The user's id once they've joined; their email while invited.
    let id: String
    let name: String
    let email: String
    let role: Domain.User.Role
    let isInvited: Bool
    /// Empty means every property.
    var propertyIDs: [String]

    /// Owners and admins always reach everything.
    var canBeLimited: Bool { !isInvited && role != .owner && role != .admin }
}

struct SeatUsage: Hashable, Sendable {
    var used: Int
    var limit: Int
    var isPremium: Bool

    var isFull: Bool { used >= limit }
    static let freeLimit = 2
    static let premiumLimit = 10
}

struct ActivityEntry: Identifiable, Hashable, Sendable {
    let id: String
    let actor: String
    let verb: Domain.Activity.Verb
    let summary: String
    let at: Date

    var symbol: String {
        switch verb {
        case .created: "plus.circle"
        case .updated, .statusChanged: "pencil.circle"
        case .deleted: "trash.circle"
        case .assigned: "person.crop.circle.badge.checkmark"
        case .signed: "signature"
        case .paid: "dollarsign.circle"
        case .messaged: "bubble.left"
        case .uploaded: "arrow.up.doc"
        case .invited: "person.badge.plus"
        case .completed: "checkmark.circle"
        case .unknown: "circle"
        }
    }
}

extension Domain.User.Role {
    /// The roles an owner or admin can invite someone as.
    static let invitable: [Domain.User.Role] = [.admin, .propertyManager, .maintenanceCoordinator, .viewer]

    var title: String {
        switch self {
        case .owner: "Owner"
        case .admin: "Admin"
        case .propertyManager: "Property manager"
        case .maintenanceCoordinator: "Maintenance coordinator"
        case .viewer: "Viewer"
        default: "Member"
        }
    }

    var blurb: String {
        switch self {
        case .owner: "Everything, including billing"
        case .admin: "Everything, and manages the team"
        case .propertyManager: "Properties, tenants, rent and repairs"
        case .maintenanceCoordinator: "Repairs and vendors"
        case .viewer: "Can look, can't change"
        default: ""
        }
    }
}
