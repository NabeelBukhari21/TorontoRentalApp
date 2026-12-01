//
//  HomeGuideRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — The Home Guide on the demo backend.
//
//  Every demo building gets a believable starter guide (seeded from its
//  id, so it's the same on every launch). Edits, new entries and questions
//  are kept per workspace, like the rest of the demo's edits. An empty
//  workspace has no guide until the landlord writes one.
//

import Foundation
import Observation
import CryptoKit

@MainActor
@Observable
final class InMemoryHomeGuideRepository: HomeGuideRepositoryProtocol {

    /// New entries, and edited or deleted copies of seeded ones.
    @ObservationIgnored @WorkspaceLocal(saved: "homeGuide.entries") private var edited: [Domain.HomeGuideEntry] = []
    @ObservationIgnored @WorkspaceLocal(saved: "homeGuide.questions") private var asked: [Domain.HomeGuideQuestion] = []
    /// Status changes to seeded questions, by id.
    @ObservationIgnored @WorkspaceLocal(saved: "homeGuide.questionStatus") private var statuses: [String: Domain.HomeGuideQuestion.Status] = [:]

    // MARK: Reads

    func guide(propertyID: String, unitID: String?) async throws -> HomeGuide {
        try await SimulatedLatency.wait(.detail)
        let entries = allEntries().filter {
            $0.deletedAt == nil
                && $0.propertyID.description == propertyID
                && ($0.unitID == nil || $0.unitID?.description == unitID)
        }
        return HomeGuide(propertyID: propertyID, unitID: unitID, entries: entries)
    }

