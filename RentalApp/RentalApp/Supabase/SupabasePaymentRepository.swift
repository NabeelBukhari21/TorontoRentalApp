//
//  SupabasePaymentRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — The rent roll and recorded rent, live (migration
//  20261220000100).
//
//  One rule for what's owed lives in the database (`lease_month_owing`):
//  the rent roll, a tenant's standing, the ledger and online checkout all
//  read it, so a payment recorded here clears the tenant everywhere and
//  online checkout never asks for rent already received. Recording goes
//  through `record_rent_payment`, the only way the app can add a payment
//  row; it refuses more than what's owed for the month.
//

import Foundation
import Supabase

@MainActor
final class SupabasePaymentRepository: PaymentRepositoryProtocol {

    private let client: SupabaseClient
    private let cache: RepositoryCache
    private static let namespace = "payments.live"

    init(client: SupabaseClient, cache: RepositoryCache) {
        self.client = client
        self.cache = cache
    }

    // MARK: Rows

    private struct RollRow: Decodable, Sendable {
        struct ArrearRow: Decodable, Sendable {
            let month: Date
            let dueOn: Date
            let amount: Double
            enum CodingKeys: String, CodingKey { case month, amount; case dueOn = "due_on" }
        }
        let leaseId: UUID
        let tenantId: UUID
        let tenantName: String
        let propertyName: String
        let unitLabel: String
        let dueOn: Date
        let amountDue: Double
        let amountPaid: Double
        let onItsWay: Double
        let lastPaidAt: Date?
        let usualMethod: String
        let remindedAt: Date?
        let arrears: [ArrearRow]

        enum CodingKeys: String, CodingKey {
            case arrears
            case leaseId = "lease_id"
            case tenantId = "tenant_id"
            case tenantName = "tenant_name"
            case propertyName = "property_name"
            case unitLabel = "unit_label"
            case dueOn = "due_on"
            case amountDue = "amount_due"
            case amountPaid = "amount_paid"
            case onItsWay = "on_its_way"
            case lastPaidAt = "last_paid_at"
            case usualMethod = "usual_method"
            case remindedAt = "reminded_at"
        }

        func row(month: Date, now: Date = .now) -> RentRollRow {
            let due = Int(amountDue.rounded())
            // Money on its way online isn't owed again; it reads as paid.
            let paid = min(Int((amountPaid + onItsWay).rounded()), due)
            let status: RentStatus =
                paid >= due ? .paid(on: lastPaidAt ?? dueOn)
                : paid > 0 ? .partial(paid: paid)
                : dueOn > now ? .upcoming
                : .overdue(daysLate: Calendar.current.dateComponents([.day], from: dueOn, to: now).day ?? 0)
            return RentRollRow(
                id: "\(leaseId.uuidString.lowercased())|\(Int(month.timeIntervalSince1970))",
                tenantID: tenantId.uuidString.lowercased(),
                tenantName: tenantName,
                propertyName: propertyName,
                unitName: unitLabel.hasPrefix("Unit") ? unitLabel : "Unit \(unitLabel)",
                dueOn: dueOn,
                amountDue: due,
                amountPaid: paid,
                status: status,
                usualMethod: PaymentMethod(databaseValue: usualMethod) ?? .eTransfer,
                conversationID: nil,
                remindedAt: remindedAt,
                arrears: arrears.map { Arrear(month: $0.month, dueOn: $0.dueOn, amount: Int($0.amount.rounded())) }
            )
        }
    }

    // MARK: Reads

    func rentRoll(for month: Date, forceRefresh: Bool) async throws -> RentRoll {
        let month = month.startOfMonth
        let rows = try await rollRows(month: month, forceRefresh: forceRefresh)
        return RentRoll(
            month: month,
            rows: rows.map { $0.row(month: month) }.sorted(by: RentRollRow.needsAttentionFirst)
        )
    }

    private func rollRows(month: Date, forceRefresh: Bool) async throws -> [RollRow] {
        struct Params: Encodable { let p_month: String }
        return try await cache.fetch(key: "\(Self.namespace).roll.\(Int(month.timeIntervalSince1970))",
                                     lifetime: 30, forceRefresh: forceRefresh) {
            do {
                return try await self.client.rpc("rent_roll", params: Params(p_month: SupabaseCoding.dateOnlyString(month)))
                    .execute().value
            } catch {
                throw SupabaseErrorMapper.map(error)
            }
        }
    }

