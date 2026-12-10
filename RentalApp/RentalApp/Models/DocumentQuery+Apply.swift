//
//  DocumentQuery+Apply.swift
//  RentalApp (Purrperty)
//
//  Models — The document library's filters, shared by the demo and
//  Supabase repositories.
//

import Foundation

extension DocumentQuery {

    func apply(to source: [DocFile]) -> [DocFile] {
        let query = self
        var result = source

        if let folderID = query.filter.folderID {
            result = result.filter { $0.folderID == folderID }
        }
        if let type = query.filter.type {
            result = result.filter { $0.type == type }
        }
        if !query.filter.tags.isEmpty {
            result = result.filter { !query.filter.tags.isDisjoint(with: $0.tags) }
        }
        if let term = query.searchTerm {
            result = result.filter {
                $0.name.matches(term) || $0.tags.contains { $0.matches(term) }
            }
        }

        if query.sort.field == .name {
            let ascending = query.sort.direction.isAscending
            result.sort { ascending ? $0.name < $1.name : $0.name > $1.name }
        }

        return result
    }
}
