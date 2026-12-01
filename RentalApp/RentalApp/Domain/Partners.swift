//
//  Partners.swift
//  RentalApp (Purrperty)
//
//  Domain — Outside companies an organization uses, and share links for
//  people who don't have the app.
//
//  Both tables are written only by the server (Edge Functions and
//  security-definer functions). The app reads them; see
//  `supabase/migrations/20261201000100_partners_and_public_links.sql`.
//

import Foundation

// MARK: - Partner connection

extension Domain {

    /// Which provider an organization uses for one capability, and whether
    /// the provider has confirmed the connection.
    struct PartnerConnection: Record, OrganizationScoped {

        typealias Subject = PartnerConnection
        static let tableName = "partner_connections"

        let id: Identifier<PartnerConnection>
        let organizationID: Identifier<Organization>
        let kind: Kind
        /// The provider's short id, e.g. `stripe`, `certn`, `twilio`.
        let provider: String
        let status: Status
        /// The provider's id for this organization's account. Not a secret.
        let externalAccountID: String?
        let lastError: String?
        let connectedAt: Date?
        let createdAt: Date
        let updatedAt: Date

        enum Kind: String, FallbackDecodable, CaseIterable {
            case payments
            case screening
            case documentVerification = "document_verification"
            case listingFeeds = "listing_feeds"
            case telephony
            case email
            case bankFeeds = "bank_feeds"
            case rentReporting = "rent_reporting"
            case insurance
            case unknown
        }

        enum Status: String, FallbackDecodable, CaseIterable {
            case notConnected = "not_connected"
            case pending
            case connected
            case error
            case disconnected
            case unknown
        }

        enum CodingKeys: String, CodingKey {
            case id, kind, provider, status
            case organizationID = "organization_id"
            case externalAccountID = "external_account_id"
            case lastError = "last_error"
            case connectedAt = "connected_at"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}

// MARK: - Public link

extension Domain {

    /// A share link for someone without the app. The token itself is never
    /// stored, only its hash; this row is what staff see in "shared links".
    struct PublicLink: Record, OrganizationScoped {

        typealias Subject = PublicLink
        static let tableName = "public_links"

        let id: Identifier<PublicLink>
        let organizationID: Identifier<Organization>
        let kind: Kind
        /// The listing, application, envelope… the link opens. Its type
        /// depends on `kind`, so it's a bare UUID here.
        let subjectID: UUID
        let createdBy: Identifier<User>?
        let expiresAt: Date?
        let revokedAt: Date?
        let lastOpenedAt: Date?
        let openCount: Int
        let createdAt: Date
        let updatedAt: Date

        enum Kind: String, FallbackDecodable, CaseIterable {
            case listing
            case application
            case showing
            case signing
            case inspection
            case unknown
        }

        /// Usable right now: not revoked and not expired.
        func isLive(at date: Date = .now) -> Bool {
            revokedAt == nil && (expiresAt.map { $0 > date } ?? true)
        }

        enum CodingKeys: String, CodingKey {
            case id, kind
            case organizationID = "organization_id"
            case subjectID = "subject_id"
            case createdBy = "created_by"
            case expiresAt = "expires_at"
            case revokedAt = "revoked_at"
            case lastOpenedAt = "last_opened_at"
            case openCount = "open_count"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}