    func ledger(forTenantID id: String) async throws -> TenantLedger {
        struct Header: Decodable {
            let fullName: String
            let unitLabel: String
            let propertyName: String
            let rent: Double
            let deposit: Double
            enum CodingKeys: String, CodingKey {
                case rent, deposit
                case fullName = "full_name"
                case unitLabel = "unit_label"
                case propertyName = "property_name"
            }
        }
        struct Entry: Decodable {
            let entryId: String
            let entryKind: String
            let happenedOn: Date
            let appliesTo: Date
            let title: String
            let amount: Double
            let method: String?
            let reference: String?
            let note: String?
            enum CodingKeys: String, CodingKey {
                case title, amount, method, reference, note
                case entryId = "entry_id"
                case entryKind = "entry_kind"
                case happenedOn = "happened_on"
                case appliesTo = "applies_to"
            }
        }
        struct Params: Encodable { let p_tenant_id: String }
        do {
            let headers: [Header] = try await client.from("tenant_directory")
                .select("full_name, unit_label, property_name, rent, deposit")
                .eq("id", value: id)
                .limit(1)
                .execute().value
            guard let header = headers.first else { throw AppError.notFound("Account") }
            let rows: [Entry] = try await client.rpc("tenant_ledger", params: Params(p_tenant_id: id)).execute().value

            let entries = rows.map { row -> LedgerEntry in
                let kind: LedgerEntry.Kind = switch row.entryKind {
                case "rent_charge": .rentCharge
                case "returned": .returned(reason: row.note ?? "Returned by the bank")
                default: .payment(PaymentMethod(databaseValue: row.method ?? "") ?? .eTransfer)
                }
                var entry = LedgerEntry(id: row.entryId, date: row.happenedOn, kind: kind, title: row.title,
                                        amount: Int(row.amount.rounded()), reference: row.reference, note: row.note)
                entry.appliedOn = row.entryKind == "rent_charge" ? row.happenedOn : nil
                return entry
            }
            let roll = try await rollRows(month: Date.now.startOfMonth, forceRefresh: false)
                .first { $0.tenantId.uuidString.lowercased() == id.lowercased() }?
                .row(month: Date.now.startOfMonth)
            let base = TenantLedger(
                tenantID: id, tenantName: header.fullName,
                unitName: header.unitLabel.hasPrefix("Unit") ? header.unitLabel : "Unit \(header.unitLabel)",
                propertyName: header.propertyName,
                monthlyRent: Int(header.rent.rounded()), depositHeld: Int(header.deposit.rounded()),
                entries: [], balance: 0, oldestUnpaidMonth: nil, conversationID: nil
            )
            return base.settled(adding: entries, oldestOwing: roll?.oldestOwingMonth)
        } catch let error as AppError {
            throw error
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Writes

    @discardableResult
    func record(_ draft: PaymentDraft) async throws -> LedgerEntry {
        struct Params: Encodable {
            let p_tenant_id, p_month: String
            let p_amount: Int
            let p_method, p_received_on: String
            let p_reference, p_note: String?
        }
        let reference = draft.reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let id: UUID = try await client.rpc("record_rent_payment", params: Params(
                p_tenant_id: draft.tenantID,
                p_month: SupabaseCoding.dateOnlyString(draft.month.startOfMonth),
                p_amount: draft.amount,
                p_method: draft.method.databaseValue,
                p_received_on: SupabaseCoding.dateOnlyString(draft.receivedOn),
                p_reference: reference.isEmpty ? nil : reference,
                p_note: note.isEmpty ? nil : note
            )).execute().value
            cache.invalidate(prefix: Self.namespace)
            cache.invalidate(prefix: "tenants.live")
            return LedgerEntry(id: id.uuidString.lowercased(), date: draft.receivedOn, kind: .payment(draft.method),
                               title: "Payment received", amount: -draft.amount,
                               reference: reference.isEmpty ? nil : reference, note: note.isEmpty ? nil : note)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func noteReminder(forTenantID id: String, month: Date) async throws {
        struct Params: Encodable { let p_tenant_id, p_month: String }
        do {
            try await client.rpc("note_rent_reminder", params: Params(
                p_tenant_id: id, p_month: SupabaseCoding.dateOnlyString(month.startOfMonth)
            )).execute()
            cache.invalidate(prefix: Self.namespace)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}

// MARK: - Database values

extension PaymentMethod {
    /// The `payment_method` enum value in the database.
    var databaseValue: String {
        switch self {
        case .eTransfer: "e_transfer"
        case .preAuthorizedDebit: "pre_authorized_debit"
        case .cheque: "cheque"
        case .cash: "cash"
        case .card: "card"
        }
    }

    init?(databaseValue: String) {
        guard let match = Self.allCases.first(where: { $0.databaseValue == databaseValue }) else { return nil }
        self = match
    }
}
