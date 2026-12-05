//
//  SupabaseVendorWorkRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Working with vendors. Adding a vendor is an insert (RLS:
//  managers only; the organization is stamped by the server). Invites,
//  claims, quotes, decisions and invoices go through server functions
//  that check who's asking (vendor_work migration).
//

import Foundation
import Supabase

@MainActor
final class SupabaseVendorWorkRepository: VendorWorkRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    private static func trade(_ category: TicketCategory) -> String {
        switch category {
        case .plumbing: "plumbing"
        case .electrical: "electrical"
        case .hvac: "hvac"
        case .appliance: "appliance"
        case .general: "general"
        }
    }

    func addVendor(_ draft: VendorDraft) async throws -> Vendor {
        if let problem = draft.problem { throw AppError.validation(problem) }
        struct Row: Encodable {
            let organization_id = "00000000-0000-0000-0000-000000000000"
            let company_name: String
            let contact_name: String?
            let email: String?
            let phone: String?
            let trades: [String]
            let handles_emergencies: Bool
        }
        struct Inserted: Decodable { let id: String }
        do {
            let inserted: Inserted = try await client.from("vendors").insert(Row(
                company_name: draft.company.trimmingCharacters(in: .whitespaces),
                contact_name: draft.contactName.isEmpty ? nil : draft.contactName,
                email: draft.email.isEmpty ? nil : draft.email, phone: draft.phone.isEmpty ? nil : draft.phone,
                trades: [Self.trade(draft.trade)], handles_emergencies: draft.handlesEmergencies))
                .select("id").single().execute().value
            return Vendor(id: inserted.id, name: draft.contactName.isEmpty ? draft.company : draft.contactName,
                          company: draft.company, specialty: draft.trade, rating: 0, completedJobs: 0, responseTime: "New")
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func inviteCode(vendorID: String) async throws -> String {
        struct Params: Encodable { let p_vendor_id: String }
        do { return try await client.rpc("invite_vendor", params: Params(p_vendor_id: vendorID)).execute().value }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func decide(quoteID: String, approve: Bool, note: String?) async throws {
        struct Params: Encodable { let p_id: String; let p_approve: Bool; let p_note: String? }
        do { try await client.rpc("decide_repair_quote", params: Params(p_id: quoteID, p_approve: approve, p_note: note)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func quotes(requestID: String) async throws -> [Domain.RepairQuote] {
        struct Row: Decodable {
            var quote: Domain.RepairQuote
            init(from decoder: Decoder) throws {
                quote = try Domain.RepairQuote(from: decoder)
                struct Name: Decodable { let company_name: String }
                enum Key: String, CodingKey { case vendors }
                let container = try decoder.container(keyedBy: Key.self)
                if let name = try container.decodeIfPresent(Name.self, forKey: .vendors) { quote.vendorName = name.company_name }
            }
        }
        do {
            let rows: [Row] = try await client.from(Domain.RepairQuote.tableName).select("*, vendors(company_name)")
                .eq("request_id", value: requestID).neq("status", value: "withdrawn")
                .order("created_at", ascending: false).execute().value
            return rows.map(\.quote)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func submitQuote(requestID: String, amount: Decimal, details: String) async throws {
        struct Params: Encodable { let p_request: String; let p_amount: Decimal; let p_details: String }
        do { try await client.rpc("submit_repair_quote", params: Params(p_request: requestID, p_amount: amount, p_details: details)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func submitInvoice(requestID: String, amount: Decimal) async throws {
        struct Params: Encodable { let p_request: String; let p_amount: Decimal }
        do { try await client.rpc("submit_repair_invoice", params: Params(p_request: requestID, p_amount: amount)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func claim(code: String) async throws {
        struct Params: Encodable { let p_code: String }
        do { try await client.rpc("claim_vendor_invite", params: Params(p_code: code)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }
}
