//
//  ListingViewModels.swift
//  RentalApp (Purrperty)
//
//  Listings — The list of listings, and one listing being written.
//

import Foundation
import Observation
import OSLog
import UIKit

// MARK: - List

@MainActor
@Observable
final class ListingListViewModel {

    private(set) var state: LoadState<[Domain.Listing]> = .idle
    private let repository: ListingRepositoryProtocol

    init(repository: ListingRepositoryProtocol) {
        self.repository = repository
    }

    var live: [Domain.Listing] { (state.value ?? []).filter { $0.status == .live } }
    var drafts: [Domain.Listing] { (state.value ?? []).filter { $0.status == .draft || $0.status == .paused } }
    var rented: [Domain.Listing] { (state.value ?? []).filter { $0.status == .leased } }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await repository.listings())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }
}

// MARK: - Editor

/// One finding about a listing's words, from either checker.
struct ListingWordingIssue: Identifiable, Hashable {
    enum Kind { case discrimination, voidTerm }
    let id: String
    let kind: Kind
    let blocksPublishing: Bool
    let title: String
    let explanation: String
    let suggestion: String?
    let matched: String
}

@MainActor
@Observable
final class ListingEditorViewModel {

    let listingID: String
    var listing: Domain.Listing?
    private(set) var loadError: AppError?
    private(set) var placeName = ""
    private(set) var facts: ListingFacts?
    private(set) var isSaving = false
    private(set) var isWriting = false
    private(set) var isUploading = false
    var errorMessage: String?
    /// A live listing's red-flagged wording isn't saved: the public ad
    /// keeps its last good words until it's fixed.
    private(set) var isHoldingBack = false
    var shared: SharedLink?
    var feedURL: URL?
    var feedUnavailable = false

    private let repository: ListingRepositoryProtocol
    private let properties: PropertyRepositoryProtocol
    private let links: PublicLinkServiceProtocol
    private let writer: ListingWriting
    private var saveTask: Task<Void, Never>?
    private var hasUnsavedEdits = false

    init(listingID: String, container: AppContainer) {
        self.listingID = listingID
        self.repository = container.lifecycle.listings
        self.properties = container.properties
        self.links = container.lifecycle.publicLinks
        self.writer = container.lifecycle.listingWriter(ai: container.ai)
    }

    var writerUsesAI: Bool { writer.usesAI }

    /// Everything both checkers find in the title, description and pets
    /// note, worst first.
    var issues: [ListingWordingIssue] {
        guard let listing else { return [] }
        let text = [listing.title, listing.description, listing.petsNote ?? ""].joined(separator: "\n")
        let rights = FairHousingChecker.check(text).map {
            ListingWordingIssue(id: "hrc-\($0.id)", kind: .discrimination, blocksPublishing: $0.severity == .remove,
                                title: $0.ground, explanation: $0.explanation, suggestion: $0.suggestion, matched: $0.matched)
        }
        // A listing promising lease terms Ontario makes void misleads people.
        let terms = LeaseTermsChecker.check(text)
            .filter { ["no-pets", "damage-deposit", "late-fee", "post-dated-cheques"].contains($0.id) }
            .map {
                ListingWordingIssue(id: "rta-\($0.id)", kind: .voidTerm, blocksPublishing: false,
                                    title: $0.title, explanation: $0.explanation + " (\($0.citation))",
                                    suggestion: nil, matched: $0.matched)
            }
        return rights + terms
    }

    /// Why the listing can't go live yet, first thing to fix first; nil
    /// when it can.
    var publishBlocker: String? {
        guard let listing else { return "The listing is still loading." }
        if listing.title.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 { return "Add a title first." }
        if listing.rent <= 0 { return "Add the monthly rent first." }
        if issues.contains(where: \.blocksPublishing) { return "Fix the red flags in the wording first." }
        return nil
    }

    var canPublish: Bool { publishBlocker == nil }

    // MARK: Loading

    func load() async {
        do {
            guard let found = try await repository.listings().first(where: { $0.id.description == listingID }) else {
                loadError = .notFound("Listing")
                return
            }
            listing = found
            if let unit = try? await properties.unit(id: found.unitID.description) {
                placeName = "\(unit.unit.displayName) · \(unit.propertyName)"
            }
            let property = try? await properties.property(id: found.propertyID.description)
            facts = ListingFacts(
                propertyName: property?.name ?? "", neighbourhood: property?.neighborhood ?? "",
                city: Self.city(from: property?.address ?? ""), bedrooms: found.bedrooms, bathrooms: found.bathrooms,
                squareFeet: found.squareFeet, rent: found.rent, availableOn: found.availableOn, features: found.features,
                utilitiesIncluded: found.utilitiesIncluded, parking: found.parking, petsNote: found.petsNote)
        } catch {
            loadError = error as? AppError ?? .unknown
        }
    }

