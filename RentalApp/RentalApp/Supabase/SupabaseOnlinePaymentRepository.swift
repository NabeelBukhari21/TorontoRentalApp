//
//  SupabaseOnlinePaymentRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Online rent payments. The app asks; the server decides:
//  stripe-connect makes onboarding links, rent-checkout makes Stripe
//  checkouts for what tenant_rent_options() says is owed, and only
//  stripe-webhook records a payment.
//

import Foundation
import Supabase

@MainActor
final class SupabaseOnlinePaymentRepository: OnlinePaymentRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    private struct Link: Decodable { let url: URL }

    func settings() async throws -> Domain.RentPaymentSettings {
        do {
            let rows: [Domain.RentPaymentSettings] = try await client.from(Domain.RentPaymentSettings.tableName).select().execute().value
            return rows.first ?? Domain.RentPaymentSettings()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func save(_ settings: Domain.RentPaymentSettings) async throws {
        struct Row: Encodable {
            let settings: Domain.RentPaymentSettings
            func encode(to encoder: Encoder) throws {
                try settings.encode(to: encoder)
                var container = encoder.container(keyedBy: Key.self)
                // Stamped by the server's trigger from the caller.
                try container.encode("00000000-0000-0000-0000-000000000000", forKey: .organization_id)
            }
            enum Key: String, CodingKey { case organization_id }
        }
        do {
            try await client.from(Domain.RentPaymentSettings.tableName)
                .upsert(Row(settings: settings), onConflict: "organization_id").execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func payoutAccounts() async throws -> [Domain.PayoutAccount] {
        do { return try await client.from(Domain.PayoutAccount.tableName).select().execute().value }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func onboardingURL(propertyID: String?) async throws -> URL? {
        struct Body: Encodable { let action = "onboard"; let property_id: String? }
        do {
            let link: Link = try await client.functions.invoke("stripe-connect", options: FunctionInvokeOptions(body: Body(property_id: propertyID)))
            return link.url
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func refreshPayoutAccounts() async throws {
        struct Body: Encodable { let action = "refresh" }
        do { try await client.functions.invoke("stripe-connect", options: FunctionInvokeOptions(body: Body())) }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func recentPayments() async throws -> [Domain.OnlinePayment] { try await payments() }
    func myPayments() async throws -> [Domain.OnlinePayment] { try await payments() }

    /// RLS shows staff their organization's and tenants their own.
    private func payments() async throws -> [Domain.OnlinePayment] {
        do {
            return try await client.from(Domain.OnlinePayment.tableName).select()
                .neq("status", value: "cancelled").order("created_at", ascending: false).limit(100).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func rentOptions() async throws -> TenantRentOptions? {
        do { return try await client.rpc("tenant_rent_options").execute().value }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func payURL() async throws -> URL? { try await checkout("pay") }
    func autopayURL() async throws -> URL? { try await checkout("autopay") }

    private func checkout(_ action: String) async throws -> URL? {
        struct Body: Encodable { let action: String }
        do {
            let link: Link = try await client.functions.invoke("rent-checkout", options: FunctionInvokeOptions(body: Body(action: action)))
            return link.url
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func cancelAutopay(id: String) async throws {
        struct Params: Encodable { let p_enrollment_id: String }
        do { try await client.rpc("cancel_autopay", params: Params(p_enrollment_id: id)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func demoPay(method: Domain.OnlinePayment.Method, autopay: Bool) async throws {
        throw AppError.validation("Pay through Stripe's page.")
    }
}
