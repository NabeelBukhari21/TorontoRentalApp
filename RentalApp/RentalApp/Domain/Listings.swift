//
//  Listings.swift
//  RentalApp (Purrperty)
//
//  Domain — A listing advertises a vacant unit. Table:
//  supabase/migrations/20261205000100_listings.sql.
//

import Foundation

extension Domain {

    struct Listing: Record, OrganizationScoped, SoftDeletable {

        typealias Subject = Listing
        static let tableName = "listings"

        let id: Identifier<Listing>
        let organizationID: Identifier<Organization>
        let propertyID: Identifier<Property>
        let unitID: Identifier<Unit>
        var status: Status
        var title: String
        var description: String
        var rent: Decimal
        var availableOn: Date?
        var bedrooms: Int
        var bathrooms: Decimal
        var squareFeet: Int?
        var features: [String]
        var utilitiesIncluded: [String]
        var parking: String?
        var petsNote: String?
        var showUnitNumber: Bool
        var photos: [Photo]
        var inFeed: Bool
        var publishedAt: Date?
        var leasedAt: Date?
        var viewCount: Int
        // What the landlord needs, shown next to each lead's answers.
        var needsMoveInBy: Date?
        var allowsSmoking: Bool?
        /// From fire and building code occupancy limits, not a preference.
        var maxOccupants: Int?
        // Applications (step 9). Optional so listings saved before still
        // load; read them through takesApplications, questions and
        // referencesWanted.
        var acceptsApplications: Bool?
        var applicationQuestions: [ApplicationQuestion]?
        var wantsReferences: Int?
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        struct Photo: Codable, Hashable, Sendable, Identifiable {
            /// listing-photos/<org>/<listing>/<file>
            var path: String
            var caption: String?
            var id: String { path }
        }

        enum Status: String, FallbackDecodable, CaseIterable {
            case draft, live, paused, leased, unknown

            var title: String {
                switch self {
                case .draft: "Draft"
                case .live: "Live"
                case .paused: "Paused"
                case .leased: "Rented"
                case .unknown: "Unknown"
                }
            }
            var isOpen: Bool { self == .draft || self == .live || self == .paused }
        }

        /// Days since it went live, while it's live.
        func daysOnMarket(asOf date: Date = .now) -> Int? {
            guard status == .live, let publishedAt else { return nil }
            return max(0, Calendar.current.dateComponents([.day], from: publishedAt, to: date).day ?? 0)
        }

        enum CodingKeys: String, CodingKey {
            case id, status, title, description, rent, bedrooms, bathrooms, features, parking, photos
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case unitID = "unit_id"
            case availableOn = "available_on"
            case squareFeet = "square_feet"
            case utilitiesIncluded = "utilities_included"
            case petsNote = "pets_note"
            case showUnitNumber = "show_unit_number"
            case inFeed = "in_feed"
            case publishedAt = "published_at"
            case leasedAt = "leased_at"
            case viewCount = "view_count"
            case needsMoveInBy = "needs_move_in_by"
            case allowsSmoking = "allows_smoking"
            case maxOccupants = "max_occupants"
            case acceptsApplications = "accepts_applications"
            case applicationQuestions = "application_questions"
            case wantsReferences = "wants_references"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }
}
