//
//  MaintenanceQuery+Apply.swift
//  RentalApp (Purrperty)
//
//  Models — The maintenance list's search, filter and sort, shared by the
//  demo and Supabase repositories.
//

import Foundation

extension MaintenanceQuery {

    /// Search, filter and sort, the same for every repository. Source order
    /// is newest first.
    func apply(to source: [MaintenanceTicket]) -> [MaintenanceTicket] {
        let query = self
        var result = source

        if let term = query.searchTerm {
            result = result.filter {
                $0.title.matches(term) || $0.propertyName.matches(term)
                    || $0.unitName.matches(term) || $0.tenantName.matches(term)
            }
        }

        if let priority = query.filter.priority {
            result = result.filter { $0.priority == priority }
        }
        if let status = query.filter.status {
            result = result.filter { $0.status == status }
        }
        if let unitID = query.filter.unitID {
            result = result.filter { $0.unitID == unitID }
        }
        if let vendorID = query.filter.vendorID {
            result = result.filter { $0.vendor?.id == vendorID }
        }

        let ascending = query.sort.direction.isAscending
        switch query.sort.field {
        case .priority:
            result.sort {
                $0.status.rawValue != $1.status.rawValue
                    ? $0.status.rawValue < $1.status.rawValue
                    : $0.priority < $1.priority
            }
        case .createdAt:
            // Source order is already newest-first, so only ascending
            // (oldest first) needs reversing.
            if ascending { result.reverse() }
        case .property:
            result.sort { ascending ? $0.propertyName < $1.propertyName : $0.propertyName > $1.propertyName }
        }

        return result
    }
}
