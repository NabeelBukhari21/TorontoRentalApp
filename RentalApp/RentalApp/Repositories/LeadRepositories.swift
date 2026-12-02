//
//  LeadRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Leads on the demo backend. Each seeded live listing gets
//  a few inquiries with believable pre-screen answers.
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryLeadRepository: LeadRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "leads.saved") private var saved: [Domain.Lead] = []
    @ObservationIgnored @WorkspaceLocal(saved: "leads.seededFor") private var seededFor: [String] = []
    private let listings: ListingRepositoryProtocol

    init(listings: ListingRepositoryProtocol) {
        self.listings = listings
    }

    func leads(listingID: String?) async throws -> [Domain.Lead] {
        try await SimulatedLatency.wait(.list)
        await seedIfNeeded()
        return saved
            .filter { $0.deletedAt == nil && (listingID == nil || $0.listingID?.description == listingID) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func setStatus(_ status: Domain.Lead.Status, note: String?, leadID: String) async throws -> Domain.Lead {
        try await SimulatedLatency.wait(.write)
        guard let index = saved.firstIndex(where: { $0.id.description == leadID }) else { throw AppError.notFound("Lead") }
        saved[index].status = status
        saved[index].statusNote = note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        saved[index].updatedAt = .now
        return saved[index]
    }

    func addLead(name: String, email: String?, phone: String?, listingID: String?) async throws -> Domain.Lead {
        try await SimulatedLatency.wait(.write)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError.validation("Add their name.") }
        guard email?.nilIfBlank != nil || phone?.nilIfBlank != nil else {
            throw AppError.validation("Add an email or phone number.")
        }
        let lead = Domain.Lead(
            id: .init(), organizationID: FakeBackend.shared.organization.id,
            listingID: listingID.map { .init(stringLiteral: $0) }, source: .manual, status: .new, name: name,
            email: email?.nilIfBlank, phone: phone?.nilIfBlank, message: nil, moveInOn: nil, occupants: nil,
            hasPets: nil, petsDetail: nil, smokes: nil, incomeRange: nil, consentAt: nil, statusNote: nil,
            createdAt: .now, updatedAt: .now, deletedAt: nil)
        saved.append(lead)
        return lead
    }

    private func seedIfNeeded() async {
        guard FakeBackend.workspace == .demo, let all = try? await listings.listings() else { return }
        let org = FakeBackend.shared.organization.id
        let people: [(String, String?, String?, Domain.Lead.Source, Int, Bool, String?, Domain.Lead.IncomeRange, String)] = [
            ("Mei Lin", "mei.lin@example.com", nil, .listingPage, 1, false, nil, .from5kTo8k, "Is the unit bright in the afternoon? I work from home."),
            ("Jordan Okafor", "jordan.o@example.com", "416-555-0142", .listingPage, 2, true, "One small dog", .from3kTo5k, "Could we see it this weekend?"),
            ("Caller 0187", nil, "+16475550187", .sms, 1, false, nil, .unknown, "Hi, is this still available?"),
            ("Priya Raman", "priya.r@example.com", "647-555-0119", .listingPage, 2, false, nil, .over8k, "Is parking included, or is it extra?"),
            ("Samuel Ortiz", "s.ortiz@example.com", nil, .listingPage, 1, true, "An older cat", .from3kTo5k, "When could I move in? My lease ends soon."),
            ("Caller 0263", nil, "+14165550263", .phone, 1, false, nil, .unknown, "Missed call about the listing."),
        ]
        let live = all.filter { $0.status == .live }
        for (position, listing) in live.enumerated() where !seededFor.contains(listing.id.description) {
            seededFor.append(listing.id.description)
            // Three different people per listing, so two listings don't share an inbox.
            let start = (position * 3) % people.count
            let picked = (0..<3).map { people[(start + $0) % people.count] }
            for (index, person) in picked.enumerated() {
                // Only the listing page asks the pre-screen questions.
                let answered = person.3 == .listingPage
                let when = Date.now.addingTimeInterval(-Double(index * 9 + 2) * 3600)
                saved.append(Domain.Lead(
                    id: .init(), organizationID: org, listingID: listing.id, source: person.3,
                    status: index == 1 ? .contacted : .new, name: person.0, email: person.1, phone: person.2,
                    message: person.8,
                    moveInOn: !answered ? nil : (listing.availableOn ?? .now).addingTimeInterval(Double(index) * 7 * 86_400),
                    occupants: !answered ? nil : person.4, hasPets: !answered ? nil : person.5,
                    petsDetail: person.6, smokes: !answered ? nil : false,
                    incomeRange: person.7 == .unknown ? nil : person.7, consentAt: person.3 == .listingPage ? when : nil,
                    statusNote: nil, createdAt: when, updatedAt: when, deletedAt: nil))
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
