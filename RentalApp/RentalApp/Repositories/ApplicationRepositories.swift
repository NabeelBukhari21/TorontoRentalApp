//
//  ApplicationRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Applications on the demo backend. The first live listing
//  gets one complete application and one still waiting on a co-applicant;
//  the second gets a complete one from a couple. Files are drawn on the
//  phone as sample PDFs. The rules match the server's applications_guard:
//  decide only complete applications, a lawful reason for every decline.
//

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class InMemoryApplicationRepository: ApplicationRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "applications.saved") private var saved: [Domain.Application] = []
    @ObservationIgnored @WorkspaceLocal(saved: "applications.people") private var people: [Domain.ApplicationPerson] = []
    @ObservationIgnored @WorkspaceLocal(saved: "applications.documents") private var documents: [Domain.ApplicationDocument] = []
    @ObservationIgnored @WorkspaceLocal(saved: "applications.seededFor") private var seededFor: [String] = []
    private let listings: ListingRepositoryProtocol
    private let leads: LeadRepositoryProtocol
    private let links: PublicLinkServiceProtocol

    init(listings: ListingRepositoryProtocol, leads: LeadRepositoryProtocol, links: PublicLinkServiceProtocol) {
        self.listings = listings
        self.leads = leads
        self.links = links
    }

    func applications(listingID: String?) async throws -> [ApplicationDetail] {
        try await SimulatedLatency.wait(.list)
        await seedIfNeeded()
        return saved
            .filter { $0.deletedAt == nil && (listingID == nil || $0.listingID.description == listingID) }
            .sorted { ($0.submittedAt ?? $0.createdAt) > ($1.submittedAt ?? $1.createdAt) }
            .map(detail)
    }

    func application(id: String) async throws -> ApplicationDetail {
        try await SimulatedLatency.wait(.detail)
        guard let application = saved.first(where: { $0.id.description == id }) else { throw AppError.notFound("Application") }
        return detail(application)
    }

    func invite(leadID: String) async throws -> ApplicationInvite {
        try await SimulatedLatency.wait(.write)
        guard let lead = try await leads.leads(listingID: nil).first(where: { $0.id.description == leadID }) else {
            throw AppError.notFound("Lead")
        }
        guard let listingID = lead.listingID,
              let listing = try await listings.listings().first(where: { $0.id == listingID }),
              listing.status == .live || listing.status == .paused else {
            throw AppError.validation("Invite them from a listing that's up.")
        }
        guard lead.email != nil || lead.phone != nil else { throw AppError.validation("Add their email or phone first.") }

        let primary: Domain.ApplicationPerson
        if let open = saved.first(where: { $0.leadID == lead.id && $0.listingID == listingID && $0.status == .inProgress }),
           let person = people.first(where: { $0.applicationID == open.id && $0.role == .primary }) {
            primary = person
        } else {
            let application = Domain.Application(
                id: .init(), organizationID: listing.organizationID, listingID: listing.id, leadID: lead.id,
                status: .inProgress, moveInOn: lead.moveInOn, occupants: lead.occupants, hasPets: lead.hasPets,
                petsDetail: lead.petsDetail, smokes: lead.smokes, answers: [], submittedAt: nil, decidedAt: nil,
                decidedBy: nil, declineReason: nil, declineNote: nil, staffNote: nil,
                createdAt: .now, updatedAt: .now, deletedAt: nil)
            saved.append(application)
            primary = Self.person(application, role: .primary, name: lead.name, email: lead.email, phone: lead.phone)
            people.append(primary)
        }
        let link = try await links.issue(.application, for: primary.id.rawValue, lasting: 30 * 86_400)
        return ApplicationInvite(applicationID: primary.applicationID.description, personID: primary.id.description, link: link)
    }

    func decide(_ status: Domain.Application.Status, reason: Domain.Application.DeclineReason?,
                note: String?, applicationID: String) async throws -> Domain.Application {
        try await SimulatedLatency.wait(.write)
        guard let index = saved.firstIndex(where: { $0.id.description == applicationID }) else { throw AppError.notFound("Application") }
        let old = saved[index].status
        switch status {
        case .approved:
            guard [.submitted, .declined, .approved].contains(old) else {
                throw AppError.validation("Wait until everyone on the application has finished their part.")
            }
        case .declined:
            guard [.inProgress, .submitted, .approved, .declined].contains(old) else {
                throw AppError.validation("This application can't be declined now.")
            }
            guard let reason, reason != .unknown else { throw AppError.validation("Choose why it was declined.") }
        case .submitted:
            guard old.isDecided else { throw AppError.validation("That can't be changed back.") }
        default:
            throw AppError.validation("Only the applicant can do that.")
        }
        saved[index].status = status
        saved[index].declineReason = status == .declined ? reason : nil
        saved[index].declineNote = status == .declined ? note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank : nil
        saved[index].decidedAt = status.isDecided ? .now : nil
        saved[index].decidedBy = status.isDecided ? "me" : nil
        saved[index].updatedAt = .now
        return saved[index]
    }

    func setStaffNote(_ note: String?, applicationID: String) async throws -> Domain.Application {
        try await SimulatedLatency.wait(.write)
        guard let index = saved.firstIndex(where: { $0.id.description == applicationID }) else { throw AppError.notFound("Application") }
        let note = note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        guard (note?.count ?? 0) <= 2000 else { throw AppError.validation("Keep the note under 2,000 characters.") }
        saved[index].staffNote = note
        saved[index].updatedAt = .now
        return saved[index]
    }

    func documentURL(_ document: Domain.ApplicationDocument) async throws -> URL {
        try await SimulatedLatency.wait(.detail)
        let person = people.first { $0.id == document.personID }
        return try document.localCopy(of: Self.samplePDF(title: document.kind.title, name: person?.name ?? "Applicant",
                                                         file: document.fileName))
    }

    func deleteDocuments(applicationID: String) async throws {
        try await SimulatedLatency.wait(.write)
        documents.removeAll { $0.applicationID.description == applicationID }
    }

    /// For the demo screening repository: a file's check result.
    func replaceDocument(_ document: Domain.ApplicationDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index] = document
    }

    // MARK: Helpers

    private func detail(_ application: Domain.Application) -> ApplicationDetail {
        ApplicationDetail(
            application: application,
            people: people.filter { $0.applicationID == application.id }.sorted { $0.createdAt < $1.createdAt },
            documents: documents.filter { $0.applicationID == application.id && $0.uploadedAt != nil })
    }

    private static func person(_ application: Domain.Application, role: Domain.ApplicationPerson.Role, name: String,
                               email: String?, phone: String?, created: Date = .now) -> Domain.ApplicationPerson {
        Domain.ApplicationPerson(
            id: .init(), organizationID: application.organizationID, applicationID: application.id, role: role,
            name: name, email: email, phone: phone, employment: [], monthlyIncome: nil, incomeNote: nil,
            rentalHistory: [], references: [], consentAt: nil, submittedAt: nil, createdAt: created, updatedAt: created)
    }

    /// A one-page stand-in for an uploaded file, clearly marked as a sample.
    static func samplePDF(title: String, name: String, file: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let heading: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 24)]
            let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: UIColor.darkGray]
            title.draw(at: CGPoint(x: 56, y: 72), withAttributes: heading)
            "\(name) · \(file)".draw(at: CGPoint(x: 56, y: 112), withAttributes: body)
            "Sample document from the Purrperty demo. On the live service this is the file the applicant uploaded."
                .draw(in: CGRect(x: 56, y: 150, width: 500, height: 80), withAttributes: body)
        }
    }

    // MARK: Demo seed

    private func seedIfNeeded() async {
        guard FakeBackend.workspace == .demo, let all = try? await listings.listings() else { return }
        let live = all.filter { $0.status == .live }
        for (position, listing) in live.prefix(2).enumerated() where !seededFor.contains(listing.id.description) {
            seededFor.append(listing.id.description)
            let inbox = (try? await leads.leads(listingID: listing.id.description)) ?? []
            func lead(_ name: String) -> Domain.Lead? { inbox.first { $0.name == name } }
            if position == 0 {
                if let mei = lead("Mei Lin") {
                    seed(listing, lead: mei, submitted: true, partners: [], employer: ("Shopify", "Product designer", "2022"),
                         income: 6400, daysAgo: 1)
                }
                if let jordan = lead("Jordan Okafor") {
                    seed(listing, lead: jordan, submitted: false, partners: [("Ada Okafor", .coApplicant, false)],
                         employer: ("Sunnybrook Hospital", "Respiratory therapist", "2019"), income: 4800, daysAgo: 0)
                }
            } else if let priya = lead("Priya Raman") {
                seed(listing, lead: priya, submitted: true, partners: [("Dev Raman", .coApplicant, true)],
                     employer: ("RBC", "Data analyst", "2020"), income: 7200, daysAgo: 2)
            }
        }
    }

    private func seed(_ listing: Domain.Listing, lead: Domain.Lead, submitted: Bool,
                      partners: [(String, Domain.ApplicationPerson.Role, Bool)],
                      employer: (String, String, String), income: Decimal, daysAgo: Double) {
        let created = Date.now.addingTimeInterval(-(daysAgo + 1) * 86_400)
        let sent = Date.now.addingTimeInterval(-daysAgo * 86_400 - 3 * 3600)
        var application = Domain.Application(
            id: .init(), organizationID: listing.organizationID, listingID: listing.id, leadID: lead.id,
            status: submitted ? .submitted : .inProgress, moveInOn: lead.moveInOn ?? listing.availableOn,
            occupants: max(lead.occupants ?? 1, 1 + partners.filter { $0.1 != .guarantor }.count),
            hasPets: lead.hasPets ?? false, petsDetail: lead.petsDetail, smokes: false,
            answers: listing.questions.map { .init(question: $0.text, answer: "Yes, thanks.") },
            submittedAt: submitted ? sent : nil, decidedAt: nil, decidedBy: nil, declineReason: nil,
            declineNote: nil, staffNote: nil, createdAt: created, updatedAt: created, deletedAt: nil)
        application.updatedAt = submitted ? sent : created
        saved.append(application)

        var primary = Self.person(application, role: .primary, name: lead.name, email: lead.email, phone: lead.phone, created: created)
        primary.employment = [.init(employer: employer.0, title: employer.1, since: employer.2, contact: "HR, hr@example.com")]
        primary.monthlyIncome = income
        primary.rentalHistory = [
            .init(address: "88 Harbord St, Toronto", from: "2022", to: "now", rent: "$2,150",
                  landlord: "Greenleaf Rentals", landlordContact: "416-555-0175"),
        ]
        primary.references = [
            .init(name: "Alex Chen", relationship: "Manager", contact: "alex.chen@example.com"),
            .init(name: "Rosa Diaz", relationship: "Previous landlord", contact: "416-555-0133"),
        ]
        primary.consentAt = sent
        primary.submittedAt = sent
        people.append(primary)
        addDocument(application, primary, .proofOfIncome, "Pay stub November.pdf", at: sent)
        addDocument(application, primary, .employmentLetter, "Employment letter.pdf", at: sent)

        for (name, role, done) in partners {
            var partner = Self.person(application, role: role, name: name,
                                      email: name.lowercased().replacingOccurrences(of: " ", with: ".") + "@example.com",
                                      phone: nil, created: created.addingTimeInterval(600))
            if done {
                partner.employment = [.init(employer: "Toronto District School Board", title: "Teacher", since: "2018", contact: nil)]
                partner.monthlyIncome = 5100
                partner.consentAt = sent
                partner.submittedAt = sent
                addDocument(application, partner, .proofOfIncome, "Pay stub.pdf", at: sent)
            }
            people.append(partner)
        }
        if submitted { Task { _ = try? await leads.setStatus(.applied, note: lead.statusNote, leadID: lead.id.description) } }
    }

    private func addDocument(_ application: Domain.Application, _ person: Domain.ApplicationPerson,
                             _ kind: Domain.ApplicationDocument.Kind, _ name: String, at date: Date) {
        let id = Domain.Identifier<Domain.ApplicationDocument>()
        documents.append(Domain.ApplicationDocument(
            id: id, organizationID: application.organizationID, applicationID: application.id, personID: person.id,
            kind: kind, fileName: name, contentType: "application/pdf", sizeBytes: 84_000,
            path: "\(application.organizationID)/\(application.id)/\(id).pdf", uploadedAt: date, createdAt: date))
    }
}

private extension String {
    var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
