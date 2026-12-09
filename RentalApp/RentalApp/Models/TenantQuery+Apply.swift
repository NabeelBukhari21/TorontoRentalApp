//
//  TenantQuery+Apply.swift
//  RentalApp (Purrperty)
//
//  Models — The Tenants list's search, filter and sort, shared by the demo
//  and Supabase repositories.
//

import Foundation

extension TenantQuery {

    /// Search, filter and sort, the same for every repository.
    func apply(to source: [Tenant]) -> [Tenant] {
        let query = self
        var result = source

        if let term = query.searchTerm {
            result = result.filter {
                $0.name.matches(term) || $0.propertyName.matches(term) || $0.unitName.matches(term)
            }
        }

        switch query.filter {
        case .all: break
        case .active: result = result.filter { $0.status == .active }
        case .notice: result = result.filter { $0.status == .notice }
        case .overdue: result = result.filter { $0.status == .overdue }
        case .premium: result = result.filter(\.isPremium)
        }

        let ascending = query.sort.direction.isAscending
        switch query.sort.field {
        case .name:
            result.sort { ascending ? $0.name < $1.name : $0.name > $1.name }
        case .rent:
            result.sort { ascending ? $0.rent < $1.rent : $0.rent > $1.rent }
        case .leaseProgress:
            result.sort { ascending ? $0.leaseProgress < $1.leaseProgress : $0.leaseProgress > $1.leaseProgress }
        }

        return result
    }
}
