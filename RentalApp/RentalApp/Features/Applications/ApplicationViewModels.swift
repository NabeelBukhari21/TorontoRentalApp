//
//  ApplicationViewModels.swift
//  RentalApp (Purrperty)
//
//  Applications — The list (to review, filling in, decided) and one
//  application's review and decision.
//

import Foundation
import Observation

// MARK: - List

@MainActor
@Observable
final class ApplicationsViewModel {

    let listingID: String?
    private(set) var state: LoadState<[ApplicationDetail]> = .idle
    private(set) var listings: [Domain.Listing] = []

    private let repository: ApplicationRepositoryProtocol
    private let listingRepository: ListingRepositoryProtocol

    init(listingID: String?, container: AppContainer) {
        self.listingID = listingID
        repository = container.lifecycle.applications
        listingRepository = container.lifecycle.listings
    }

    private var all: [ApplicationDetail] { state.value ?? [] }
    var toReview: [ApplicationDetail] { all.filter { $0.application.status == .submitted } }
    var fillingIn: [ApplicationDetail] { all.filter { $0.application.status == .inProgress } }
    var decided: [ApplicationDetail] {
        all.filter { [.approved, .declined, .withdrawn].contains($0.application.status) }
    }

    var listing: Domain.Listing? { listingID.flatMap { id in listings.first { $0.id.description == id } } }

    func listing(for detail: ApplicationDetail) -> Domain.Listing? {
        listings.first { $0.id == detail.application.listingID }
    }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            async let listingsRead = listingRepository.listings()
            async let applicationsRead = repository.applications(listingID: listingID)
            listings = try await listingsRead
            state = .loaded(try await applicationsRead)
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }
}

// MARK: - One application

@MainActor
@Observable
final class ApplicationDetailViewModel {

    let applicationID: String
    private(set) var state: LoadState<ApplicationDetail> = .idle
    private(set) var listing: Domain.Listing?
    /// Others for the same home still open, for "let the others know".
    private(set) var others: [ApplicationDetail] = []
    var staffNote = ""
    var errorMessage: String?
    var shared: SharedLink?
    var previewURL: URL?
    private(set) var isWorking = false
    /// Screening asked for on this application, oldest first.
    private(set) var screenings: [Domain.ScreeningRequest] = []
    /// Files being checked for edits right now.
    private(set) var checkingDocuments: Set<Domain.ApplicationDocument.ID> = []

    private let repository: ApplicationRepositoryProtocol
    private let listingRepository: ListingRepositoryProtocol
    private let links: PublicLinkServiceProtocol
    private let screening: ScreeningRepositoryProtocol
    let premium: PremiumGate

    init(applicationID: String, container: AppContainer) {
        self.applicationID = applicationID
        repository = container.lifecycle.applications
        listingRepository = container.lifecycle.listings
        links = container.lifecycle.publicLinks
        screening = container.lifecycle.screening
        premium = container.premium
    }

    var detail: ApplicationDetail? { state.value }
    var review: ApplicationReview? { detail.map { ApplicationReview($0, listing: listing) } }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            let detail = try await repository.application(id: applicationID)
            listing = try await listingRepository.listings().first { $0.id == detail.application.listingID }
            staffNote = detail.application.staffNote ?? ""
            state = .loaded(detail)
            await loadScreenings()
            await loadOthers()
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    private func loadOthers() async {
        guard let detail else { return }
        let same = (try? await repository.applications(listingID: detail.application.listingID.description)) ?? []
        others = same.filter { $0.id != detail.id && [.inProgress, .submitted].contains($0.application.status) }
    }

    // MARK: Screening

    func loadScreenings() async {
        if let found = try? await screening.screenings(applicationID: applicationID) { screenings = found }
    }

    var hasOpenScreening: Bool { screenings.contains { $0.status.isOpen } }

    func screenings(for person: Domain.ApplicationPerson) -> [Domain.ScreeningRequest] {
        screenings.filter { $0.personID == person.id && $0.status != .cancelled }
    }

    /// Screening is for complete applications, once per person at a time.
    func canRequestScreening(for person: Domain.ApplicationPerson) -> Bool {
        guard let status = detail?.application.status, [.submitted, .approved].contains(status) else { return false }
        return person.isDone && person.email != nil && !screenings(for: person).contains { $0.status.isOpen }
    }

