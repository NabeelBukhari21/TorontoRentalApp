//
//  Signatures.swift
//  RentalApp (Purrperty)
//
//  Domain — E-signatures: an envelope holds one PDF and its signers, in
//  order; every step is an event in an append-only history. When everyone
//  has signed, the server seals the PDF with a signatures page and a
//  certificate (supabase/functions/_shared/seal.ts).
//
//  Tables: supabase/migrations/20261204000100_esignatures.sql.
//

import Foundation

// MARK: - Envelope

extension Domain {

    struct SignatureEnvelope: Record, OrganizationScoped {

        typealias Subject = SignatureEnvelope
        static let tableName = "signature_envelopes"

        let id: Identifier<SignatureEnvelope>
        let organizationID: Identifier<Organization>
        var title: String
        var message: String?
        var status: Status
        var documentPath: String?
        var documentSHA256: String?
        var sealedPath: String?
        var sealedSHA256: String?
        /// What it's about, e.g. `lease` and the lease's id.
        var subjectKind: String?
        var subjectID: UUID?
        var reminderEveryDays: Int
        let createdBy: Identifier<User>?
        var sentAt: Date?
        var completedAt: Date?
        var voidedAt: Date?
        var voidReason: String?
        let createdAt: Date
        var updatedAt: Date

        enum Status: String, FallbackDecodable, CaseIterable {
            case draft
            case sent
            /// Everyone signed; the seal is being added.
            case signed
            case completed
            case declined
            case voided
            case unknown

            var title: String {
                switch self {
                case .draft: "Draft"
                case .sent: "Out for signature"
                case .signed: "Sealing"
                case .completed: "Signed"
                case .declined: "Declined"
                case .voided: "Voided"
                case .unknown: "Unknown"
                }
            }

            var isOpen: Bool { self == .sent }
        }

        enum CodingKeys: String, CodingKey {
            case id, title, message, status
            case organizationID = "organization_id"
            case documentPath = "document_path"
            case documentSHA256 = "document_sha256"
            case sealedPath = "sealed_path"
            case sealedSHA256 = "sealed_sha256"
            case subjectKind = "subject_kind"
            case subjectID = "subject_id"
            case reminderEveryDays = "reminder_every_days"
            case createdBy = "created_by"
            case sentAt = "sent_at"
            case completedAt = "completed_at"
            case voidedAt = "voided_at"
            case voidReason = "void_reason"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}

// MARK: - Signer

extension Domain {

    /// One person who signs. The drawn signature itself (a PNG) stays on the
    /// server and in the sealed PDF; the app never needs to read it back.
    struct SignatureSigner: Record, OrganizationScoped {

        typealias Subject = SignatureSigner
        static let tableName = "signature_signers"
        /// Every column but the signature image.
        static let columns = """
            id, organization_id, envelope_id, position, name, email, role, tenant_id, user_id, status, \
            viewed_at, signed_at, typed_name, consent_at, signed_ip, decline_reason, last_reminded_at, \
            reminder_count, created_at, updated_at
            """

        let id: Identifier<SignatureSigner>
        let organizationID: Identifier<Organization>
        let envelopeID: Identifier<SignatureEnvelope>
        var position: Int
        var name: String
        var email: String?
        var role: Role
        var tenantID: Identifier<Tenant>?
        var userID: Identifier<User>?
        var status: Status
        var viewedAt: Date?
        var signedAt: Date?
        var typedName: String?
        var consentAt: Date?
        var signedIP: String?
        var declineReason: String?
        var lastRemindedAt: Date?
        var reminderCount: Int
        let createdAt: Date
        var updatedAt: Date

        enum Role: String, FallbackDecodable, CaseIterable, Identifiable {
            case landlord, tenant, guarantor, witness, other, unknown

            var id: String { rawValue }
            var title: String {
                switch self {
                case .landlord: "Landlord"
                case .tenant: "Tenant"
                case .guarantor: "Guarantor"
                case .witness: "Witness"
                case .other, .unknown: "Signer"
                }
            }
        }

        enum Status: String, FallbackDecodable, CaseIterable {
            case pending, viewed, signed, declined, unknown

            var isDone: Bool { self == .signed || self == .declined }
        }

        enum CodingKeys: String, CodingKey {
            case id, position, name, email, role, status
            case organizationID = "organization_id"
            case envelopeID = "envelope_id"
            case tenantID = "tenant_id"
            case userID = "user_id"
            case viewedAt = "viewed_at"
            case signedAt = "signed_at"
            case typedName = "typed_name"
            case consentAt = "consent_at"
            case signedIP = "signed_ip"
            case declineReason = "decline_reason"
            case lastRemindedAt = "last_reminded_at"
            case reminderCount = "reminder_count"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
}

// MARK: - Event

extension Domain {

    /// One line of an envelope's history. Append-only on the server.
    struct SignatureEvent: Codable, Hashable, Sendable, Identifiable {

        static let tableName = "signature_events"

        let id: UUID
        let envelopeID: Identifier<SignatureEnvelope>
        let signerID: Identifier<SignatureSigner>?
        let kind: Kind
        let at: Date
        let actorName: String?
        let ip: String?
        let detail: String?

        enum Kind: String, FallbackDecodable, CaseIterable {
            case created, sent, viewed, signed, declined, reminded, voided, sealed
            case sealFailed = "seal_failed"
            case unknown

            var title: String {
                switch self {
                case .created: "Created"
                case .sent: "Sent for signature"
                case .viewed: "Opened"
                case .signed: "Signed"
                case .declined: "Declined"
                case .reminded: "Reminder sent"
                case .voided: "Voided"
                case .sealed: "Sealed"
                case .sealFailed: "Seal failed"
                case .unknown: "Event"
                }
            }

            var symbol: String {
                switch self {
                case .created: "doc.badge.plus"
                case .sent: "paperplane.fill"
                case .viewed: "eye.fill"
                case .signed: "signature"
                case .declined: "xmark.octagon.fill"
                case .reminded: "bell.fill"
                case .voided: "trash.fill"
                case .sealed: "checkmark.seal.fill"
                case .sealFailed: "exclamationmark.triangle.fill"
                case .unknown: "circle.fill"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, kind, at, ip, detail
            case envelopeID = "envelope_id"
            case signerID = "signer_id"
            case actorName = "actor_name"
        }
    }
}
