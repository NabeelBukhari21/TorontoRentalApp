//
//  SupabaseTenantRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Tenants and leases, live (migration 20261219000100).
//
//  Reads come from views that run under the caller's RLS, property scopes
//  included: `tenant_directory` (each current tenant with their lease),
//  `vacant_units`. Each write is one database function and one
//  transaction, so a tenant never arrives without their lease, a renewal
//  replaces the lease it follows, and a move can't double-book a unit.
//  Standing (overdue) comes from the payments table, so it agrees with the
//  rent roll once the rent roll reads the same table.
//

import Foundation
import Supabase

@MainActor
final class SupabaseTenantRepository: TenantRepositoryProtocol {

    private let client: SupabaseClient
    private let cache: RepositoryCache
    private static let namespace = "tenants.live"

    init(client: SupabaseClient, cache: RepositoryCache) {
        self.client = client
        self.cache = cache
    }

    // MARK: Rows

    private struct DirectoryRow: Decodable, Sendable {
        let id: UUID
        let fullName: String
        let email: String
        let phone: String
        let isPriority: Bool
        let onTimeRate: Int
        let standing: String
        let leaseId: UUID
        let leaseKind: String
        let termStart: Date
        let termEnd: Date
        let rent: Double
        let deposit: Double
        let unitId: UUID
        let unitLabel: String
        let propertyId: UUID
        let propertyName: String
        let rentControlExempt: Bool

        enum CodingKeys: String, CodingKey {
            case id, email, phone, standing, rent, deposit
            case fullName = "full_name"
            case isPriority = "is_priority"
            case onTimeRate = "on_time_rate"
            case leaseId = "lease_id"
            case leaseKind = "lease_kind"
            case termStart = "term_start"
            case termEnd = "term_end"
            case unitId = "unit_id"
            case unitLabel = "unit_label"
            case propertyId = "property_id"
            case propertyName = "property_name"
            case rentControlExempt = "rent_control_exempt"
        }

        var isMonthToMonth: Bool { leaseKind == "month_to_month" }
        var end: Date? { isMonthToMonth ? nil : termEnd }
        var unitName: String { unitLabel.hasPrefix("Unit") ? unitLabel : "Unit \(unitLabel)" }

        var tenant: Tenant {
            Tenant(
                id: id.uuidString.lowercased(),
                name: fullName,
                email: email,
                phone: phone,
                propertyName: propertyName,
                unitName: unitName,
                rent: Int(rent.rounded()),
                deposit: Int(deposit.rounded()),
                leaseStart: RecordPresentation.monthYear(termStart),
                leaseEnd: end.map(RecordPresentation.monthYear) ?? "Month-to-month",
                leaseProgress: end.map { Domain.DateRange(start: termStart, end: $0).progress() } ?? 0,
                status: standing == "notice" ? .notice : standing == "overdue" ? .overdue : .active,
                isPremium: isPriority,
                onTimeRate: onTimeRate,
                isRenewalDue: Tenant.isRenewalDue(leaseEnd: end)
            )
        }

        var lease: LeaseSummary {
            LeaseSummary(
                leaseID: leaseId.uuidString.lowercased(),
                tenantID: id.uuidString.lowercased(),
                propertyID: propertyId.uuidString.lowercased(),
                propertyName: propertyName,
                unitID: unitId.uuidString.lowercased(),
                unitName: unitName,
                start: termStart,
                end: end,
                kind: isMonthToMonth ? .monthToMonth : .fixedTerm,
                rent: Int(rent.rounded()),
                deposit: Int(deposit.rounded()),
                isRentControlExempt: rentControlExempt
            )
        }
    }

    private struct VacantRow: Decodable, Sendable {
        let id: UUID
        let propertyId: UUID
        let propertyName: String
        let unitLabel: String
        let bedrooms: Int
        let marketRent: Double

        enum CodingKeys: String, CodingKey {
            case id, bedrooms
            case propertyId = "property_id"
            case propertyName = "property_name"
            case unitLabel = "unit_label"
            case marketRent = "market_rent"
        }
    }

    // MARK: List

    func tenants(matching query: TenantQuery, forceRefresh: Bool) async throws -> Page<Tenant> {
        try query.apply(to: await directory(forceRefresh: forceRefresh).map(\.tenant)).page(query.page)
    }