    private static func city(from address: String) -> String {
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count > 1 ? (parts[1].components(separatedBy: " · ").first ?? "Toronto") : "Toronto"
    }

    // MARK: Editing

    func edited() {
        hasUnsavedEdits = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.save(quietly: true)
        }
    }

    /// Autosave stays quiet about an unfinished draft (no title or rent
    /// yet): that's a draft being written, not a failure. A save that
    /// really fails still says so.
    func save(quietly: Bool = false) async {
        guard let listing else { return }
        isHoldingBack = listing.status == .live && issues.contains(where: \.blocksPublishing)
        guard !isHoldingBack else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            self.listing = try await repository.save(listing)
            hasUnsavedEdits = false
        } catch AppError.validation(let message) {
            if !quietly { errorMessage = message }
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "Your changes didn't save."
        }
    }

    /// Leaving the page saves what changed, without an alert: the page is
    /// already going, and an alert raised on it would leave the navigation
    /// stack half-popped (a blank page on Back). Untouched drafts aren't
    /// saved at all.
    func saveOnLeave() {
        saveTask?.cancel()
        guard hasUnsavedEdits else { return }
        Task { [weak self] in
            guard let self, let listing = self.listing else { return }
            if let saved = try? await self.repository.save(listing) {
                self.listing = saved
                self.hasUnsavedEdits = false
            }
        }
    }

    /// Writes the title and description from the listing's own facts.
    func write() async {
        guard let listing, var facts else { return }
        facts.rent = listing.rent
        facts.bedrooms = listing.bedrooms
        facts.bathrooms = listing.bathrooms
        facts.squareFeet = listing.squareFeet
        facts.availableOn = listing.availableOn
        facts.features = listing.features
        facts.utilitiesIncluded = listing.utilitiesIncluded
        facts.parking = listing.parking
        facts.petsNote = listing.petsNote
        isWriting = true
        defer { isWriting = false }
        do {
            let copy = try await writer.write(facts)
            self.listing?.title = copy.title
            self.listing?.description = copy.description
            await save()
        } catch {
            errorMessage = "The words couldn't be written. Try again."
        }
    }

    func addPhoto(_ image: UIImage) async {
        guard let id = listing?.id.description,
              let jpeg = image.resizedForListing().jpegData(compressionQuality: 0.78) else { return }
        isUploading = true
        defer { isUploading = false }
        do {
            let photo = try await repository.addPhoto(jpeg, listingID: id)
            listing?.photos.append(photo)
            await save()
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That photo didn't upload."
        }
    }

    func removePhoto(_ photo: Domain.Listing.Photo) {
        listing?.photos.removeAll { $0.id == photo.id }
        edited()
    }

    func photoURL(_ photo: Domain.Listing.Photo) async -> URL? {
        try? await repository.photoURL(photo)
    }

    func setStatus(_ status: Domain.Listing.Status) async {
        saveTask?.cancel()
        await save()
        guard let id = listing?.id.description else { return }
        do {
            listing = try await repository.setStatus(status, listingID: id)
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't work."
        }
    }

    // MARK: Sharing

    func shareLink() async {
        guard let id = listing?.id.rawValue else { return }
        do {
            shared = try await links.issue(.listing, for: id, lasting: 90 * 86_400)
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "The link couldn't be made."
        }
    }

    func makeFeed() async {
        do {
            feedURL = try await repository.newFeedURL()
            feedUnavailable = feedURL == nil
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "The feed couldn't be made."
        }
    }

    /// The ad as plain text, for sites that don't take a feed.
    var postingText: String {
        guard let listing else { return "" }
        var lines = [listing.title, ""]
        lines.append(listing.description)
        lines.append("")
        lines.append("Rent: \(listing.rent.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) a month")
        lines.append("\(listing.bedrooms == 0 ? "Studio" : "\(listing.bedrooms) bedroom") · \(listing.bathrooms) bath"
                     + (listing.squareFeet.map { " · \($0) sq ft" } ?? ""))
        lines.append(listing.availableOn.map { "Available \($0.formatted(date: .long, time: .omitted))" } ?? "Available now")
        if !listing.utilitiesIncluded.isEmpty { lines.append("Included: " + listing.utilitiesIncluded.joined(separator: ", ")) }
        if let parking = listing.parking, !parking.isEmpty { lines.append("Parking: \(parking)") }
        return lines.joined(separator: "\n")
    }
}

private extension UIImage {
    func resizedForListing() -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > 2000 else { return self }
        let scale = 2000 / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
