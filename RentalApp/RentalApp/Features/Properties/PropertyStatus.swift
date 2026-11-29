//
//  PropertyStatus.swift
//  RentalApp (Purrperty)
//
//  Properties — A home's status sheet, the anime way: five stats out of
//  100 and a rank from them. Each stat is something the app records:
//
//    Rented   units with a tenant
//    On time  tenants whose rent isn't overdue
//    Fixes    how few repairs are open, urgent ones counting double
//    Leases   leases not ending in Ontario's 60-day notice window
//    Replies  conversations with nothing left unread
//

import Foundation

struct PropertyStatus: Equatable {

    struct Stat: Equatable, Identifiable {
        let name: String
        /// 0…1.
        let value: Double
        var id: String { name }
        var score: Int { Int((value * 100).rounded()) }
    }

    let stats: [Stat]

    init(property: Property, tenants: [PropertyTenantRow], conversations: [Conversation], now: Date = .now) {
        let rented = property.occupancyRate

        let onTime = tenants.isEmpty ? 1 : Double(tenants.count { $0.rentKind != .danger }) / Double(tenants.count)

        let load = Double(property.openRequests + property.urgentRequests)
        let fixes = max(0, 1 - load / Double(max(2, property.unitCount * 2)))

        let window = Calendar.current.date(byAdding: .day, value: SearchFilter.expiringWindowDays, to: now) ?? now
        let dated = tenants.compactMap(\.leaseEndsOn)
        let leases = dated.isEmpty ? 1 : Double(dated.count { $0 > window }) / Double(dated.count)

        let replies = conversations.isEmpty ? 1 : Double(conversations.count { $0.unreadCount == 0 }) / Double(conversations.count)

        stats = [
            Stat(name: "Rented", value: rented),
            Stat(name: "On time", value: onTime),
            Stat(name: "Fixes", value: fixes),
            Stat(name: "Leases", value: leases),
            Stat(name: "Replies", value: replies),
        ]
    }

    var average: Double { stats.map(\.value).reduce(0, +) / Double(max(1, stats.count)) }

    /// S, A, B, C or D.
    var rank: String {
        switch average {
        case 0.9...: "S"
        case 0.8..<0.9: "A"
        case 0.65..<0.8: "B"
        case 0.5..<0.65: "C"
        default: "D"
        }
    }

    /// The weakest stat, when one is worth pointing at.
    var weakest: Stat? {
        guard let low = stats.min(by: { $0.value < $1.value }), low.value < 0.8 else { return nil }
        return low
    }
}
