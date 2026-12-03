//
//  Showings.swift
//  RentalApp (Purrperty)
//
//  Domain — Viewing times for a listing, and who booked them. Tables:
//  supabase/migrations/20261207000100_showings.sql.
//

import Foundation

extension Domain {

    /// A time people can come and see a listing.
    struct ShowingSlot: Record, OrganizationScoped {

        typealias Subject = ShowingSlot
        static let tableName = "showing_slots"

        let id: Identifier<ShowingSlot>
        let organizationID: Identifier<Organization>
        let listingID: Identifier<Listing>
        var startsAt: Date
        var endsAt: Date
        /// 1 is one-on-one; more is a group viewing.
        var capacity: Int
        var status: Status
        /// Shown to people who book, e.g. "Buzz 204".
        var visitorNote: String?
        /// Someone lives there now. Set by the server from the unit's lease.
        var occupied: Bool
        /// Staff confirmed the tenancy is ending (RTA s.26(3)(a)).
        var tenancyEnding: Bool
        /// When the current tenant was told (s.26(3)(c)).
        var tenantInformedAt: Date?
        let createdAt: Date
        var updatedAt: Date

        enum Status: String, FallbackDecodable, CaseIterable {
            case open, cancelled, unknown
        }

        var isGroup: Bool { capacity > 1 }
        var isUpcoming: Bool { status == .open && endsAt > .now }
        /// The current tenant still needs to be told.
        var needsTenantInformed: Bool { occupied && status == .open && tenantInformedAt == nil && endsAt > .now }

        enum CodingKeys: String, CodingKey {
            case id, capacity, status, occupied
            case organizationID = "organization_id"
            case listingID = "listing_id"
            case startsAt = "starts_at"
            case endsAt = "ends_at"
            case visitorNote = "visitor_note"
            case tenancyEnding = "tenancy_ending"
            case tenantInformedAt = "tenant_informed_at"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }

    /// Someone's seat at a viewing.
    struct ShowingBooking: Record, OrganizationScoped {

        typealias Subject = ShowingBooking
        static let tableName = "showing_bookings"

        let id: Identifier<ShowingBooking>
        let organizationID: Identifier<Organization>
        let slotID: Identifier<ShowingSlot>
        var leadID: Identifier<Lead>?
        var name: String
        var email: String?
        var phone: String?
        var status: Status
        var checkedInAt: Date?
        var remindedAt: Date?
        let createdAt: Date
        var updatedAt: Date

        enum Status: String, FallbackDecodable, CaseIterable {
            case booked, cancelled, attended
            case noShow = "no_show"
            case unknown

            var title: String {
                switch self {
                case .booked: "Booked"
                case .cancelled: "Cancelled"
                case .attended: "Came"
                case .noShow: "No-show"
                case .unknown: "Unknown"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, name, email, phone, status
            case organizationID = "organization_id"
            case slotID = "slot_id"
            case leadID = "lead_id"
            case checkedInAt = "checked_in_at"
            case remindedAt = "reminded_at"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}

/// What a new viewing time needs. The server stamps the rest.
struct NewShowingSlot: Equatable, Sendable {
    var listingID: String
    var startsAt: Date
    var endsAt: Date
    var capacity: Int
    var visitorNote: String?
    var tenancyEnding: Bool
}

/// Who lives in a listing's unit now, for the s.26(3) rules and the
/// message to them.
struct ShowingOccupancy: Equatable, Sendable {
    let tenantID: String
    let tenantName: String
    /// The lease's end date, when it has one.
    let leaseEnds: Date?
}
