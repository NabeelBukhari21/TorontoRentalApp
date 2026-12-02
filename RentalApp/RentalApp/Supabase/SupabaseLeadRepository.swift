//
//  SupabaseLeadRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Leads. Staff of the organization only (RLS). Leads from the
//  public page and phone numbers are written by the server.
//

import Foundation
import Supabase

@MainActor
final class SupabaseLeadRepository: LeadRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    func leads(listingID: String?) async throws -> [Domain.Lead] {
        do {
            var query = client.from(Domain.Lead.tableName).select().is("deleted_at", value: nil)
            if let listingID { query = query.eq("listing_id", value: listingID) }
            return try await query.order("created_at", ascending: false).limit(200).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func setStatus(_ status: Domain.Lead.Status, note: String?, leadID: String) async throws -> Domain.Lead {
        struct Patch: Encodable { let status: String; let status_note: String? }
        do {
            return try await client.from(Domain.Lead.tableName)
                .update(Patch(status: status.rawValue, status_note: note))
                .eq("id", value: leadID).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func addLead(name: String, email: String?, phone: String?, listingID: String?) async throws -> Domain.Lead {
        struct New: Encodable { let name: String; let email: String?; let phone: String?; let listing_id: String?; let source: String }
        do {
            return try await client.from(Domain.Lead.tableName)
                .insert(New(name: name, email: email, phone: phone, listing_id: listingID, source: "manual"))
                .select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
