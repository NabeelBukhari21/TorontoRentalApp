//
//  ConditionReportRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Condition reports on the demo backend.
//
//  The demo's seeded inspections stay visible as history. New and edited
//  reports are kept per workspace; photos and signatures are files in
//  Application Support. The same rules as the server apply: a report the
//  tenant has signed can't change.
//

import Foundation
import Observation
import CryptoKit

@MainActor
@Observable
final class InMemoryConditionReportRepository: ConditionReportRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "conditionReports.saved") private var saved: [Domain.Inspection] = []

    // MARK: Reads

    func reports(unitID: String) async throws -> [Domain.Inspection] {
        try await SimulatedLatency.wait(.list)
        return all()
            .filter { $0.unitID?.description == unitID && $0.isConditionReport && $0.deletedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func report(id: String) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.detail)
        guard let report = all().first(where: { $0.id.description == id }) else {
            throw AppError.notFound("Report")
        }
        return report
    }

    func tenantReports(tenantID: String) async throws -> [Domain.Inspection] {
        try await SimulatedLatency.wait(.list)
        let leaseIDs = Set(FakeBackend.shared.leases.filter {
            $0.primaryTenantID.description == tenantID || $0.tenantIDs.contains { $0.description == tenantID }
        }.map(\.id))
        return all()
            .filter {
                $0.isConditionReport && $0.deletedAt == nil
                    && ($0.status == .inProgress || $0.status == .completed)
                    && $0.leaseID.map(leaseIDs.contains) == true
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Writes

    func start(_ kind: Domain.Inspection.Kind, unitID: String) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.write)
        let backend = FakeBackend.shared
        guard let unit = backend.units.first(where: { $0.id.description == unitID }) else {
            throw AppError.notFound("Unit")
        }
        let leases = backend.leases.filter { $0.unitID == unit.id }.sorted { $0.term.start > $1.term.start }
        let lease = leases.first { $0.status.isCurrent } ?? leases.first
        let baseline = kind == .moveOut
            ? all().filter { $0.kind == .moveIn && $0.unitID == unit.id && $0.deletedAt == nil
                             && (lease == nil || $0.leaseID == lease?.id) }
                .max { $0.createdAt < $1.createdAt }
            : nil

        let report = Domain.Inspection(
            organizationID: backend.organization.id,
            propertyID: unit.propertyID,
            unitID: unit.id,
            leaseID: lease?.id,
            kind: kind,
            status: .inProgress,
            scheduledFor: .now,
            findings: baseline.map { ConditionReportTemplate.findings(continuing: $0.findings) }
                ?? ConditionReportTemplate.findings(
                    bedrooms: unit.bedrooms,
                    bathrooms: NSDecimalNumber(decimal: unit.bathrooms).intValue
                ),
            comparedToID: baseline?.id
        )
        store(report)
        return report
    }

    func save(findings: [Domain.Inspection.Finding], summary: String?, reportID: String) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.write)
        var report = try existing(reportID)
        guard !report.isLockedForEdits else {
            throw AppError.validation("This report is signed and can't be changed. Start a new one instead.")
        }
        report.findings = findings
        report.summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        report.updatedAt = .now
        store(report)
        return report
    }

    func addPhoto(_ jpeg: Data, findingID: UUID, reportID: String) async throws -> Domain.Attachment {
        let report = try existing(reportID)
        guard !report.isLockedForEdits else {
            throw AppError.validation("This report is signed and can't be changed.")
        }
        let name = "\(findingID.uuidString.prefix(8))-\(UUID().uuidString.prefix(8)).jpg"
        let path = try write(jpeg, reportID: reportID, name: name)
        return Domain.Attachment(kind: .image, storagePath: path, fileName: name, byteSize: jpeg.count)
    }

    func fileURL(path: String) async throws -> URL {
        let url = Self.folder.appending(path: path.replacingOccurrences(of: "local/", with: ""))
        guard FileManager.default.fileExists(atPath: url.path) else { throw AppError.notFound("File") }
        return url
    }

    func sendToTenant(reportID: String) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.write)
        var report = try existing(reportID)
        guard report.leaseID != nil else {
            throw AppError.validation("There's no lease on this unit, so there's no tenant to sign.")
        }
        report.status = report.staffSignedAt != nil && report.tenantSignedAt != nil ? .completed : .inProgress
        report.updatedAt = .now
        store(report)
        return report
    }

    func signAsStaff(reportID: String, name: String, signaturePNG: Data) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.write)
        var report = try existing(reportID)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError.validation("Type your full name to sign.") }
        report.staffSignaturePath = try write(signaturePNG, reportID: reportID, name: "staff-signature-\(UUID().uuidString.prefix(8)).png")
        report.staffSignerName = name
        report.staffSignedAt = .now
        if report.tenantSignedAt != nil {
            report.status = .completed
            report.completedAt = .now
        }
        report.updatedAt = .now
        store(report)
        return report
    }

    func signAsTenant(reportID: String, name: String, comments: String?, signaturePNG: Data) async throws -> Domain.Inspection {
        try await SimulatedLatency.wait(.write)
        var report = try existing(reportID)
        guard report.tenantSignedAt == nil else { throw AppError.validation("You've already signed this report.") }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError.validation("Type your full name to sign.") }
        report.tenantSignaturePath = try write(signaturePNG, reportID: reportID, name: "tenant-signature-\(UUID().uuidString.prefix(8)).png")
        report.tenantSignerName = name
        report.tenantComments = comments?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        report.tenantSignedAt = .now
        report.signedFindingsHash = ConditionReportHash.of(report.findings)
        if report.staffSignedAt != nil {
            report.status = .completed
            report.completedAt = .now
        }
        report.updatedAt = .now
        store(report)
        return report
    }

    // MARK: Storage

    private func all() -> [Domain.Inspection] {
        let overrides = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let seeded = FakeBackend.shared.inspections
        let seededIDs = Set(seeded.map(\.id))
        return seeded.map { overrides[$0.id] ?? $0 } + saved.filter { !seededIDs.contains($0.id) }
    }

    private func existing(_ id: String) throws -> Domain.Inspection {
        guard let report = all().first(where: { $0.id.description == id }) else { throw AppError.notFound("Report") }
        return report
    }

    private func store(_ report: Domain.Inspection) {
        saved.removeAll { $0.id == report.id }
        saved.append(report)
    }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "ConditionReports", directoryHint: .isDirectory)
    }

    private func write(_ data: Data, reportID: String, name: String) throws -> String {
        let directory = Self.folder.appending(path: reportID, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: name), options: [.atomic, .completeFileProtection])
        return "local/\(reportID)/\(name)"
    }
}

// MARK: - Hash

/// The same fingerprint the server keeps when a tenant signs.
enum ConditionReportHash {
    static func of(_ findings: [Domain.Inspection.Finding]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(findings)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
