//
//  InsuranceRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Tenant insurance on the demo backend. The first time the
//  workspace is read, each current lease gets a believable mix (covered,
//  ending soon, ended, waiting to be checked, missing). The demo tenant's
//  lease requires insurance and has none yet, so the tenant portal can hand
//  some in and the landlord can check it. Uploaded files are kept in the
//  app's own support folder; proof from the seed is a sample certificate.
//

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class InMemoryInsuranceRepository: InsuranceRepositoryProtocol {

    private struct Requirement: Codable, Hashable {
        var required: Bool
        var minLiability: Decimal?
    }

    @ObservationIgnored @WorkspaceLocal(saved: "insurance.requirements") private var savedRequirements: [String: Requirement]? = nil
    @ObservationIgnored @WorkspaceLocal(saved: "insurance.policies") private var savedPolicies: [Domain.TenantInsurancePolicy]? = nil
    /// Demo uploads, kept on the phone so the landlord sees the real file.
    private static var filesFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appending(path: "MockInsurance", directoryHint: .isDirectory)
    }

    private func storedFile(_ path: String) -> Data? {
        try? Data(contentsOf: Self.filesFolder.appending(path: path.replacingOccurrences(of: "/", with: "_")))
    }

    private func store(_ data: Data, at path: String) throws {
        try FileManager.default.createDirectory(at: Self.filesFolder, withIntermediateDirectories: true)
        try data.write(to: Self.filesFolder.appending(path: path.replacingOccurrences(of: "/", with: "_")), options: .completeFileProtection)
    }

    private var backend: FakeBackend { FakeBackend.shared }

    private var currentLeases: [Domain.Lease] {
        backend.leases.filter { $0.status == .active || $0.status == .expiring }.sorted { $0.id.description < $1.id.description }
    }

    private var demoTenantID: String? { InMemoryTenantPortalRepository.demoTenant(in: backend)?.id.description }

    // MARK: Seed

    private func requirements() -> [String: Requirement] {
        if let savedRequirements { return savedRequirements }
        var seeded: [String: Requirement] = [:]
        for (index, lease) in currentLeases.enumerated() {
            let required = lease.primaryTenantID.description == demoTenantID || index % 4 != 3
            seeded[lease.id.description] = Requirement(required: required, minLiability: required ? (index % 3 == 0 ? 2_000_000 : 1_000_000) : nil)
        }
        savedRequirements = seeded
        return seeded
    }

    private func policies() -> [Domain.TenantInsurancePolicy] {
        if let savedPolicies { return savedPolicies }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let insurers = ["APOLLO", "Square One", "TD Insurance", "Intact", "Desjardins", "Sonnet"]
        var seeded: [Domain.TenantInsurancePolicy] = []
        for (index, lease) in currentLeases.enumerated() where lease.primaryTenantID.description != demoTenantID {
            let plan: (days: Int, status: Domain.TenantInsurancePolicy.Status)? = switch index % 7 {
            case 0, 5: (210 + index, .accepted)
            case 1: (18, .accepted)
            case 2: (-12, .accepted)
            case 3: (300, .submitted)
            case 4: nil
            default: (120 + index, .accepted)
            }
            guard let plan, let expires = calendar.date(byAdding: .day, value: plan.days, to: today) else { continue }
            seeded.append(.init(
                id: UUID().uuidString, leaseID: lease.id.description, tenantID: lease.primaryTenantID.description,
                insurer: insurers[index % insurers.count], policyNumber: "TP-\(40_000 + index * 137)",
                liabilityAmount: index % 3 == 0 ? 2_000_000 : 1_000_000,
                startsOn: calendar.date(byAdding: .year, value: -1, to: expires), expiresOn: expires,
                filePath: "sample/\(lease.id)", status: plan.status, reviewNote: nil,
                reviewedAt: plan.status == .accepted ? calendar.date(byAdding: .day, value: -300, to: expires) : nil,
                createdAt: calendar.date(byAdding: .day, value: -330, to: expires) ?? today))
        }
        savedPolicies = seeded
        return seeded
    }

    private func latest(for leaseID: String) -> Domain.TenantInsurancePolicy? {
        policies().filter { $0.leaseID == leaseID }.max { $0.createdAt < $1.createdAt }
    }

    // MARK: Landlord

    func compliance() async throws -> [InsuranceComplianceRow] {
        try await SimulatedLatency.wait(.list)
        let requirements = requirements()
        return currentLeases.compactMap { lease -> InsuranceComplianceRow? in
            guard let tenant = backend.tenants.first(where: { $0.id == lease.primaryTenantID }) else { return nil }
            let unit = backend.units.first { $0.id == lease.unitID }
            let property = backend.properties.first { $0.id == lease.propertyID }
            let requirement = requirements[lease.id.description] ?? Requirement(required: false)
            let policy = latest(for: lease.id.description)
            return InsuranceComplianceRow(
                leaseID: lease.id.description, tenantID: tenant.id.description, tenantName: tenant.fullName,
                unitLabel: unit?.label ?? "Unit", propertyName: property?.name ?? "",
                required: requirement.required, minLiability: requirement.minLiability, policy: policy,
                state: .of(required: requirement.required, policy: policy))
        }
    }

    func setRequirement(leaseID: String, required: Bool, minLiability: Decimal?) async throws {
        try await SimulatedLatency.wait(.write)
        var all = requirements()
        all[leaseID] = Requirement(required: required, minLiability: required ? minLiability : nil)
        savedRequirements = all
    }

    func review(policyID: String, accept: Bool, note: String?) async throws {
        try await SimulatedLatency.wait(.write)
        let note = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !accept && (note ?? "").isEmpty { throw AppError.validation("Say what's missing so the tenant can fix it.") }
        var all = policies()
        guard let index = all.firstIndex(where: { $0.id == policyID }) else { throw AppError.notFound("Insurance") }
        all[index].status = accept ? .accepted : .rejected
        all[index].reviewNote = note?.isEmpty == false ? String(note!.prefix(300)) : nil
        all[index].reviewedAt = .now
        savedPolicies = all
    }

    func file(for policy: Domain.TenantInsurancePolicy) async throws -> URL {
        try await SimulatedLatency.wait(.detail)
        let stored = storedFile(policy.filePath)
        let data = stored ?? Self.sampleCertificate(policy)
        let folder = FileManager.default.temporaryDirectory.appending(path: "insurance/\(policy.id)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = stored == nil ? "pdf" : (policy.filePath as NSString).pathExtension
        let url = folder.appending(path: "Proof of insurance.\(ext.isEmpty ? "pdf" : ext)")
        try data.write(to: url, options: .completeFileProtection)
        return url
    }

    // MARK: Tenant

    func myStatus() async throws -> TenantInsuranceStatus? {
        try await SimulatedLatency.wait(.detail)
        guard let tenantID = demoTenantID, let lease = currentLeases.first(where: { $0.primaryTenantID.description == tenantID }) else { return nil }
        let requirement = requirements()[lease.id.description] ?? Requirement(required: false)
        return TenantInsuranceStatus(leaseID: lease.id.description, required: requirement.required,
                                     minLiability: requirement.minLiability, policy: latest(for: lease.id.description))
    }

    func submit(_ draft: TenantInsuranceDraft) async throws {
        try await SimulatedLatency.wait(.write)
        guard draft.isReady, let data = draft.file else { throw AppError.validation("Add the insurer, the end date and the proof.") }
        guard let status = try await myStatus(), let tenantID = demoTenantID else { throw AppError.validation("There's no current lease.") }
        let ext = draft.contentType == "application/pdf" ? "pdf" : "jpg"
        let path = "demo/\(tenantID)/\(UUID().uuidString).\(ext)"
        try store(data, at: path)
        var all = policies()
        all.append(.init(
            id: UUID().uuidString, leaseID: status.leaseID, tenantID: tenantID,
            insurer: String(draft.insurer.trimmingCharacters(in: .whitespaces).prefix(120)),
            policyNumber: draft.policyNumber.trimmingCharacters(in: .whitespaces).isEmpty ? nil : String(draft.policyNumber.prefix(60)),
            liabilityAmount: draft.liability, startsOn: draft.startsOn, expiresOn: draft.expiresOn, filePath: path,
            status: .submitted, reviewNote: nil, reviewedAt: nil, createdAt: .now))
        savedPolicies = all
    }

    // MARK: Sample proof

    private static func sampleCertificate(_ policy: Domain.TenantInsurancePolicy) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            let title: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22)]
            let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14)]
            "Certificate of tenant insurance (sample)".draw(at: CGPoint(x: 48, y: 56), withAttributes: title)
            let liability = policy.liabilityAmount.map { $0.formatted(.currency(code: "CAD").precision(.fractionLength(0))) } ?? "—"
            [
                "Insurer: \(policy.insurer)",
                "Policy number: \(policy.policyNumber ?? "—")",
                "Personal liability: \(liability)",
                "Coverage: \(policy.startsOn?.formatted(date: .long, time: .omitted) ?? "—") to \(policy.expiresOn.formatted(date: .long, time: .omitted))",
                "",
                "This is a sample made by Purrperty's demo.",
            ].joined(separator: "\n").draw(in: CGRect(x: 48, y: 110, width: 516, height: 400), withAttributes: body)
        }
    }
}