    func openQuestions(propertyID: String?) async throws -> [Domain.HomeGuideQuestion] {
        try await SimulatedLatency.wait(.list)
        return allQuestions()
            .filter { $0.status.needsLandlord && (propertyID == nil || $0.propertyID.description == propertyID) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Writes

    func save(_ draft: HomeGuideEntryDraft) async throws -> Domain.HomeGuideEntry {
        try await SimulatedLatency.wait(.write)
        if let problem = draft.problem { throw AppError.validation(problem) }
        let backend = FakeBackend.shared
        guard backend.properties.contains(where: { $0.id.description == draft.propertyID }) else {
            throw AppError.notFound("Property")
        }
        if let unitID = draft.unitID,
           !backend.units.contains(where: { $0.id.description == unitID && $0.propertyID.description == draft.propertyID }) {
            throw AppError.validation("That unit isn't in this property.")
        }

        let existing = draft.id.flatMap { id in allEntries().first { $0.id.description == id } }
        let entry = Domain.HomeGuideEntry(
            id: existing?.id ?? .init(),
            organizationID: backend.organization.id,
            propertyID: .init(stringLiteral: draft.propertyID),
            unitID: draft.unitID.map { .init(stringLiteral: $0) },
            section: draft.section,
            title: draft.trimmedTitle,
            body: draft.trimmedBody,
            isPrivate: draft.isPrivate,
            position: existing?.position ?? nextPosition(in: draft),
            createdAt: existing?.createdAt ?? .now,
            updatedAt: .now,
            deletedAt: nil
        )
        edited.removeAll { $0.id == entry.id }
        edited.append(entry)
        return entry
    }

    func deleteEntry(id: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard var entry = allEntries().first(where: { $0.id.description == id }) else { return }
        entry.deletedAt = .now
        entry.updatedAt = .now
        edited.removeAll { $0.id == entry.id }
        edited.append(entry)
    }

    func setStatus(_ status: Domain.HomeGuideQuestion.Status, forQuestion id: String) async throws {
        try await SimulatedLatency.wait(.write)
        if let index = asked.firstIndex(where: { $0.id.description == id }) {
            asked[index].status = status
            asked[index].updatedAt = .now
        } else {
            statuses[id] = status
        }
    }

    func ask(_ question: String, unitID: String, answeredBy entryID: String?) async throws {
        let backend = FakeBackend.shared
        guard let unit = backend.units.first(where: { $0.id.description == unitID }) else {
            throw AppError.notFound("Unit")
        }
        let lease = backend.leases.first { $0.unitID == unit.id && $0.status.isCurrent }
        asked.append(Domain.HomeGuideQuestion(
            id: .init(),
            organizationID: backend.organization.id,
            propertyID: unit.propertyID,
            unitID: unit.id,
            tenantID: lease?.primaryTenantID,
            question: String(question.prefix(500)),
            answeredEntryID: entryID.map { .init(stringLiteral: $0) },
            status: entryID == nil ? .forwarded : .answered,
            createdAt: .now,
            updatedAt: .now
        ))
    }

    // MARK: Merging

    private func allEntries() -> [Domain.HomeGuideEntry] {
        let overrides = Dictionary(edited.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let seeded = HomeGuideSeeds.entries(in: FakeBackend.shared)
        let seededIDs = Set(seeded.map(\.id))
        return seeded.map { overrides[$0.id] ?? $0 } + edited.filter { !seededIDs.contains($0.id) }
    }

    private func allQuestions() -> [Domain.HomeGuideQuestion] {
        HomeGuideSeeds.questions(in: FakeBackend.shared).map { question in
            var question = question
            if let status = statuses[question.id.description] { question.status = status }
            return question
        } + asked
    }

    private func nextPosition(in draft: HomeGuideEntryDraft) -> Int {
        let peers = allEntries().filter {
            $0.propertyID.description == draft.propertyID && $0.section == draft.section
        }
        return (peers.map(\.position).max() ?? -1) + 1
    }
}

// MARK: - Seeds

/// A starter guide for each demo building. Ontario-accurate where it gives
/// rules (60 days' notice on Form N9 to move out); 555 phone numbers.
@MainActor
enum HomeGuideSeeds {

    private typealias Entry = Domain.HomeGuideEntry

    static func entries(in backend: FakeBackend) -> [Domain.HomeGuideEntry] {
        guard !backend.properties.isEmpty else { return [] }
        let org = backend.organization.id
        let start = Date(timeIntervalSince1970: 1_767_225_600) // 1 Jan 2026

        return backend.properties.flatMap { property -> [Domain.HomeGuideEntry] in
            var rng = SeededRandom(seed: seed(property.id.description))
            let units = backend.units.filter { $0.propertyID == property.id }
            let isBuilding = units.count > 2
            let day = rng.pick(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"])
            let superName = rng.pick(["Marco Silva", "Priya Nair", "Daniel Okafor", "Lena Kowalski", "Sam Tran"])
            let superPhone = "(416) 555-01\(rng.int(10...99))"
            let valve = rng.pick(["in the basement, behind the laundry room", "under the kitchen sink", "in the utility closet by the stairs"])

            func shared(_ key: String, _ section: Entry.Section, _ title: String, _ body: String,
                        private isPrivate: Bool = false, _ position: Int = 0) -> Entry {
                Entry(id: .init(uuid(property.id.description, key)), organizationID: org, propertyID: property.id,
                      unitID: nil, section: section, title: title, body: body, isPrivate: isPrivate,
                      position: position, createdAt: start, updatedAt: start, deletedAt: nil)
            }

            var list: [Entry] = [
                shared("welcome", .welcome, "Welcome to \(property.name)",
                       "This guide answers the everyday questions about your home. Ask Purr anything; if it isn't here, your landlord will see your question."),
                shared("emergency", .emergency, "In an emergency",
                       "Fire, a gas smell or someone hurt: call 911 first. Then call the emergency line, (416) 555-0199, any time. The main water shut-off is \(valve)."),
                shared("garbage", .garbage, "Garbage day",
                       "Bins go out by 7 am on \(day). Green bin every week; blue bin and garbage alternate weeks. The City of Toronto's TOwaste app has your calendar."),
                shared("utilities", .utilities, "Utilities",
                       rng.chance(0.5)
                       ? "Heat and water are included in your rent. Hydro (electricity) is with Toronto Hydro, in your name."
                       : "Water is included in your rent. Hydro and gas are in your name: Toronto Hydro and Enbridge."),
                shared("quiet", .rules, "Quiet hours", "11 pm to 7 am, every day. Please keep music and visitors down."),
                shared("smoking", .rules, "Smoking", "No smoking or vaping inside the building, on balconies or within 9 metres of the doors.", 1),
                shared("super", .contacts, "Superintendent", "\(superName), \(superPhone). Weekdays 9 to 5; the emergency line after hours."),
                shared("moveout", .moveOut, "Moving out",
                       "Give written notice at least 60 days before your last day, ending on the last day of a rental period (Form N9). Book the elevator and return every key and fob."),
            ]
            if isBuilding {
                list.append(shared("door", .rules, "Front door code", "\(rng.int(1000...9999))#", private: true, 2))
                list.append(shared("packages", .other, "Packages", "Deliveries go to the parcel room off the lobby. Your fob opens it."))
            }
            if rng.chance(0.6) {
                list.append(shared("parking", .parking, "Visitor parking",
                                   "\(rng.int(2...6)) visitor spots at the back. Overnight guests: tell the super their plate."))
            }

            for unit in units {
                var unitRNG = SeededRandom(seed: seed(unit.id.description))
                func own(_ key: String, _ section: Entry.Section, _ title: String, _ body: String, private isPrivate: Bool = false) -> Entry {
                    Entry(id: .init(uuid(unit.id.description, key)), organizationID: org, propertyID: property.id,
                          unitID: unit.id, section: section, title: title, body: body, isPrivate: isPrivate,
                          position: 0, createdAt: start, updatedAt: start, deletedAt: nil)
                }
                let network = property.name.replacingOccurrences(of: " ", with: "") + "-" + unit.label.replacingOccurrences(of: " ", with: "")
                let words = ["maple", "harbour", "cedar", "lantern", "pebble", "tulip", "otter", "biscuit", "comet", "willow"]
                list.append(own("wifi", .internet, "Wi-Fi",
                                "Network: \(network)\nPassword: \(unitRNG.pick(words))-\(unitRNG.pick(words))-\(unitRNG.int(10...99))",
                                private: true))
                if unitRNG.chance(0.7) {
                    list.append(own("dishwasher", .appliances, "Dishwasher",
                                    "Run the kitchen tap hot first. Rinse aid goes in the slot on the left of the door."))
                }
                if unitRNG.chance(0.5) {
                    list.append(own("laundry", .appliances, "Washer and dryer",
                                    "In-suite. Clean the dryer lint trap every load; it's a fire risk when full."))
                } else {
                    list.append(own("laundry", .appliances, "Laundry", "Shared laundry room in the basement, 7 am to 10 pm. Cards from the super."))
                }
            }
            return list
        }
    }

    /// A few questions tenants asked that the guide couldn't answer.
    static func questions(in backend: FakeBackend) -> [Domain.HomeGuideQuestion] {
        let current = backend.leases.filter { $0.status.isCurrent }.prefix(3)
        let texts = ["Is there a bike room?", "Can I paint my bedroom?", "Where do I get a second fob?"]
        return zip(current, texts).enumerated().map { index, pair in
            let (lease, text) = pair
            let date = Date.now.addingTimeInterval(-Double(index + 1) * 86_400 * 1.5)
            return Domain.HomeGuideQuestion(
                id: .init(uuid(lease.id.description, "question")),
                organizationID: backend.organization.id, propertyID: lease.propertyID, unitID: lease.unitID,
                tenantID: lease.primaryTenantID, question: text, answeredEntryID: nil, status: .forwarded,
                createdAt: date, updatedAt: date
            )
        }
    }

    // MARK: Stable ids

    nonisolated private static func seed(_ text: String) -> UInt64 {
        SHA256.hash(data: Data(text.utf8)).prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    nonisolated private static func uuid(_ owner: String, _ key: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data("homeguide|\(owner)|\(key)".utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
