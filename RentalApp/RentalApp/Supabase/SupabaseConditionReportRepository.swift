//
//  SupabaseConditionReportRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Condition reports.
//
//  Reports are rows in `inspections`; photos and signatures are files in
//  the private `inspections` bucket under <org>/<report>/…. The server
//  enforces the rules that matter: tenants only see reports on their
//  leases, only sign through sign_inspection_as_tenant(), and once they
//  sign the findings are frozen.
//

import Foundation
import Supabase

@MainActor
final class SupabaseConditionReportRepository: ConditionReportRepositoryProtocol {

    private let client: SupabaseClient
    private static let bucket = "inspections"
    private static let kinds = [Domain.Inspection.Kind.moveIn.rawValue, Domain.Inspection.Kind.moveOut.rawValue]

    init(client: SupabaseClient) {
        self.client = client
    }

    // MARK: Reads

    func reports(unitID: String) async throws -> [Domain.Inspection] {
        do {
            return try await client.from(Domain.Inspection.tableName)
                .select()
                .eq("unit_id", value: unitID)
                .in("kind", values: Self.kinds)
                .is("deleted_at", value: nil)
                .order("created_at", ascending: false)
                .execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func report(id: String) async throws -> Domain.Inspection {
        do {
            return try await client.from(Domain.Inspection.tableName)
                .select().eq("id", value: id).single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func tenantReports(tenantID: String) async throws -> [Domain.Inspection] {
        // RLS returns only reports on the caller's leases.
        do {
            return try await client.from(Domain.Inspection.tableName)
                .select()
                .in("kind", values: Self.kinds)
                .order("created_at", ascending: false)
                .execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Writes

    private struct NewReport: Encodable {
        let property_id: String
        let unit_id: String
        let lease_id: String?
        let kind: String
        let status: String
        let findings: [Domain.Inspection.Finding]
        let compared_to_id: String?
    }

    private struct UnitRow: Decodable {
        let property_id: String
        let bedrooms: Int
        let bathrooms: Double
    }

    private struct LeaseRow: Decodable {
        let id: String
        let status: String
    }

    func start(_ kind: Domain.Inspection.Kind, unitID: String) async throws -> Domain.Inspection {
        do {
            let unit: UnitRow = try await client.from("units")
                .select("property_id, bedrooms, bathrooms").eq("id", value: unitID).single().execute().value
            let leases: [LeaseRow] = try await client.from("leases")
                .select("id, status").eq("unit_id", value: unitID).is("deleted_at", value: nil)
                .order("term_start", ascending: false).limit(5).execute().value
            let lease = leases.first { $0.status == "active" || $0.status == "expiring" } ?? leases.first

            var baseline: Domain.Inspection?
            if kind == .moveOut {
                var query = client.from(Domain.Inspection.tableName).select()
                    .eq("unit_id", value: unitID).eq("kind", value: Domain.Inspection.Kind.moveIn.rawValue)
                    .is("deleted_at", value: nil)
                if let lease { query = query.eq("lease_id", value: lease.id) }
                let rows: [Domain.Inspection] = try await query.order("created_at", ascending: false).limit(1).execute().value
                baseline = rows.first
            }

            let row = NewReport(
                property_id: unit.property_id, unit_id: unitID, lease_id: lease?.id,
                kind: kind.rawValue, status: Domain.Inspection.Status.inProgress.rawValue,
                findings: baseline.map { ConditionReportTemplate.findings(continuing: $0.findings) }
                    ?? ConditionReportTemplate.findings(bedrooms: unit.bedrooms, bathrooms: Int(unit.bathrooms.rounded())),
                compared_to_id: baseline?.id.description
            )
            return try await client.from(Domain.Inspection.tableName)
                .insert(row).select().single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private struct FindingsPatch: Encodable {
        let findings: [Domain.Inspection.Finding]
        let summary: String?
    }

    func save(findings: [Domain.Inspection.Finding], summary: String?, reportID: String) async throws -> Domain.Inspection {
        do {
            return try await client.from(Domain.Inspection.tableName)
                .update(FindingsPatch(findings: findings, summary: summary))
                .eq("id", value: reportID).select().single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func addPhoto(_ jpeg: Data, findingID: UUID, reportID: String) async throws -> Domain.Attachment {
        let report = try await report(id: reportID)
        let name = "\(findingID.uuidString.prefix(8).lowercased())-\(UUID().uuidString.prefix(8).lowercased()).jpg"
        let path = "\(report.organizationID.description.lowercased())/\(reportID.lowercased())/\(name)"
        do {
            try await client.storage.from(Self.bucket)
                .upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
            return Domain.Attachment(kind: .image, storagePath: path, fileName: name, byteSize: jpeg.count)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func fileURL(path: String) async throws -> URL {
        do {
            return try await client.storage.from(Self.bucket).createSignedURL(path: path, expiresIn: 600)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func sendToTenant(reportID: String) async throws -> Domain.Inspection {
        do {
            return try await client.from(Domain.Inspection.tableName)
                .update(["status": Domain.Inspection.Status.inProgress.rawValue])
                .eq("id", value: reportID).select().single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private struct StaffSignature: Encodable {
        let staff_signed_at: Date
        let staff_signer_name: String
        let staff_signature_path: String
    }

    func signAsStaff(reportID: String, name: String, signaturePNG: Data) async throws -> Domain.Inspection {
        let report = try await report(id: reportID)
        let path = "\(report.organizationID.description.lowercased())/\(reportID.lowercased())/staff-signature-\(UUID().uuidString.prefix(8).lowercased()).png"
        do {
            try await client.storage.from(Self.bucket).upload(path, data: signaturePNG, options: FileOptions(contentType: "image/png"))
            var signed: Domain.Inspection = try await client.from(Domain.Inspection.tableName)
                .update(StaffSignature(staff_signed_at: .now, staff_signer_name: name, staff_signature_path: path))
                .eq("id", value: reportID).select().single().execute().value
            if signed.tenantSignedAt != nil && signed.status != .completed {
                signed = try await client.from(Domain.Inspection.tableName)
                    .update(["status": Domain.Inspection.Status.completed.rawValue, "completed_at": ISO8601DateFormatter().string(from: .now)])
                    .eq("id", value: reportID).select().single().execute().value
            }
            return signed
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private struct TenantSignParams: Encodable {
        let p_inspection_id: String
        let p_name: String
        let p_comments: String?
        let p_signature_path: String
    }

    func signAsTenant(reportID: String, name: String, comments: String?, signaturePNG: Data) async throws -> Domain.Inspection {
        let report = try await report(id: reportID)
        // The bucket policy only takes a tenant's upload named like this,
        // in a report on their lease that they haven't signed yet.
        let path = "\(report.organizationID.description.lowercased())/\(reportID.lowercased())/tenant-signature-\(UUID().uuidString.prefix(8).lowercased()).png"
        do {
            try await client.storage.from(Self.bucket).upload(path, data: signaturePNG, options: FileOptions(contentType: "image/png"))
            _ = try await client.rpc("sign_inspection_as_tenant", params: TenantSignParams(
                p_inspection_id: reportID, p_name: name, p_comments: comments, p_signature_path: path
            )).execute()
            return try await self.report(id: reportID)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
