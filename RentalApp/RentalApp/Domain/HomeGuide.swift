//
//  HomeGuide.swift
//  RentalApp (Purrperty)
//
//  Domain — The welcome guide for a building and its units: Wi-Fi,
//  appliances, garbage day, rules, who to call. Tenants read it in their
//  portal and ask Purr about it.
//
//  Tables: supabase/migrations/20261202000100_home_guide.sql. A tenant sees
//  their building's and unit's entries only while their lease is current.
//

import Foundation

// MARK: - Entry

extension Domain {

    struct HomeGuideEntry: Record, OrganizationScoped, SoftDeletable {

        typealias Subject = HomeGuideEntry
        static let tableName = "home_guide_entries"

        let id: Identifier<HomeGuideEntry>
        let organizationID: Identifier<Organization>
        let propertyID: Identifier<Property>
        /// Nil: shared by the whole building.
        var unitID: Identifier<Unit>?
        var section: Section
        var title: String
        var body: String
        /// Passwords, door codes. Shown masked, and never sent to an AI
        /// provider (the server leaves them out of the context).
        var isPrivate: Bool
        var position: Int
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        var isShared: Bool { unitID == nil }

        enum Section: String, FallbackDecodable, CaseIterable, Identifiable {
            case welcome
            case internet
            case appliances
            case garbage
            case utilities
            case parking
            case rules
            case emergency
            case contacts
            case moveOut = "move_out"
            case other
            case unknown

            var id: String { rawValue }

            /// Every section a landlord can pick, in reading order.
            static let ordered: [Section] = [
                .welcome, .emergency, .internet, .garbage, .appliances, .utilities,
                .parking, .rules, .contacts, .moveOut, .other
            ]

            var title: String {
                switch self {
                case .welcome: "Welcome"
                case .internet: "Internet"
                case .appliances: "Appliances"
                case .garbage: "Garbage and recycling"
                case .utilities: "Utilities"
                case .parking: "Parking"
                case .rules: "Building rules"
                case .emergency: "Emergencies"
                case .contacts: "Who to call"
                case .moveOut: "Moving out"
                case .other, .unknown: "Other"
                }
            }

            var symbol: String {
                switch self {
                case .welcome: "hand.wave.fill"
                case .internet: "wifi"
                case .appliances: "washer.fill"
                case .garbage: "trash.fill"
                case .utilities: "bolt.fill"
                case .parking: "car.fill"
                case .rules: "list.bullet.clipboard.fill"
                case .emergency: "light.beacon.max.fill"
                case .contacts: "phone.fill"
                case .moveOut: "shippingbox.fill"
                case .other, .unknown: "square.grid.2x2.fill"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, section, title, body, position
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case unitID = "unit_id"
            case isPrivate = "is_private"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }
}

// MARK: - Question

extension Domain {

    /// Something a tenant asked Purr. Unanswered ones reach the landlord,
    /// who can add the answer to the guide.
    struct HomeGuideQuestion: Record, OrganizationScoped {

        typealias Subject = HomeGuideQuestion
        static let tableName = "home_guide_questions"

        let id: Identifier<HomeGuideQuestion>
        let organizationID: Identifier<Organization>
        let propertyID: Identifier<Property>
        let unitID: Identifier<Unit>?
        let tenantID: Identifier<Tenant>?
        let question: String
        let answeredEntryID: Identifier<HomeGuideEntry>?
        var status: Status
        let createdAt: Date
        var updatedAt: Date

        enum Status: String, FallbackDecodable, CaseIterable {
            case answered
            /// The guide had no answer; the landlord should see it.
            case forwarded
            case addedToGuide = "added_to_guide"
            case dismissed
            case unknown

            var needsLandlord: Bool { self == .forwarded }
        }

        enum CodingKeys: String, CodingKey {
            case id, question, status
            case organizationID = "organization_id"
            case propertyID = "property_id"
            case unitID = "unit_id"
            case tenantID = "tenant_id"
            case answeredEntryID = "answered_entry_id"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}
