//
//  ListingWriters.swift
//  RentalApp (Purrperty)
//
//  Listings — Two ways to write a listing's words:
//
//  • TemplateListingWriter: built from the facts, the same every time,
//    offline. The demo uses it, and the AI writer falls back to it.
//  • AIListingWriter (Premium): a listing description task through the
//    ai-complete Edge Function. Told the Human Rights Code rules, given
//    only the unit's own facts, and its output is checked again on the
//    phone before anyone sees it (FairHousingChecker).
//

import Foundation

// MARK: - Template

@MainActor
final class TemplateListingWriter: ListingWriting {

    var usesAI: Bool { false }

    func write(_ facts: ListingFacts) async throws -> ListingCopy {
        ListingCopy(title: Self.title(facts), description: Self.description(facts))
    }

    static func rooms(_ facts: ListingFacts) -> String {
        facts.bedrooms == 0 ? "studio" : "\(facts.bedrooms)-bedroom"
    }

    static func title(_ facts: ListingFacts) -> String {
        let place = facts.neighbourhood.isEmpty ? facts.city : facts.neighbourhood
        return "\(rooms(facts).capitalizedFirst) in \(place) · \(facts.rent.formatted(.currency(code: "CAD").precision(.fractionLength(0))))/mo"
    }

    static func description(_ facts: ListingFacts) -> String {
        var paragraphs: [String] = []
        let baths = NSDecimalNumber(decimal: facts.bathrooms).doubleValue
        let bathText = baths == 1 ? "one bathroom" : "\(baths.formatted()) bathrooms"
        var opening = "A \(rooms(facts)) home with \(bathText) at \(facts.propertyName)"
        if !facts.neighbourhood.isEmpty { opening += " in \(facts.neighbourhood)" }
        opening += "."
        if let size = facts.squareFeet { opening += " About \(size.formatted()) square feet." }
        paragraphs.append(opening)

        if !facts.features.isEmpty {
            paragraphs.append("What you'll find: " + facts.features.map { $0.lowercased() }.joinedNaturally() + ".")
        }
        var practical: [String] = []
        if !facts.utilitiesIncluded.isEmpty {
            practical.append(facts.utilitiesIncluded.joinedNaturally() + " included in the rent")
        }
        if let parking = facts.parking, !parking.isEmpty { practical.append("parking: \(parking.lowercased())") }
        if !practical.isEmpty { paragraphs.append(practical.joined(separator: "; ").capitalizedFirst + ".") }
        if let pets = facts.petsNote, !pets.isEmpty { paragraphs.append(pets) }

        let when = facts.availableOn.map { "Available \($0.formatted(.dateTime.month(.wide).day().year()))" } ?? "Available now"
        paragraphs.append("\(when), \(facts.rent.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) a month, on Ontario's Standard Lease.")
        return paragraphs.joined(separator: "\n\n")
    }
}

// MARK: - AI

struct ListingDescriptionTask: AITask {

    static let kind: AITaskKind = .listingDescription
    static let promptVersion = "2026-12-02.1"

    let preference: AIModelPreference = .fast
    let temperature = 0.5
    let maxOutputTokens = 700

    typealias Input = ListingFacts
    typealias Output = ListingCopy

    var responseSchema: AIJSONSchema? {
        .object(
            properties: [
                "title": .string(description: "Under 70 characters. The home, the area, the rent."),
                "description": .string(description: "120 to 220 words, 3 or 4 short paragraphs separated by blank lines."),
            ],
            required: ["title", "description"]
        )
    }

    func messages(for facts: ListingFacts) throws -> [AIMessage] {
        let bullet = { (label: String, value: String?) -> String? in
            guard let value, !value.isEmpty else { return nil }
            return "- \(label): \(value)"
        }
        let lines = [
            bullet("Building", facts.propertyName),
            bullet("Neighbourhood", facts.neighbourhood),
            bullet("City", facts.city),
            bullet("Bedrooms", facts.bedrooms == 0 ? "studio" : "\(facts.bedrooms)"),
            bullet("Bathrooms", "\(facts.bathrooms)"),
            bullet("Size", facts.squareFeet.map { "\($0) sq ft" }),
            bullet("Rent", "\(facts.rent) CAD a month"),
            bullet("Available", facts.availableOn.map { $0.formatted(date: .long, time: .omitted) } ?? "now"),
            bullet("Features", facts.features.joined(separator: ", ")),
            bullet("Included in rent", facts.utilitiesIncluded.joined(separator: ", ")),
            bullet("Parking", facts.parking),
            bullet("Pets", facts.petsNote),
        ].compactMap { $0 }

        return [
            .system("""
                \(AIPrompt.houseRules)

                Write a rental listing for one home in Ontario, from the facts given.

                - Describe the home and the area, never who should live there. Under \
                Ontario's Human Rights Code, don't mention or hint at age, family or \
                children, marital status, sex, sexual orientation, gender identity, \
                race, origin, citizenship, language, religion, disability, or receipt \
                of public assistance. No "perfect for a professional", "adults only", \
                "mature", "no students", "quiet couple".
                - Use only the facts given. Don't invent amenities, distances, transit \
                lines, schools or views. If a fact is missing, leave it out.
                - No pet ban: in Ontario a "no pets" lease term is void. If a pets fact \
                is given, repeat it as written.
                - Warm and plain, Canadian spelling, no exclamation marks, no emoji, no \
                ALL CAPS.

                \(AIPrompt.jsonOnly)
                """),
            .user("Facts:\n" + lines.joined(separator: "\n")),
        ]
    }
}

@MainActor
final class AIListingWriter: ListingWriting {

    private let ai: AIServiceProtocol
    private let fallback = TemplateListingWriter()

    init(ai: AIServiceProtocol) { self.ai = ai }

    var usesAI: Bool { ai.isEnabled }

    func write(_ facts: ListingFacts) async throws -> ListingCopy {
        guard ai.isEnabled else { return try await fallback.write(facts) }
        do {
            let copy = try await ai.run(ListingDescriptionTask(), input: facts)
            let title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = copy.description.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (3...120).contains(title.count), text.count >= 40 else { return try await fallback.write(facts) }
            return ListingCopy(title: title, description: text)
        } catch {
            return try await fallback.write(facts)
        }
    }
}

// MARK: - Helpers

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension Array where Element == String {
    /// "a", "a and b", "a, b and c".
    func joinedNaturally() -> String {
        switch count {
        case 0: ""
        case 1: self[0]
        default: dropLast().joined(separator: ", ") + " and " + last!
        }
    }
}
