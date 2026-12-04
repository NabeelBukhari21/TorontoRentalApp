//
//  SupabaseInsuranceRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Tenant insurance. Staff read the insurance_compliance view
//  (RLS applies) and set the lease's requirement on the lease itself; they
//  accept or ask again with review_tenant_insurance(). Tenants upload to
//  their own folder of the private tenant-insurance bucket, then call
//  submit_tenant_insurance(), which checks the folder and the dates.
//

import Foundation
import Supabase

@MainActor
final class SupabaseInsuranceRepository: InsuranceRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    // MARK: Landlord

    private struct ComplianceRow: Decodable {
        let leaseID: String
        let tenantID: String
        let tenantName: String
        let unitLabel: String
        let propertyName: String
        let insuranceRequired: Bool
        let insuranceMinLiability: Decimal?
        let policyID: String?
        let state: InsuranceState?

        enum CodingKeys: String, CodingKey {
            case state
            case leaseID = "lease_id"
            case tenantID = "tenant_id"
            case tenantName = "tenant_name"
            case unitLabel = "unit_label"
            case propertyName = "property_name"
            case insuranceRequired = "insurance_required"
            case insuranceMinLiability = "insurance_min_liability"
            case policyID = "policy_id"
        }
    }

    func compliance() async throws -> [InsuranceComplianceRow] {
        do {
            let rows: [ComplianceRow] = try await client.from("insurance_compliance").select().execute().value
            let ids = rows.compactMap(\.policyID)
            let policies: [Domain.TenantInsurancePolicy] = ids.isEmpty ? [] :
                try await client.from(Domain.TenantInsurancePolicy.tableName).select().in("id", values: ids).execute().value
            return rows.map { row in
                let policy = policies.first { $0.id == row.policyID }
                return InsuranceComplianceRow(
                    leaseID: row.leaseID, tenantID: row.tenantID, tenantName: row.tenantName, unitLabel: row.unitLabel,
                    propertyName: row.propertyName, required: row.insuranceRequired, minLiability: row.insuranceMinLiability,
                    policy: policy, state: row.state ?? .of(required: row.insuranceRequired, policy: policy))
            }
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func setRequirement(leaseID: String, required: Bool, minLiability: Decimal?) async throws {
        struct Patch: Encodable { let insurance_required: Bool; let insurance_min_liability: Decimal? }
        do {
            try await client.from(Domain.Lease.tableName)
                .update(Patch(insurance_required: required, insurance_min_liability: required ? minLiability : nil))
                .eq("id", value: leaseID).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func review(policyID: String, accept: Bool, note: String?) async throws {
        struct Params: Encodable { let p_id: String; let p_accept: Bool; let p_note: String? }
        do { try await client.rpc("review_tenant_insurance", params: Params(p_id: policyID, p_accept: accept, p_note: note)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func file(for policy: Domain.TenantInsurancePolicy) async throws -> URL {
        do {
            let data = try await client.storage.from(Domain.TenantInsurancePolicy.bucket).download(path: policy.filePath)
            let folder = FileManager.default.temporaryDirectory.appending(path: "insurance/\(policy.id)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = (policy.filePath as NSString).pathExtension
            let url = folder.appending(path: "Proof of insurance.\(ext.isEmpty ? "pdf" : ext)")
            try data.write(to: url, options: .completeFileProtection)
            return url
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    // MARK: Tenant

    func myStatus() async throws -> TenantInsuranceStatus? {
        do { return try await client.rpc("tenant_insurance_status").execute().value }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func submit(_ draft: TenantInsuranceDraft) async throws {
        guard draft.isReady, let data = draft.file else { throw AppError.validation("Add the insurer, the end date and the proof.") }
        struct Params: Encodable {
            let p_insurer: String
            let p_policy_number: String?
            let p_liability: Decimal?
            let p_starts_on: String
            let p_expires_on: String
            let p_file_path: String
        }
        do {
            let folder: String = try await client.rpc("tenant_insurance_folder").execute().value
            let ext = draft.contentType == "application/pdf" ? "pdf" : "jpg"
            let path = "\(folder)/\(UUID().uuidString.lowercased()).\(ext)"
            try await client.storage.from(Domain.TenantInsurancePolicy.bucket)
                .upload(path, data: data, options: FileOptions(contentType: draft.contentType))
            try await client.rpc("submit_tenant_insurance", params: Params(
                p_insurer: draft.insurer.trimmingCharacters(in: .whitespaces),
                p_policy_number: draft.policyNumber.isEmpty ? nil : draft.policyNumber,
                p_liability: draft.liability,
                p_starts_on: SupabaseCoding.dateOnlyString(draft.startsOn),
                p_expires_on: SupabaseCoding.dateOnlyString(draft.expiresOn),
                p_file_path: path)).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
