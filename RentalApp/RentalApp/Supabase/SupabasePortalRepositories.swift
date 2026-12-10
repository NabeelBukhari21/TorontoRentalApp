//
//  SupabasePortalRepositories.swift
//  RentalApp (Purrperty)
//
//  Supabase — The tenant and vendor portals' accounts (migration
//  20261223000100).
//
//  Linked by the sign-in itself (the portal_user_id an invite set), never
//  by an email the phone sends, so a real tenant or vendor lands in their
//  own portal. Each account comes with the thread to their landlord,
//  started if there's none. Null means the sign-in isn't linked yet.
//

import Foundation
import Supabase

private struct ContactRow: Decodable, Sendable {
    let name: String
    let email: String?
    let phone: String?

    var contact: LandlordContact {
        LandlordContact(name: name, email: email ?? "", phone: phone, eTransferEmail: email ?? "")
    }
}

@MainActor
final class SupabaseTenantPortalRepository: TenantPortalRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func account(for session: AuthSession) async throws -> PortalAccount? {
        guard session.role == .tenant else { return nil }
        struct Row: Decodable {
            let tenantId: UUID
            let tenantName: String
            let conversationId: UUID?
            let landlord: ContactRow
            enum CodingKeys: String, CodingKey {
                case landlord
                case tenantId = "tenant_id"
                case tenantName = "tenant_name"
                case conversationId = "conversation_id"
            }
        }
        do {
            let row: Row? = try await client.rpc("my_tenant_account").execute().value
            return row.map {
                PortalAccount(tenantID: $0.tenantId.uuidString.lowercased(), tenantName: $0.tenantName,
                              conversationID: $0.conversationId?.uuidString.lowercased(), landlord: $0.landlord.contact)
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}

@MainActor
final class SupabaseVendorPortalRepository: VendorPortalRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func account(for session: AuthSession) async throws -> VendorAccount? {
        guard session.role == .vendor else { return nil }
        struct Row: Decodable {
            let vendorId: UUID
            let company: String
            let contactName: String
            let conversationId: UUID?
            let client: ContactRow
            enum CodingKeys: String, CodingKey {
                case company, client
                case vendorId = "vendor_id"
                case contactName = "contact_name"
                case conversationId = "conversation_id"
            }
        }
        do {
            let row: Row? = try await client.rpc("my_vendor_account").execute().value
            return row.map {
                VendorAccount(vendorID: $0.vendorId.uuidString.lowercased(), company: $0.company,
                              contactName: $0.contactName,
                              conversationID: $0.conversationId?.uuidString.lowercased(), client: $0.client.contact)
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
