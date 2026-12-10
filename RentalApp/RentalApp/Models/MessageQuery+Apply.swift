//
//  MessageQuery+Apply.swift
//  RentalApp (Purrperty)
//
//  Models — The inbox's search and filters, shared by the demo and
//  Supabase repositories.
//

import Foundation

extension MessageQuery {

    func apply(to source: [Conversation]) -> [Conversation] {
        let query = self
        var result = source

        if let term = query.searchTerm {
            result = result.filter { $0.name.matches(term) || $0.context.matches(term) || $0.lastMessage.matches(term) }
        }
        if let role = query.filter.role {
            result = result.filter { $0.role == role }
        }
        if query.filter.unreadOnly {
            result = result.filter { $0.unreadCount > 0 }
        }

        // Pinned first; otherwise keep the incoming (most recent) order.
        return result.filter(\.isPinned) + result.filter { !$0.isPinned }
    }
}
