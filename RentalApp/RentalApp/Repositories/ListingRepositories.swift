//
//  ListingRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Listings on the demo backend. A new draft starts from
//  the unit's own facts; the demo seeds live listings for two vacant units.
//  The same rule as the server: one open listing per unit.
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryListingRepository: ListingRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "listings.saved") private var saved: [Domain.Listing] = []
    @ObservationIgnored @WorkspaceLocal(saved: "listings.seeded") private var seeded = false

    func listings() async throws -> [Domain.Listing] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        return saved.filter { $0.deletedAt == nil }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func openListing(unitID: String) async throws -> Domain.Listing? {
        seedIfNeeded()
        return saved.first { $0.unitID.description == unitID && $0.status.isOpen && $0.deletedAt == nil }
    }

    func startListing(unitID: String) async throws -> Domain.Listing {
        try await SimulatedLatency.wait(.write)
        if let open = try await openListing(unitID: unitID) { return open }
        guard let listing = Self.draft(unitID: unitID, in: FakeBackend.shared) else { throw AppError.notFound("Unit") }
        saved.append(listing)
        return listing
    }

    func save(_ listing: Domain.Listing) async throws -> Domain.Listing {
        try await SimulatedLatency.wait(.write)
        let title = listing.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...120).contains(title.count) else { throw AppError.validation("Give the listing a title.") }
        guard listing.rent > 0 else { throw AppError.validation("Add the rent.") }
        var listing = listing
        listing.title = title
        listing.updatedAt = .now
        store(listing)
        return listing
    }

    func setStatus(_ status: Domain.Listing.Status, listingID: String) async throws -> Domain.Listing {
        try await SimulatedLatency.wait(.write)
        guard var listing = saved.first(where: { $0.id.description == listingID }) else { throw AppError.notFound("Listing") }
        listing.status = status
        if status == .live, listing.publishedAt == nil { listing.publishedAt = .now }
        if status == .leased, listing.leasedAt == nil { listing.leasedAt = .now }
        listing.updatedAt = .now
        store(listing)
        return listing
    }

    func addPhoto(_ jpeg: Data, listingID: String) async throws -> Domain.Listing.Photo {
        let name = "\(UUID().uuidString.prefix(8).lowercased()).jpg"
        let path = "local/\(listingID)/\(name)"
        let url = Self.folder.appending(path: "\(listingID)/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: url, options: .atomic)
        return Domain.Listing.Photo(path: path)
    }

    func photoURL(_ photo: Domain.Listing.Photo) async throws -> URL {
        let url = Self.folder.appending(path: photo.path.replacingOccurrences(of: "local/", with: ""))
        guard FileManager.default.fileExists(atPath: url.path) else { throw AppError.notFound("Photo") }
        return url
    }

    func newFeedURL() async throws -> URL? { nil }

    // MARK: Storage

    private func store(_ listing: Domain.Listing) {
        saved.removeAll { $0.id == listing.id }
        saved.append(listing)
    }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "ListingPhotos", directoryHint: .isDirectory)
    }

    // MARK: Drafts

    /// A draft from what Purrperty knows about the unit.
    static func draft(unitID: String, in backend: FakeBackend) -> Domain.Listing? {
        guard let unit = backend.units.first(where: { $0.id.description == unitID }) else { return nil }
        let amenities = unit.amenities
        var features: [String] = []
        if amenities.contains(.inSuiteLaundry) { features.append("In-suite laundry") }
        if amenities.contains(.dishwasher) { features.append("Dishwasher") }
        if amenities.contains(.airConditioning) { features.append("Air conditioning") }
        if amenities.contains(.balcony) { features.append("Balcony") }
        if amenities.contains(.storage) { features.append("Storage locker") }
        if amenities.contains(.furnished) { features.append("Furnished") }
        let now = Date.now
        return Domain.Listing(
            id: .init(), organizationID: backend.organization.id, propertyID: unit.propertyID, unitID: unit.id,
            status: .draft, title: "", description: "", rent: unit.marketRent.amount,
            availableOn: Calendar.current.date(byAdding: .day, value: 30, to: now).map { Calendar.current.startOfDay(for: $0) },
            bedrooms: unit.bedrooms, bathrooms: unit.bathrooms, squareFeet: unit.squareFeet,
            features: features, utilitiesIncluded: ["Water"],
            parking: amenities.contains(.parking) ? "One outdoor spot available" : nil,
            petsNote: amenities.contains(.petFriendly) ? "Pets welcome." : nil,
            showUnitNumber: false, photos: [], inFeed: true, publishedAt: nil, leasedAt: nil, viewCount: 0,
            createdAt: now, updatedAt: now, deletedAt: nil
        )
    }

    /// Two live listings for vacant demo units, so the page has something.
    private func seedIfNeeded() {
        guard !seeded, FakeBackend.workspace == .demo else { return }
        seeded = true
        let backend = FakeBackend.shared
        let vacant = backend.units.filter { $0.status == .vacant }.prefix(2)
        for (index, unit) in vacant.enumerated() {
            guard var listing = Self.draft(unitID: unit.id.description, in: backend),
                  let property = backend.properties.first(where: { $0.id == unit.propertyID }) else { continue }
            let facts = ListingFacts(
                propertyName: property.name, neighbourhood: property.neighborhood ?? "", city: property.address.city,
                bedrooms: listing.bedrooms, bathrooms: listing.bathrooms, squareFeet: listing.squareFeet, rent: listing.rent,
                availableOn: listing.availableOn, features: listing.features, utilitiesIncluded: listing.utilitiesIncluded,
                parking: listing.parking, petsNote: listing.petsNote)
            listing.title = TemplateListingWriter.title(facts)
            listing.description = TemplateListingWriter.description(facts)
            listing.status = .live
            listing.publishedAt = Date.now.addingTimeInterval(-Double(index * 6 + 4) * 86_400)
            listing.viewCount = [38, 12][index]
            saved.append(listing)
        }
    }
}
