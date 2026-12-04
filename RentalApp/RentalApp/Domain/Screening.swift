//
//  Screening.swift
//  RentalApp (Purrperty)
//
//  Domain — Credit, criminal-record and tenant-record checks on one person
//  of an application, through a screening company (default Certn). The
//  applicant consents, and pays when they're paying, on the company's own
//  page. Table: supabase/migrations/20261209000100_screening.sql.
//

import Foundation

extension Domain {

    struct ScreeningRequest: Record, OrganizationScoped {

        typealias Subject = ScreeningRequest
        static let tableName = "screening_requests"
        static let bucket = "screening"

        let id: Identifier<ScreeningRequest>
        let organizationID: Identifier<Organization>
        let applicationID: Identifier<Application>
        let personID: Identifier<ApplicationPerson>
        var provider: String
        var checks: [Check]
        var payer: Payer
        var status: Status
        var inviteURL: URL?
        var results: [Result]
        var reportPath: String?
        var failure: String?
        var completedAt: Date?
        let createdAt: Date
        var updatedAt: Date

        enum Check: String, FallbackDecodable, CaseIterable, Identifiable {
            case credit, criminal
            case tenantRecords = "tenant_records"
            case unknown

            var id: String { rawValue }
            static let pickable: [Check] = [.credit, .criminal, .tenantRecords]

            var title: String {
                switch self {
                case .credit: "Credit report"
                case .criminal: "Criminal record check"
                case .tenantRecords: "Tenant records"
                case .unknown: "Check"
                }
            }

            var explanation: String {
                switch self {
                case .credit: "Their credit file from a Canadian credit bureau, with a score."
                case .criminal: "A search of Canadian criminal records."
                case .tenantRecords: "Past tenancy records, where the company has them."
                case .unknown: ""
                }
            }
        }

        enum Payer: String, FallbackDecodable, CaseIterable, Identifiable {
            case applicant, landlord, unknown
            var id: String { rawValue }
            var title: String {
                switch self {
                case .applicant: "The applicant"
                case .landlord: "You"
                case .unknown: "Unknown"
                }
            }
        }

        enum Status: String, FallbackDecodable {
            case requested, invited
            case inProgress = "in_progress"
            case actionNeeded = "action_needed"
            case complete, cancelled, failed, unknown

            var title: String {
                switch self {
                case .requested: "Asking"
                case .invited: "Waiting for their consent"
                case .inProgress: "In progress"
                case .actionNeeded: "Waiting on them"
                case .complete: "Done"
                case .cancelled: "Cancelled"
                case .failed: "Didn't go through"
                case .unknown: "Unknown"
                }
            }
            var isOpen: Bool { [.requested, .invited, .inProgress, .actionNeeded].contains(self) }
        }

        struct Result: Codable, Hashable, Sendable {
            var check: Check
            var outcome: Outcome
            var score: Int?
            var summary: String?

            enum Outcome: String, FallbackDecodable {
                case clear
                case recordsFound = "records_found"
                case review
                case notAvailable = "not_available"
                case unknown

                var title: String {
                    switch self {
                    case .clear: "Nothing found"
                    case .recordsFound: "Records found"
                    case .review: "Read the report"
                    case .notAvailable: "Not available"
                    case .unknown: "Unknown"
                    }
                }
            }
        }

        /// The company's name as people know it.
        var providerName: String { provider == "certn" ? "Certn" : provider.capitalized }

        enum CodingKeys: String, CodingKey {
            case id, provider, checks, payer, status, results, failure
            case organizationID = "organization_id"
            case applicationID = "application_id"
            case personID = "person_id"
            case inviteURL = "invite_url"
            case reportPath = "report_path"
            case completedAt = "completed_at"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}
