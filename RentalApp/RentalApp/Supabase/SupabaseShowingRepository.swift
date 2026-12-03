//
//  SupabaseShowingRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Showings. Staff of the organization read and write through
//  RLS; the server stamps `occupied` and enforces RTA s.26(3) and seat
//  limits (showing_slot_guard, showing_booking_guard). Bookings from the
//  public listing page are written by the server. A tenant sees the times
//  in the home they live in, never who booked.
//

import Foundation
import Supabase

@MainActor
final class SupabaseShowingRepository: ShowingRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    func slots(listingID: String?) async throws -> [Domain.ShowingSlot] {
        let weekAgo = ISO8601DateFormatter().string(from: .now.addingTimeInterval(-7 * 86_400))
        do {
            var query = client.from(Domain.ShowingSlot.tableName).select().gt("ends_at", value: weekAgo)
            if let listingID { query = query.eq("listing_id", value: listingID) }
            return try await query.order("starts_at", ascending: true).limit(300).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func bookings(slotIDs: [String]) async throws -> [Domain.ShowingBooking] {
        guard !slotIDs.isEmpty else { return [] }
        do {
            return try await client.from(Domain.ShowingBooking.tableName).select()
                .in("slot_id", values: slotIDs).order("created_at", ascending: true).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func occupancy(listingID: String) async throws -> ShowingOccupancy? {
        struct ListingRow: Decodable { let unit_id: String }
        struct LeaseRow: Decodable { let primary_tenant_id: String; let term_end: Date }
        struct TenantRow: Decodable { let full_name: String }
        do {
            let listing: ListingRow = try await client.from(Domain.Listing.tableName).select("unit_id")
                .eq("id", value: listingID).single().execute().value
            let leases: [LeaseRow] = try await client.from("leases").select("primary_tenant_id, term_end")
                .eq("unit_id", value: listing.unit_id).in("status", values: ["active", "expiring"])
                .is("deleted_at", value: nil).limit(1).execute().value
            guard let lease = leases.first else { return nil }
            let tenant: TenantRow = try await client.from("tenants").select("full_name")
                .eq("id", value: lease.primary_tenant_id).single().execute().value
            return ShowingOccupancy(tenantID: lease.primary_tenant_id, tenantName: tenant.full_name,
                                    leaseEnds: lease.term_end)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func addSlot(_ slot: NewShowingSlot) async throws -> Domain.ShowingSlot {
        struct New: Encodable {
            let listing_id: String
            let starts_at: Date
            let ends_at: Date
            let capacity: Int
            let visitor_note: String?
            let tenancy_ending: Bool
        }
        do {
            return try await client.from(Domain.ShowingSlot.tableName)
                .insert(New(listing_id: slot.listingID, starts_at: slot.startsAt, ends_at: slot.endsAt,
                            capacity: slot.capacity, visitor_note: slot.visitorNote, tenancy_ending: slot.tenancyEnding))
                .select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func cancelSlot(id: String) async throws -> Domain.ShowingSlot {
        do {
            return try await client.from(Domain.ShowingSlot.tableName).update(["status": "cancelled"])
                .eq("id", value: id).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func markTenantInformed(slotIDs: [String]) async throws {
        guard !slotIDs.isEmpty else { return }
        struct Patch: Encodable { let tenant_informed_at: Date }
        do {
            try await client.from(Domain.ShowingSlot.tableName).update(Patch(tenant_informed_at: .now))
                .in("id", values: slotIDs).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func book(slotID: String, leadID: String?, name: String, email: String?, phone: String?) async throws -> Domain.ShowingBooking {
        struct New: Encodable { let slot_id: String; let lead_id: String?; let name: String; let email: String?; let phone: String? }
        do {
            return try await client.from(Domain.ShowingBooking.tableName)
                .insert(New(slot_id: slotID, lead_id: leadID, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            email: email, phone: phone))
                .select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func setBookingStatus(_ status: Domain.ShowingBooking.Status, bookingID: String) async throws -> Domain.ShowingBooking {
        do {
            return try await client.from(Domain.ShowingBooking.tableName).update(["status": status.rawValue])
                .eq("id", value: bookingID).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func viewingsInMyHome() async throws -> [Domain.ShowingSlot] {
        let now = ISO8601DateFormatter().string(from: .now)
        do {
            return try await client.from(Domain.ShowingSlot.tableName).select()
                .eq("status", value: "open").gt("ends_at", value: now)
                .order("starts_at", ascending: true).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
