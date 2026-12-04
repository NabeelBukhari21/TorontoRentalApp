//
//  RepairTroubleshooter.swift
//  RentalApp (Purrperty)
//
//  Maintenance — "Try this first", before a tenant's request is sent.
//
//  Built on the Home Guide answerer, so it follows the same rules:
//  1. Emergencies are never held back: fire, gas, flooding, no heat, or a
//     request marked urgent goes straight to the landlord.
//  2. The building's own Home Guide (the breaker panel, the water shut-off,
//     how the dishwasher resets) answers first, on the phone.
//  3. On the live backend, Purr (AI) can answer from the guide, citing it.
//  4. A few safe checks for the kind of problem, never anything risky
//     (no ladders, no opening panels, no chemicals).
//  The tenant can always send the request anyway. "That fixed it" sends
//  nothing; the question is still recorded so the landlord can see what
//  tenants ask.
//

import Foundation

/// What Purr suggests before the request goes out.
struct RepairTroubleshooting: Sendable, Equatable, Identifiable {
    var id = UUID()
    /// From the Home Guide (or Purr's answer from it).
    var guideEntry: Domain.HomeGuideEntry?
    var purrText: String?
    /// Safe things to check for this kind of problem.
    var safeChecks: [String]

    var isEmpty: Bool { guideEntry == nil && purrText == nil && safeChecks.isEmpty }
}

enum RepairSafeChecks {

    /// Only checks anyone can do safely in a rental home.
    static func checks(for category: TicketCategory, text: String) -> [String] {
        let lower = text.lowercased()
        switch category {
        case .electrical:
            return ["Look at the breaker panel: a tripped breaker sits in the middle. Push it fully off, then on, once.",
                    "In a kitchen or bathroom, press RESET on the outlet with two buttons (a GFCI)."]
        case .plumbing:
            if lower.contains("toilet") {
                return ["If it keeps running, jiggle the handle and lift the lid to check the chain hasn't slipped off the flapper.",
                        "If it's overflowing, turn the valve behind the toilet clockwise to stop the water."]
            }
            if lower.contains("drain") || lower.contains("clog") || lower.contains("sink") {
                return ["Try a plunger. Please don't use chemical drain cleaners: they can hurt you and the pipes."]
            }
            return ["If water is leaking, turn the valve under the sink or behind the toilet clockwise to stop it, and put a towel down."]
        case .hvac:
            return ["Check the thermostat: set to Heat (or Cool), a few degrees past the room, with fresh batteries if it has them.",
                    "Make sure vents and radiators aren't blocked by furniture."]
        case .appliance:
            return ["Check it's plugged in and its breaker hasn't tripped.",
                    "Turn it off for a minute, then on again. Many appliances clear an error that way."]
        case .general:
            return []
        }
    }
}

@MainActor
final class RepairTroubleshooter {

    private let guide: HomeGuideRepositoryProtocol
    private let answerer: HomeGuideAnswerer

    init(guide: HomeGuideRepositoryProtocol, remote: HomeGuideRemoteAnswering?) {
        self.guide = guide
        answerer = HomeGuideAnswerer(repository: guide, remote: remote)
    }

    /// Nil means "send it now": it's urgent, or there's nothing worth trying.
    func suggestions(for draft: MaintenanceRequestDraft) async -> RepairTroubleshooting? {
        let question = [draft.title, draft.details].joined(separator: ". ")
        if draft.priority == .urgent || HomeGuideMatcher.isUrgent(question) { return nil }

        var result = RepairTroubleshooting(safeChecks: RepairSafeChecks.checks(for: draft.category, text: question))
        if let propertyID = draft.propertyID, let unitID = draft.unitID,
           let homeGuide = try? await guide.guide(propertyID: propertyID, unitID: unitID) {
            let answer = await answerer.answer(question, unitID: unitID, in: homeGuide)
            switch answer.kind {
            case .urgent:
                return nil
            case .fromGuide, .fromPurr:
                result.guideEntry = answer.entry
                result.purrText = answer.text
            case .notFound:
                break
            }
        }
        return result.isEmpty ? nil : result
    }
}