    /// A finished report is the only time "screening report" is a fair
    /// reason to decline.
    var declineReasons: [Domain.Application.DeclineReason] {
        Domain.Application.DeclineReason.pickable + (screenings.contains { $0.status == .complete } ? [.screeningResult] : [])
    }

    func requestScreening(for person: Domain.ApplicationPerson, checks: [Domain.ScreeningRequest.Check],
                          payer: Domain.ScreeningRequest.Payer) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        do {
            screenings.append(try await screening.request(personID: person.id.description, checks: checks, payer: payer))
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    func cancel(_ request: Domain.ScreeningRequest) async {
        do {
            try await screening.cancel(requestID: request.id.description)
            await loadScreenings()
        } catch {
            errorMessage = message(error)
        }
    }

    func openReport(_ request: Domain.ScreeningRequest) async {
        do {
            previewURL = try await screening.reportURL(request)
        } catch {
            errorMessage = message(error)
        }
    }

    /// Premium: asks the document-check company about one file.
    func check(_ document: Domain.ApplicationDocument) {
        premium.require(.fraudChecks) {
            Task { await runCheck(document) }
        }
    }

    private func runCheck(_ document: Domain.ApplicationDocument) async {
        guard var detail else { return }
        checkingDocuments.insert(document.id)
        defer { checkingDocuments.remove(document.id) }
        do {
            let checked = try await screening.checkDocument(document)
            if let index = detail.documents.firstIndex(where: { $0.id == checked.id }) {
                detail.documents[index] = checked
                state = .loaded(detail)
            }
        } catch {
            errorMessage = message(error)
        }
    }

    // MARK: Deciding

    func approve() async -> Bool {
        await decide(.approved, reason: nil, note: nil)
    }

    func decline(_ reason: Domain.Application.DeclineReason, note: String) async -> Bool {
        await decide(.declined, reason: reason, note: note)
    }

    /// Back to "to review" from a decision made too soon.
    func reopen() async -> Bool {
        await decide(.submitted, reason: nil, note: nil)
    }

    private func decide(_ status: Domain.Application.Status, reason: Domain.Application.DeclineReason?, note: String?) async -> Bool {
        guard var detail else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            detail.application = try await repository.decide(status, reason: reason, note: note, applicationID: applicationID)
            state = .loaded(detail)
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    /// After approving: declines everyone else for the same home with
    /// "chose another applicant", which they see on their links.
    func declineOthers() async {
        isWorking = true
        defer { isWorking = false }
        for other in others {
            do {
                _ = try await repository.decide(.declined, reason: .choseAnotherApplicant, note: nil,
                                                applicationID: other.id.description)
            } catch {
                errorMessage = message(error)
            }
        }
        await loadOthers()
    }

    func saveNote() async {
        guard var detail, staffNote != (detail.application.staffNote ?? "") else { return }
        do {
            detail.application = try await repository.setStaffNote(staffNote, applicationID: applicationID)
            state = .loaded(detail)
        } catch {
            errorMessage = message(error)
        }
    }

    // MARK: People and files

    /// A fresh link for someone who lost theirs.
    func resendLink(to person: Domain.ApplicationPerson) async {
        do {
            shared = try await links.issue(.application, for: person.id.rawValue, lasting: 30 * 86_400)
        } catch {
            errorMessage = message(error)
        }
    }

    func open(_ document: Domain.ApplicationDocument) async {
        do {
            previewURL = try await repository.documentURL(document)
        } catch {
            errorMessage = message(error)
        }
    }

    /// Once decided, the files aren't needed: Ontario privacy law asks
    /// that personal information be kept only as long as it's needed.
    func deleteFiles() async {
        guard var detail else { return }
        do {
            try await repository.deleteDocuments(applicationID: applicationID)
            detail.documents = []
            state = .loaded(detail)
        } catch {
            errorMessage = message(error)
        }
    }

    /// Co-applicants sign the lease as tenants too; guarantors don't.
    var coTenantNames: [String] {
        guard let detail else { return [] }
        return detail.people.filter { $0.role == .coApplicant }.map(\.name)
    }

    /// What the new-tenant form starts from.
    var tenantPrefill: TenantPrefill? {
        guard let detail, let primary = detail.primary else { return nil }
        return TenantPrefill(
            name: primary.name, email: primary.email ?? "", phone: primary.phone ?? "",
            unitID: listing?.unitID.description,
            rent: listing.map { NSDecimalNumber(decimal: $0.rent).intValue },
            leaseStart: detail.application.moveInOn ?? listing?.availableOn)
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
    }
}
