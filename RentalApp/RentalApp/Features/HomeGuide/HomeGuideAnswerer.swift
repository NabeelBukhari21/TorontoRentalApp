//
//  HomeGuideAnswerer.swift
//  RentalApp (Purrperty)
//
//  Home Guide — How Purr answers a tenant's question.
//
//  1. Emergencies first. A question about fire, gas, flooding or no heat
//     is never "looked up": Purr says call 911 or the emergency line, and
//     shows the guide's emergency entry if there is one.
//  2. The guide, on the phone. A keyword match over the entries the tenant
//     can already see (private ones included, since they're theirs). Fast,
//     offline, and nothing leaves the device.
//  3. The server, only on the live backend: an AI answer built from the
//     guide's non-private entries, which must cite one of them.
//  4. Otherwise Purr says so plainly, and the question reaches the
//     landlord, who can add the answer to the guide.
//
//  Every question is recorded (answered or forwarded) so the landlord
//  learns what the guide is missing.
//

import Foundation

/// What Purr says back.
struct HomeGuideAnswer: Sendable, Equatable {

    enum Kind: Sendable, Equatable {
        /// Found in the guide on the phone.
        case fromGuide
        /// Written by Purr (AI) from the guide, citing an entry.
        case fromPurr
        /// Sounds like an emergency: call first.
        case urgent
        /// Not in the guide; the landlord has been told.
        case notFound
    }

    let kind: Kind
    /// The entry that answers it (or the emergency entry, when urgent).
    let entry: Domain.HomeGuideEntry?
    /// Purr's own words, when the AI answered.
    let text: String?
}

// MARK: - Matcher

/// Keyword matching over guide entries. Deterministic, so the same question
/// always gets the same answer.
enum HomeGuideMatcher {

    private typealias Section = Domain.HomeGuideEntry.Section

    /// Words that point at a section. Multi-word phrases match as phrases.
    private static let sectionWords: [Section: [String]] = [
        .internet: ["wifi", "wi-fi", "wi fi", "internet", "network", "password", "router", "modem", "online"],
        .garbage: ["garbage", "trash", "recycling", "recycle", "compost", "green bin", "blue bin", "bins", "bin",
                   "pickup", "collection", "waste", "rubbish"],
        .parking: ["parking", "park", "car", "garage", "visitor", "spot", "driveway"],
        .appliances: ["dishwasher", "washer", "dryer", "laundry", "fridge", "freezer", "stove", "oven",
                      "microwave", "appliance", "air conditioner", "ac", "hood fan"],
        .utilities: ["hydro", "electricity", "electric", "gas bill", "water", "heat", "heating", "thermostat",
                     "utility", "utilities", "bill", "bills", "internet bill"],
        .rules: ["rule", "rules", "quiet", "noise", "smoking", "smoke", "pet", "pets", "bbq", "barbecue",
                 "guest", "guests", "door code", "code", "buzzer", "fob", "key fob", "allowed"],
        .emergency: ["emergency", "shut off", "shutoff", "shut-off", "valve", "breaker", "fuse"],
        .contacts: ["call", "contact", "phone", "number", "superintendent", "super", "manager", "landlord",
                    "who do i", "who should"],
        .moveOut: ["move out", "moving out", "move-out", "notice", "keys back", "last month"],
        .welcome: ["welcome", "move in", "moving in", "first day"],
    ]

    /// Phrases that mean "act now", never "look it up".
    private static let urgentPhrases = [
        "fire", "smoke alarm", "gas smell", "smell gas", "smells like gas", "carbon monoxide", "co alarm",
        "flood", "flooding", "burst", "sewage", "no heat", "no water", "sparks", "electrical fire",
        "break-in", "break in", "broken into", "someone hurt", "injured",
    ]

    private static let stopwords: Set<String> = [
        "the", "and", "for", "what", "where", "when", "how", "can", "does", "is", "are", "my", "our", "your",
        "you", "with", "about", "there", "this", "that", "have", "has", "do", "i", "a", "an", "to", "of",
        "in", "on", "it", "be", "me", "we", "any", "get", "put", "use", "out", "day",
    ]

    static func isUrgent(_ question: String) -> Bool {
        let q = normalized(question)
        return urgentPhrases.contains { contains(phrase: $0, in: q) }
    }

    /// The best entry for the question, if one is a confident match.
    static func best(for question: String, in entries: [Domain.HomeGuideEntry]) -> Domain.HomeGuideEntry? {
        let q = normalized(question)
        let words = Set(q.split(separator: " ").map(String.init)).subtracting(stopwords).filter { $0.count >= 3 }
        let sectionsAsked = Set(sectionWords.compactMap { section, phrases in
            phrases.contains { contains(phrase: $0, in: q) } ? section : nil
        })

        let scored = entries.map { entry -> (entry: Domain.HomeGuideEntry, score: Int) in
            var score = sectionsAsked.contains(entry.section) ? 4 : 0
            let title = Set(normalized(entry.title).split(separator: " ").map(String.init))
            let body = Set(normalized(entry.body).split(separator: " ").map(String.init))
            score += words.intersection(title).count * 3
            score += min(words.intersection(body).count, 3)
            return (entry, score)
        }
        guard let top = scored.max(by: { ($0.score, $1.entry.isShared ? 1 : 0) < ($1.score, $0.entry.isShared ? 1 : 0) }),
              top.score >= 4
        else { return nil }
        return top.entry
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
            .map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : " " }
            .reduce(into: "") { $0.append($1) }
            .split(separator: " ")
            .joined(separator: " ")
    }

    private static func contains(phrase: String, in text: String) -> Bool {
        (" " + text + " ").contains(" " + phrase + " ")
    }
}

// MARK: - Answerer

@MainActor
final class HomeGuideAnswerer {

    private let repository: HomeGuideRepositoryProtocol
    private let remote: HomeGuideRemoteAnswering?

    init(repository: HomeGuideRepositoryProtocol, remote: HomeGuideRemoteAnswering?) {
        self.repository = repository
        self.remote = remote
    }

    func answer(_ question: String, unitID: String, in guide: HomeGuide) async -> HomeGuideAnswer {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)

        if HomeGuideMatcher.isUrgent(question) {
            let emergency = guide.entries.first { $0.section == .emergency }
            await record(question, unitID: unitID, entry: emergency)
            return HomeGuideAnswer(kind: .urgent, entry: emergency, text: nil)
        }

        if let entry = HomeGuideMatcher.best(for: question, in: guide.entries) {
            await record(question, unitID: unitID, entry: entry)
            return HomeGuideAnswer(kind: .fromGuide, entry: entry, text: nil)
        }

        if let remote {
            // The server records the question itself, answered or not.
            if let reply = try? await remote.answer(question, unitID: unitID) {
                if reply.found, let text = reply.answer, let id = reply.entryID, let entry = guide.entry(id: id) {
                    return HomeGuideAnswer(kind: .fromPurr, entry: entry, text: text)
                }
                return HomeGuideAnswer(kind: .notFound, entry: nil, text: nil)
            }
        }

        await record(question, unitID: unitID, entry: nil)
        return HomeGuideAnswer(kind: .notFound, entry: nil, text: nil)
    }

    private func record(_ question: String, unitID: String, entry: Domain.HomeGuideEntry?) async {
        // A lost record mustn't cost the tenant their answer.
        try? await repository.ask(question, unitID: unitID, answeredBy: entry?.id.description)
    }
}
