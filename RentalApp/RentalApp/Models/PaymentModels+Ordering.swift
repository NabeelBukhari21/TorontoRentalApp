//
//  PaymentModels+Ordering.swift
//  RentalApp (Purrperty)
//
//  Models — Rent roll order and ledger balances, shared by the demo and
//  Supabase payment repositories so both screens read the same.
//

import Foundation

extension RentRollRow {
    /// Owing first, then by this month's status, then by name.
    static func needsAttentionFirst(_ lhs: RentRollRow, _ rhs: RentRollRow) -> Bool {
        if lhs.isOwing != rhs.isOwing { return lhs.isOwing }
        if lhs.status.urgency != rhs.status.urgency { return lhs.status.urgency < rhs.status.urgency }
        return lhs.tenantName < rhs.tenantName
    }
}

extension TenantLedger {

    /// Adds entries, orders the account by when each takes effect, and
    /// works out running balances. Newest first, as the ledger shows it.
    func settled(adding added: [LedgerEntry], oldestOwing: Date?) -> TenantLedger {
        var all = (entries + added).sorted(by: Self.inAccountOrder)
        var balance = 0
        for index in all.indices {
            balance += all[index].amount
            all[index].balanceAfter = balance
        }
        return TenantLedger(
            tenantID: tenantID,
            tenantName: tenantName,
            unitName: unitName,
            propertyName: propertyName,
            monthlyRent: monthlyRent,
            depositHeld: depositHeld,
            entries: all.reversed(),
            balance: balance,
            oldestUnpaidMonth: balance > 0 ? oldestOwing : nil,
            conversationID: conversationID
        )
    }

    /// When each entry takes effect; charges before payments on the same day.
    static func inAccountOrder(_ lhs: LedgerEntry, _ rhs: LedgerEntry) -> Bool {
        let left = lhs.appliedOn ?? lhs.date
        let right = rhs.appliedOn ?? rhs.date
        if left != right { return left < right }
        return !lhs.isPayment && rhs.isPayment
    }
}
