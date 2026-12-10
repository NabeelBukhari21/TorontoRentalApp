//
//  ChatCues.swift
//  RentalApp (Purrperty)
//
//  Messages — What a message sounds like, read from its words: urgent (so
//  it's drawn as a shout) or a repair (so Purr offers to start one). These
//  are Purr's guesses. They only change how a thread looks and what Purr
//  offers; nothing is saved or sent because of them.
//

import Foundation

/// A repair request drafted from a chat, for the new-request form.
struct RepairPrefill: Identifiable, Equatable, Sendable {
    var id: String { title + details }
    let title: String
    let details: String
    let category: TicketCategory
    let priority: TicketPriority
    /// Where the tenant lives, as the thread shows it ("Unit 402 · Beacon
    /// Place"), so the form can pick the property and unit.
    var place: String? = nil

    func at(_ place: String) -> RepairPrefill {
        var copy = self
        copy.place = place
        return copy
    }
}

enum ChatCues {

    /// Words that mean "come now".
    private static let urgentWords: Set<String> = [
        "urgent", "emergency", "asap", "worse", "flood", "flooding", "fire",
        "smoke", "gas", "sparks", "sparking", "burst",
    ]

    /// Trade by the words a tenant uses for it. Checked in order.
    private static let trades: [(words: Set<String>, title: String, category: TicketCategory)] = [
        (["leak", "leaking", "leaks", "drip", "drips", "dripping", "pooling", "flood", "flooding", "burst", "pipe", "sink", "toilet", "clogged", "drain"],
         "Leak or plumbing problem", .plumbing),
        (["outlet", "breaker", "power", "sparks", "sparking", "circuit", "lights", "wiring"],
         "Electrical problem", .electrical),
        (["heat", "heating", "furnace", "radiator", "cold", "thermostat"],
         "Heating or cooling problem", .hvac),
        (["fridge", "dishwasher", "stove", "oven", "washer", "dryer", "microwave"],
         "Appliance not working", .appliance),
        (["mice", "mouse", "rats", "roaches", "cockroaches", "bugs", "pests", "bedbugs"],
         "Pests", .general),
        (["broken", "broke", "crack", "cracked", "mould", "mold", "damage"],
         "Something's broken", .general),
    ]

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter }.map(String.init))
    }

    static func isUrgent(_ text: String) -> Bool {
        !words(text).isDisjoint(with: urgentWords)
    }

    /// A repair worth starting, when the newest message is from the tenant
    /// and the thread names a problem. The details quote the tenant.
    static func repair(in messages: [ChatMessage]) -> RepairPrefill? {
        guard let last = messages.last, !last.isMine else { return nil }
        let theirs = messages.filter { !$0.isMine && !$0.text.isEmpty }
        for message in theirs.reversed() {
            let said = words(message.text)
            guard let trade = trades.first(where: { !said.isDisjoint(with: $0.words) }) else { continue }
            // Quote only what describes the problem, not every message.
            let relevant = theirs.filter { m in
                let w = words(m.text)
                return isUrgent(m.text) || trades.contains { !w.isDisjoint(with: $0.words) }
            }
            let urgent = relevant.contains { isUrgent($0.text) }
            let details = relevant.map(\.text).joined(separator: "\n")
            return RepairPrefill(title: trade.title, details: details, category: trade.category,
                                 priority: urgent ? .urgent : .high)
        }
        return nil
    }
}
