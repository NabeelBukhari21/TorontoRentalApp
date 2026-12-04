//
//  SupabaseAccountingRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Accounting. Income is the accounting_income view (payments
//  dated by when they were earned, under the caller's own RLS). Expenses
//  are a table; repair costs arrive by trigger and follow their repair
//  (expenses_guard refuses changing their amount here). Receipts sit in
//  the private receipts bucket under the organization's folder.
//

import Foundation
import Supabase

@MainActor
final class SupabaseAccountingRepository: AccountingRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    private static func bounds(_ year: Int) -> (String, String) {
        (String(format: "%04d-01-01", year), String(format: "%04d-12-31", year))
    }

    func income(year: Int) async throws -> [IncomeEntry] {
        struct Row: Decodable {
            let id: String
            let property_id: String?
            let earned_on: Date
            let t776_line: String
            let kind: String
            let amount: Decimal
            let collected: Bool
            let properties: Name?
            struct Name: Decodable { let name: String }
        }
        let (from, to) = Self.bounds(year)
        do {
            let rows: [Row] = try await client.from("accounting_income")
                .select("id, property_id, earned_on, t776_line, kind, amount, collected, properties(name)")
                .gte("earned_on", value: from).lte("earned_on", value: to)
                .order("earned_on", ascending: false).execute().value
            return rows.map { row in
                IncomeEntry(id: row.id, propertyID: row.property_id, propertyName: row.properties?.name ?? "Property",
                            earnedOn: row.earned_on, line: row.t776_line == "8141" ? .rent : .other,
                            amount: row.amount, collected: row.collected ? row.amount : 0,
                            label: row.kind == "rent" ? "Rent" : row.kind.replacingOccurrences(of: "_", with: " ").capitalized)
            }
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func expenses(year: Int) async throws -> [Domain.Expense] {
        let (from, to) = Self.bounds(year)
        do {
            return try await client.from(Domain.Expense.tableName).select().is("deleted_at", value: nil)
                .gte("spent_on", value: from).lte("spent_on", value: to)
                .order("spent_on", ascending: false).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func save(_ draft: ExpenseDraft) async throws -> Domain.Expense {
        if let problem = draft.problem { throw AppError.validation(problem) }
        struct Row: Encodable {
            let property_id: String?
            let category: String
            let vendor: String?
            let description: String?
            let amount: Decimal
            let sales_tax: Decimal?
            let spent_on: String
            let receipt_path: String?
            let source: String
        }
        do {
            var path = draft.receiptPath
            if let receipt = draft.receipt {
                struct Org: Decodable { let organization_id: String }
                let org: Org = try await client.from("users").select("organization_id")
                    .eq("id", value: try await client.auth.session.user.id.uuidString).single().execute().value
                path = "\(org.organization_id.lowercased())/\(UUID().uuidString.lowercased()).jpg"
                try await client.storage.from(Domain.Expense.bucket)
                    .upload(path!, data: receipt, options: FileOptions(contentType: "image/jpeg"))
            }
            let row = Row(property_id: draft.propertyID, category: draft.category.rawValue,
                          vendor: draft.vendor.isEmpty ? nil : draft.vendor,
                          description: draft.description.isEmpty ? nil : draft.description,
                          amount: draft.amount, sales_tax: draft.salesTax,
                          spent_on: SupabaseCoding.dateOnlyString(draft.spentOn), receipt_path: path,
                          source: draft.receipt != nil ? "receipt" : (draft.source == .repair ? "repair" : draft.source.rawValue))
            if let id = draft.id {
                return try await client.from(Domain.Expense.tableName).update(row).eq("id", value: id)
                    .select().single().execute().value
            }
            return try await client.from(Domain.Expense.tableName).insert(row).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func delete(expenseID: String) async throws {
        struct Patch: Encodable { let deleted_at: Date }
        do {
            try await client.from(Domain.Expense.tableName).update(Patch(deleted_at: .now))
                .eq("id", value: expenseID).neq("source", value: "repair").execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func receiptURL(_ expense: Domain.Expense) async throws -> URL {
        guard let path = expense.receiptPath else { throw AppError.notFound("Receipt") }
        do {
            let data = try await client.storage.from(Domain.Expense.bucket).download(path: path)
            let folder = FileManager.default.temporaryDirectory.appending(path: "receipts/\(expense.id)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "Receipt." + ((path as NSString).pathExtension.isEmpty ? "jpg" : (path as NSString).pathExtension))
            try data.write(to: url, options: .completeFileProtection)
            return url
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