    func tenant(id: String) async throws -> Tenant {
        guard let row = try await directory(forceRefresh: false).first(where: { $0.id.uuidString.lowercased() == id.lowercased() }) else {
            throw AppError.notFound("Tenant")
        }
        return row.tenant
    }

    func summary(forceRefresh: Bool) async throws -> TenantSummary {
        let all = try await directory(forceRefresh: forceRefresh).map(\.tenant)
        return TenantSummary(
            total: all.count,
            active: all.filter { $0.status == .active }.count,
            overdue: all.filter { $0.status == .overdue }.count,
            renewalsSoon: all.filter(\.isRenewalDue).count
        )
    }

    private func directory(forceRefresh: Bool) async throws -> [DirectoryRow] {
        try await cache.fetch(key: "\(Self.namespace).directory", lifetime: 30, forceRefresh: forceRefresh) {
            do {
                return try await self.client.from("tenant_directory")
                    .select()
                    .order("full_name")
                    .execute().value
            } catch {
                throw SupabaseErrorMapper.map(error)
            }
        }
    }

    // MARK: Related

    func timeline(forTenantID id: String) async throws -> [TenantEvent] {
        struct Row: Decodable {
            let kind: String
            let title: String
            let detail: String
            let happenedAt: Date
            enum CodingKeys: String, CodingKey { case kind, title, detail; case happenedAt = "happened_at" }
        }
        struct Params: Encodable { let p_tenant_id: String }
        do {
            let rows: [Row] = try await client.rpc("tenant_timeline", params: Params(p_tenant_id: id)).execute().value
            return rows.map { row in
                let (icon, kind): (String, DSStatusKind) = switch row.kind {
                case "payment": (DS.Icons.payment, .success)
                case "request": (DS.Icons.maintenance, .warning)
                case "renewed": (AppSymbol.lease.rawValue, .success)
                case "moved": ("arrow.left.arrow.right", .info)
                default: (AppSymbol.lease.rawValue, .info)
                }
                return TenantEvent(icon: icon, kind: kind, title: row.title,
                                   detail: row.detail.prefix(1).uppercased() + row.detail.dropFirst(),
                                   date: RecordPresentation.monthDay(row.happenedAt))
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func documents(forTenantID id: String) async throws -> [PropertyDocRow] {
        struct Row: Decodable {
            let name: String
            let category: Domain.Document.Category
            let fileKind: String
            let fileByteSize: Int
            let createdAt: Date
            enum CodingKeys: String, CodingKey {
                case name, category
                case fileKind = "file_kind"
                case fileByteSize = "file_byte_size"
                case createdAt = "created_at"
            }
        }
        do {
            // Filed against the tenant, or against any of their leases.
            let leaseIDs: [String] = try await leaseIDs(forTenantID: id)
            var owners = ["and(owner_type.eq.tenant,owner_id.eq.\(id))"]
            if !leaseIDs.isEmpty {
                owners.append("and(owner_type.eq.lease,owner_id.in.(\(leaseIDs.joined(separator: ","))))")
            }
            let rows: [Row] = try await client.from("documents")
                .select("name, category, file_kind, file_byte_size, created_at")
                .filter("deleted_at", operator: "is", value: "null")
                .or(owners.joined(separator: ","))
                .order("created_at", ascending: false)
                .execute().value
            return rows.map {
                PropertyDocRow(
                    name: $0.name,
                    icon: RecordPresentation.icon(for: $0.category),
                    detail: "\($0.fileKind.uppercased()) · \(RecordPresentation.byteLabel($0.fileByteSize)) · \(RecordPresentation.monthYear($0.createdAt))"
                )
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func maintenanceHistory(forTenantID id: String) async throws -> [PropertyRequestRow] {
        struct Row: Decodable {
            struct UnitRef: Decodable { let label: String }
            let id: UUID
            let title: String
            let status: Domain.MaintenanceRequest.Status
            let priority: Domain.MaintenanceRequest.Priority
            let createdAt: Date
            let units: UnitRef?
            enum CodingKeys: String, CodingKey {
                case id, title, status, priority, units
                case createdAt = "created_at"
            }
        }
        do {
            let rows: [Row] = try await client.from("maintenance_requests")
                .select("id, title, status, priority, created_at, units(label)")
                .eq("tenant_id", value: id)
                .filter("deleted_at", operator: "is", value: "null")
                .order("created_at", ascending: false)
                .limit(6)
                .execute().value
            return rows.map {
                PropertyRequestRow(
                    title: $0.title,
                    unit: $0.units?.label ?? "Common area",
                    status: RecordPresentation.statusLabel($0.status),
                    kind: RecordPresentation.statusKind($0.status, priority: $0.priority),
                    time: RecordPresentation.monthDay($0.createdAt),
                    requestID: $0.id.uuidString.lowercased()
                )
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private func leaseIDs(forTenantID id: String) async throws -> [String] {
        struct Row: Decodable { let id: UUID }
        let rows: [Row] = try await client.from("leases")
            .select("id")
            .or("primary_tenant_id.eq.\(id),tenant_ids.cs.{\(id)}")
            .execute().value
        return rows.map { $0.id.uuidString.lowercased() }
    }

    // MARK: Writes

    @discardableResult
    func create(_ draft: TenantDraft) async throws -> String {
        struct Params: Encodable {
            let p_full_name, p_email, p_phone, p_unit_id: String
            let p_rent: Int
            let p_start, p_end: String
        }
        do {
            let id: UUID = try await client.rpc("create_tenant_with_lease", params: Params(
                p_full_name: draft.name, p_email: draft.email, p_phone: draft.phone, p_unit_id: draft.unitID,
                p_rent: draft.rent,
                p_start: SupabaseCoding.dateOnlyString(draft.leaseStart),
                p_end: SupabaseCoding.dateOnlyString(draft.leaseEnd)
            )).execute().value
            invalidate()
            return id.uuidString.lowercased()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Leasing

    func lease(forTenantID id: String) async throws -> LeaseSummary {
        guard let row = try await directory(forceRefresh: true).first(where: { $0.id.uuidString.lowercased() == id.lowercased() }) else {
            throw AppError.notFound("Lease")
        }
        return row.lease
    }

    func vacantUnits() async throws -> [VacantUnit] {
        do {
            let rows: [VacantRow] = try await client.from("vacant_units")
                .select()
                .order("property_name")
                .execute().value
            return rows.map {
                VacantUnit(
                    id: $0.id.uuidString.lowercased(),
                    propertyID: $0.propertyId.uuidString.lowercased(),
                    propertyName: $0.propertyName,
                    unitName: $0.unitLabel.hasPrefix("Unit") ? $0.unitLabel : "Unit \($0.unitLabel)",
                    bedrooms: $0.bedrooms,
                    marketRent: Int($0.marketRent.rounded())
                )
            }
            .sorted { lhs, rhs in
                lhs.propertyName != rhs.propertyName
                    ? lhs.propertyName < rhs.propertyName
                    : lhs.unitName.localizedStandardCompare(rhs.unitName) == .orderedAscending
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    @discardableResult
    func renewLease(forTenantID id: String, with draft: LeaseRenewalDraft) async throws -> LeaseSummary {
        struct Params: Encodable {
            let p_tenant_id, p_kind, p_start: String
            let p_end: String?
            let p_rent: Int
        }
        do {
            try await client.rpc("renew_lease", params: Params(
                p_tenant_id: id,
                p_kind: draft.kind == .fixedTerm ? "fixed_term" : "month_to_month",
                p_start: SupabaseCoding.dateOnlyString(draft.start),
                p_end: draft.kind == .fixedTerm ? SupabaseCoding.dateOnlyString(draft.end) : nil,
                p_rent: draft.rent
            )).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
        invalidate()
        return try await lease(forTenantID: id)
    }

    @discardableResult
    func moveTenant(id: String, with draft: UnitTransferDraft) async throws -> LeaseSummary {
        guard let target = draft.targetUnitID else {
            throw AppError.validation("Choose a vacant unit to move to.")
        }
        struct Params: Encodable {
            let p_tenant_id, p_target_unit_id, p_move_date: String
            let p_rent: Int
            let p_carry_deposit: Bool
        }
        do {
            try await client.rpc("move_tenant", params: Params(
                p_tenant_id: id, p_target_unit_id: target,
                p_move_date: SupabaseCoding.dateOnlyString(draft.moveDate),
                p_rent: draft.rent, p_carry_deposit: draft.carriesDeposit
            )).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
        invalidate()
        return try await lease(forTenantID: id)
    }

    private func invalidate() {
        cache.invalidate(prefix: Self.namespace)
    }
}
