//
//  RentReporting.swift
//  RentalApp (Purrperty)
//
//  Domain — Rent reporting: on-time rent can help a tenant build credit.
//  Positive only (Purrperty sends only months paid in full by the due
//  date), the tenant's own choice, and they can stop at any time. The
//  landlord offers it by connecting the provider (default FrontLobby).
//  Tables: supabase/migrations/20261213000100_rent_reporting.sql.
//

import Foundation

/// The wording a tenant agrees to. Its version must match the server's
/// `rent_reporting_consent_version()`; new wording means a new version.
enum RentReportingConsent {
    static let version = "2026-12-v1"

    static let points: [String] = [
        "Each month you pay your rent in full by the due date, Purrperty sends that month to FrontLobby, which reports it to Equifax, TransUnion and Landlord Credit Bureau.",
        "Purrperty never sends a late, partial or missed month.",
        "What's sent: your name and email, your rental address, the month, the rent, the due date and the date you paid.",
        "FrontLobby will ask you to verify your identity and confirm on its own page once.",
        "It's free and optional, and you can stop any time. Months already sent stay on your credit file.",
    ]
}

/// What the tenant's portal shows.
struct TenantRentReporting: Codable, Hashable, Sendable {
    /// The landlord's provider, or nil when they don't offer it.
    var provider: String?
    var consentVersion: String
    var enrollment: Enrollment?
    var monthsSent: Int
    var lastMonthSent: Date?

    struct Enrollment: Codable, Hashable, Sendable {
        var id: String
        var consentedAt: Date
        var provider: String

        enum CodingKeys: String, CodingKey {
            case id, provider
            case consentedAt = "consented_at"
        }
    }

    var isOffered: Bool { provider != nil }
    var providerName: String {
        PartnerCatalog.provider(id: provider ?? enrollment?.provider ?? "frontlobby", kind: .rentReporting).name
    }

    enum CodingKeys: String, CodingKey {
        case provider, enrollment
        case consentVersion = "consent_version"
        case monthsSent = "months_sent"
        case lastMonthSent = "last_month_sent"
    }
}

/// What the landlord sees: whether it's offered, and who opted in.
struct RentReportingOverview: Hashable, Sendable {
    var isConnected: Bool
    /// Their account with the provider. Not a secret.
    var account: String?
    var enrolled: [EnrolledTenant]
    var monthsSent: Int

    struct EnrolledTenant: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let since: Date
    }

    static let off = RentReportingOverview(isConnected: false, account: nil, enrolled: [], monthsSent: 0)
}
