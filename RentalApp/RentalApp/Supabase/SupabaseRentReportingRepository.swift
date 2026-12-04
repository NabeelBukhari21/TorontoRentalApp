//
//  SupabaseRentReportingRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Rent reporting. The landlord connects through the
//  rent-reporting Edge Function; the tenant opts in and out with
//  start_rent_reporting() / stop_rent_reporting(), which only work for the
//  tenant themself. What's sent is decided on the server: on-time months
//  only.
//

import Foundation
import Supabase

@MainActor
final class SupabaseRentReportingRepository: RentReportingRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    // MARK: Landlord

    private struct Connection: Decodable {
        let status: Domain.PartnerConnection.Status
        let externalAccountID: String?
        enum CodingKeys: String, CodingKey { case status; case externalAccountID = "external_account_id" }
    }

    private struct EnrollmentRow: Decodable {
        let tenantID: String
        let consentedAt: Date
        let tenant: Name?
        struct Name: Decodable { let fullName: String; enum CodingKeys: String, CodingKey { case fullName = "full_name" } }
        enum CodingKeys: String, CodingKey {
            case tenantID = "tenant_id"
            case consentedAt = "consented_at"
            case tenant = "tenants"
        }
    }

    func overview() async throws -> RentReportingOverview {
        do {
            let connections: [Connection] = try await client.from(Domain.PartnerConnection.tableName)
                .select("status, external_account_id").eq("kind", value: "rent_reporting").execute().value
            guard let connection = connections.first, connection.status == .connected else { return .off }
            let rows: [EnrollmentRow] = try await client.from("rent_reporting_enrollments")
                .select("tenant_id, consented_at, tenants(full_name)").is("stopped_at", value: nil)
                .order("consented_at", ascending: false).execute().value
            let sent = try await client.from("rent_report_items").select("id", head: true, count: .exact)
                .eq("status", value: "sent").execute().count ?? 0
            return RentReportingOverview(
                isConnected: true, account: connection.externalAccountID,
                enrolled: rows.map { .init(id: $0.tenantID, name: $0.tenant?.fullName ?? "Tenant", since: $0.consentedAt) },
                monthsSent: sent)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func connect(account: String) async throws {
        struct Body: Encodable { let action = "connect"; let account: String }
        do { try await client.functions.invoke("rent-reporting", options: FunctionInvokeOptions(body: Body(account: account))) }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func disconnect() async throws {
        struct Body: Encodable { let action = "disconnect" }
        do { try await client.functions.invoke("rent-reporting", options: FunctionInvokeOptions(body: Body())) }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    // MARK: Tenant

    func myStatus() async throws -> TenantRentReporting? {
        do { return try await client.rpc("tenant_rent_reporting").execute().value }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func start(consentVersion: String) async throws {
        struct Params: Encodable { let p_consent_version: String }
        do { try await client.rpc("start_rent_reporting", params: Params(p_consent_version: consentVersion)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func stop() async throws {
        do { try await client.rpc("stop_rent_reporting").execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }
}
