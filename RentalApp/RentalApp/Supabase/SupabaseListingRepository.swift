//
//  SupabaseListingRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Listings. Staff only, through RLS. Photos in the private
//  listing-photos bucket; the public page and the feed get signed links
//  from the server.
//

import Foundation
import Supabase

@MainActor
final class SupabaseListingRepository: ListingRepositoryProtocol {

    private let client: SupabaseClient
    private let functionsURL: URL?
    private static let bucket = "listing-photos"

    /// `functionsURL`: <project>/functions/v1, for the feed address.
    init(client: SupabaseClient, functionsURL: URL?) {
        self.client = client
        self.functionsURL = functionsURL
    }

    func listings() async throws -> [Domain.Listing] {
        do {
            return try await client.from(Domain.Listing.tableName).select()
                .is("deleted_at", value: nil).order("updated_at", ascending: false).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func openListing(unitID: String) async throws -> Domain.Listing? {
        do {
            let rows: [Domain.Listing] = try await client.from(Domain.Listing.tableName).select()
                .eq("unit_id", value: unitID).in("status", values: ["draft", "live", "paused"])
                .is("deleted_at", value: nil).limit(1).execute().value
            return rows.first
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    private struct UnitRow: Decodable {
        let property_id: String
        let bedrooms: Int
        let bathrooms: Decimal
        let square_feet: Int?
        let market_rent: Decimal
    }

    private struct NewListing: Encodable {
        let property_id: String
        let unit_id: String
        let title: String
        let rent: Decimal
        let bedrooms: Int
        let bathrooms: Decimal
        let square_feet: Int?
    }

    func startListing(unitID: String) async throws -> Domain.Listing {
        if let open = try await openListing(unitID: unitID) { return open }
        do {
            let unit: UnitRow = try await client.from("units")
                .select("property_id, bedrooms, bathrooms, square_feet, market_rent")
                .eq("id", value: unitID).single().execute().value
            return try await client.from(Domain.Listing.tableName)
                .insert(NewListing(property_id: unit.property_id, unit_id: unitID, title: "New listing",
                                   rent: max(unit.market_rent, 1), bedrooms: unit.bedrooms,
                                   bathrooms: unit.bathrooms, square_feet: unit.square_feet))
                .select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    private struct Patch: Encodable {
        let title: String
        let description: String
        let rent: Decimal
        let available_on: String?
        let bedrooms: Int
        let bathrooms: Decimal
        let square_feet: Int?
        let features: [String]
        let utilities_included: [String]
        let parking: String?
        let pets_note: String?
        let show_unit_number: Bool
        let photos: [Domain.Listing.Photo]
        let in_feed: Bool
        let needs_move_in_by: String?
        let allows_smoking: Bool
        let max_occupants: Int?
        let accepts_applications: Bool
        let application_questions: [Domain.ApplicationQuestion]
        let wants_references: Int
    }

    func save(_ listing: Domain.Listing) async throws -> Domain.Listing {
        let patch = Patch(
            title: listing.title.trimmingCharacters(in: .whitespacesAndNewlines), description: listing.description,
            rent: listing.rent, available_on: listing.availableOn.map(SupabaseCoding.dateOnlyString),
            bedrooms: listing.bedrooms, bathrooms: listing.bathrooms, square_feet: listing.squareFeet,
            features: listing.features, utilities_included: listing.utilitiesIncluded, parking: listing.parking,
            pets_note: listing.petsNote, show_unit_number: listing.showUnitNumber, photos: listing.photos,
            in_feed: listing.inFeed, needs_move_in_by: listing.needsMoveInBy.map(SupabaseCoding.dateOnlyString),
            allows_smoking: listing.allowsSmoking ?? false, max_occupants: listing.maxOccupants,
            accepts_applications: listing.takesApplications, application_questions: listing.questions,
            wants_references: listing.referencesWanted)
        do {
            return try await client.from(Domain.Listing.tableName).update(patch)
                .eq("id", value: listing.id.description).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func setStatus(_ status: Domain.Listing.Status, listingID: String) async throws -> Domain.Listing {
        do {
            return try await client.from(Domain.Listing.tableName).update(["status": status.rawValue])
                .eq("id", value: listingID).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func addPhoto(_ jpeg: Data, listingID: String) async throws -> Domain.Listing.Photo {
        do {
            struct Org: Decodable { let organization_id: String }
            let row: Org = try await client.from(Domain.Listing.tableName).select("organization_id")
                .eq("id", value: listingID).single().execute().value
            let path = "\(row.organization_id.lowercased())/\(listingID.lowercased())/\(UUID().uuidString.prefix(8).lowercased()).jpg"
            try await client.storage.from(Self.bucket).upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
            return Domain.Listing.Photo(path: path)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func photoURL(_ photo: Domain.Listing.Photo) async throws -> URL {
        do {
            return try await client.storage.from(Self.bucket).createSignedURL(path: photo.path, expiresIn: 600)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func newFeedURL() async throws -> URL? {
        guard let functionsURL else { return nil }
        do {
            let token: String = try await client.rpc("issue_listing_feed").execute().value
            var parts = URLComponents(url: functionsURL.appending(path: "listing-feed"), resolvingAgainstBaseURL: false)
            parts?.queryItems = [URLQueryItem(name: "t", value: token)]
            return parts?.url
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
