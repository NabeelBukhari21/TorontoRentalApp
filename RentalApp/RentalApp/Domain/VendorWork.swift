//
//  VendorWork.swift
//  RentalApp (Purrperty)
//
//  Domain — Working with vendors: the directory, portal invites, quotes
//  and the final cost. Tables: supabase/migrations/20261215000100_vendor_work.sql.
//

import Foundation

extension Domain {

    struct RepairQuote: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "repair_quotes"

        let id: String
        let requestID: String
        let vendorID: String
        var vendorName: String?
        var amount: Decimal
        var details: String?
        var status: Status
        var decisionNote: String?
        let createdAt: Date

        enum Status: String, Domain.FallbackDecodable {
            case pending, approved, declined, withdrawn, unknown
            var title: String {
                switch self {
                case .pending: "Waiting for approval"
                case .approved: "Approved"
                case .declined: "Declined"
                case .withdrawn: "Replaced"
                case .unknown: "Quote"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, amount, details, status
            case requestID = "request_id"
            case vendorID = "vendor_id"
            case vendorName = "vendor_name"
            case decisionNote = "decision_note"
            case createdAt = "created_at"
        }
    }
}

/// A new vendor for the directory.
struct VendorDraft: Sendable, Equatable {
    var company = ""
    var contactName = ""
    var email = ""
    var phone = ""
    var trade: TicketCategory = .general
    var handlesEmergencies = false

    var problem: String? {
        if company.trimmingCharacters(in: .whitespaces).count < 2 { return "Add the company's name." }
        let email = email.trimmingCharacters(in: .whitespaces)
        if !email.isEmpty && !email.contains("@") { return "Check the email address." }
        return nil
    }
}
