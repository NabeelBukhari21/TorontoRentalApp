//
//  SupabaseProAccountingRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Premium accounting. Assets, loans and rules are tables the
//  database guards (Premium and the organization, current_org_has_premium);
//  bank connections, accounts and transactions are written by the
//  bank-feed Edge Function, which talks to Flinks with server-side keys.
//

import Foundation
import Supabase

@MainActor
final class SupabaseProAccountingRepository: ProAccountingRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    private func list<T: Decodable>(_ table: String, order: String, ascending: Bool = true, live: Bool = true) async throws -> [T] {
        do {
            var query = client.from(table).select()
            if live { query = query.is("deleted_at", value: nil) }
            return try await query.order(order, ascending: ascending).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    // MARK: Assets and loans

    func assets() async throws -> [Domain.CapitalAsset] { try await list(Domain.CapitalAsset.tableName, order: "acquired_on") }

    func save(_ asset: Domain.CapitalAsset) async throws -> Domain.CapitalAsset {
        if let problem = AssetDraftRules.problem(asset) { throw AppError.validation(problem) }
        do {
            return try await client.from(Domain.CapitalAsset.tableName).upsert(asset).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func deleteAsset(id: String) async throws {
        struct Patch: Encodable { let deleted_at: Date }
        do { try await client.from(Domain.CapitalAsset.tableName).update(Patch(deleted_at: .now)).eq("id", value: id).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func loans() async throws -> [Domain.Loan] { try await list(Domain.Loan.tableName, order: "starts_on") }

    func save(_ loan: Domain.Loan) async throws -> Domain.Loan {
        if let problem = LoanDraftRules.problem(loan) { throw AppError.validation(problem) }
        do {
            return try await client.from(Domain.Loan.tableName).upsert(loan).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func deleteLoan(id: String) async throws {
        struct Patch: Encodable { let deleted_at: Date }
        do { try await client.from(Domain.Loan.tableName).update(Patch(deleted_at: .now)).eq("id", value: id).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    // MARK: Bank feed

    func bankConnections() async throws -> [Domain.BankConnection] {
        do {
            // Named columns: staff can't read the Flinks login id.
            return try await client.from(Domain.BankConnection.tableName)
                .select("id, organization_id, provider, institution, status, last_synced_at, last_error, created_at")
                .neq("status", value: "disconnected").order("created_at").execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func bankAccounts() async throws -> [Domain.BankAccount] {
        try await list(Domain.BankAccount.tableName, order: "created_at", live: false)
    }

    func bankTransactions() async throws -> [Domain.BankTransaction] {
        do {
            return try await client.from(Domain.BankTransaction.tableName).select()
                .order("posted_on", ascending: false).limit(500).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func bankRules() async throws -> [Domain.BankRule] {
        try await list(Domain.BankRule.tableName, order: "priority", live: false)
    }

    func save(_ rule: Domain.BankRule) async throws -> Domain.BankRule {
        do {
            return try await client.from(Domain.BankRule.tableName).upsert(rule).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func deleteRule(id: String) async throws {
        do { try await client.from(Domain.BankRule.tableName).delete().eq("id", value: id).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func sort(_ transaction: Domain.BankTransaction, as status: Domain.BankTransaction.Status,
              category: ExpenseCategory?, propertyID: String?) async throws {
        struct Params: Encodable { let p_transaction_id: String; let p_action: String; let p_category: String?; let p_property_id: String? }
        do {
            try await client.rpc("sort_bank_transaction", params: Params(
                p_transaction_id: transaction.id.description, p_action: status.rawValue,
                p_category: category?.rawValue, p_property_id: propertyID)).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    private struct Action: Encodable {
        let action: String
        var login_id: String?
        var institution: String?
        var connection_id: String?
    }

    func connectURL() async throws -> URL? {
        struct Answer: Decodable { let url: URL }
        do {
            let answer: Answer = try await client.functions.invoke("bank-feed", options: FunctionInvokeOptions(body: Action(action: "connect")))
            return answer.url
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func link(loginID: String?, institution: String?) async throws {
        guard let loginID else { throw AppError.validation("The bank sign-in didn't finish.") }
        try await call(Action(action: "link", login_id: loginID, institution: institution))
    }

    func sync(connectionID: String) async throws {
        try await call(Action(action: "sync", connection_id: connectionID))
    }

    func disconnect(connectionID: String) async throws {
        try await call(Action(action: "disconnect", connection_id: connectionID))
    }

    private func call(_ action: Action) async throws {
        do {
            try await client.functions.invoke("bank-feed", options: FunctionInvokeOptions(body: action))
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
