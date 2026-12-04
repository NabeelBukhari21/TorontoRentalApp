//
//  Insurance.swift
//  RentalApp (Purrperty)
//
//  Domain — Tenant insurance. A lease can require liability insurance
//  (Ontario's standard lease, section 11). The tenant hands in proof (or
//  buys a policy through the partner link, then hands it in); the landlord
//  accepts it or asks again. Expiry is tracked, with reminders.
//  Tables: supabase/migrations/20261214000100_tenant_insurance.sql.
//

import Foundation

extension Domain {

    struct TenantInsurancePolicy: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "tenant_insurance_policies"
        static let bucket = "tenant-insurance"

        let id: String
        let leaseID: String
        let tenantID: String
        var insurer: String
        var policyNumber: String?
        var liabilityAmount: Decimal?
        var startsOn: Date?
        var expiresOn: Date
        var filePath: String
        var status: Status
        var reviewNote: String?
        var reviewedAt: Date?
        let createdAt: Date

        enum Status: String, Domain.FallbackDecodable {
            case submitted, accepted, rejected, unknown
        }

        enum CodingKeys: String, CodingKey {
            case id, insurer, status
            case leaseID = "lease_id"
            case tenantID = "tenant_id"
            case policyNumber = "policy_number"
            case liabilityAmount = "liability_amount"
            case startsOn = "starts_on"
            case expiresOn = "expires_on"
            case filePath = "file_path"
            case reviewNote = "review_note"
            case reviewedAt = "reviewed_at"
            case createdAt = "created_at"
        }

        func isExpired(asOf date: Date = .now) -> Bool {
            Calendar.current.startOfDay(for: expiresOn) < Calendar.current.startOfDay(for: date)
        }
    }
}

/// Where each current lease stands. Mirrors the `insurance_compliance` view.
enum InsuranceState: String, Codable, Hashable, Sendable, CaseIterable {
    case missing, submitted, rejected, expiring, expired, ok, optional

    var title: String {
        switch self {
        case .missing: "Missing"
        case .submitted: "To check"
        case .rejected: "Asked again"
        case .expiring: "Ends soon"
        case .expired: "Ended"
        case .ok: "Covered"
        case .optional: "Not required"
        }
    }

    var symbol: String {
        switch self {
        case .missing, .expired: "exclamationmark.shield.fill"
        case .submitted: "doc.badge.clock"
        case .rejected: "arrow.uturn.backward.circle"
        case .expiring: "clock.badge.exclamationmark"
        case .ok: "checkmark.shield.fill"
        case .optional: "shield"
        }
    }

    /// Order on the landlord's list: what needs them first.
    var rank: Int {
        switch self {
        case .submitted: 0
        case .missing: 1
        case .expired: 2
        case .rejected: 3
        case .expiring: 4
        case .ok: 5
        case .optional: 6
        }
    }

    var needsAttention: Bool { rank <= 4 }

    /// Works out the state the same way the server's view does.
    static func of(required: Bool, policy: Domain.TenantInsurancePolicy?, asOf date: Date = .now) -> InsuranceState {
        guard let policy else { return required ? .missing : .optional }
        if policy.isExpired(asOf: date) { return .expired }
        switch policy.status {
        case .submitted: return .submitted
        case .rejected: return .rejected
        default: break
        }
        let soon = Calendar.current.date(byAdding: .day, value: 30, to: Calendar.current.startOfDay(for: date)) ?? date
        return policy.expiresOn <= soon ? .expiring : .ok
    }
}

/// One row of the landlord's insurance list.
struct InsuranceComplianceRow: Identifiable, Hashable, Sendable {
    var id: String { leaseID }
    let leaseID: String
    let tenantID: String
    let tenantName: String
    let unitLabel: String
    let propertyName: String
    var required: Bool
    var minLiability: Decimal?
    var policy: Domain.TenantInsurancePolicy?
    var state: InsuranceState
}

/// What the tenant's portal shows.
struct TenantInsuranceStatus: Codable, Hashable, Sendable {
    var leaseID: String
    var required: Bool
    var minLiability: Decimal?
    var policy: Domain.TenantInsurancePolicy?

    var state: InsuranceState { .of(required: required, policy: policy) }

    enum CodingKeys: String, CodingKey {
        case required, policy
        case leaseID = "lease_id"
        case minLiability = "min_liability"
    }
}

/// What the tenant hands in.
struct TenantInsuranceDraft: Sendable {
    var insurer = ""
    var policyNumber = ""
    var liability: Decimal? = 1_000_000
    var startsOn: Date = .now
    var expiresOn: Date = Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
    var file: Data?
    var fileName = ""
    var contentType = "application/pdf"

    var isReady: Bool {
        !insurer.trimmingCharacters(in: .whitespaces).isEmpty && file != nil && expiresOn > .now
    }
}

/// The partner links. Tenant insurance: APOLLO (chosen for Purrperty);
/// `PURRPERTY_TENANT_INSURANCE_URL` in Info overrides it, e.g. with a
/// partner referral link. Landlord insurance has no partner yet: the link
/// shows only when `PURRPERTY_LANDLORD_INSURANCE_URL` is set.
enum InsurancePartners {
    static let tenantPartnerName = "APOLLO"

    static var tenantQuoteURL: URL? {
        configured("PURRPERTY_TENANT_INSURANCE_URL") ?? URL(string: "https://apollocover.com/tenant-insurance/ontario-tenant-insurance")
    }

    static var landlordQuoteURL: URL? { configured("PURRPERTY_LANDLORD_INSURANCE_URL") }

    private static func configured(_ key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme == "https" else { return nil }
        return url
    }

    /// Common liability amounts, for the landlord's minimum.
    static let liabilityChoices: [Decimal] = [1_000_000, 2_000_000]
}
