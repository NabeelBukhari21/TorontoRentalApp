//
//  ConditionReportViewModel.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — One report: rate each item, add notes and photos,
//  compare with move-in, sign, send to the tenant, file the PDF.
//  Edits save themselves a moment after the last change.
//

import Foundation
import Observation
import OSLog
import UIKit

@MainActor
@Observable
final class ConditionReportViewModel {

    typealias Finding = Domain.Inspection.Finding

    let reportID: String

    private(set) var state: LoadState<Domain.Inspection> = .idle
    private(set) var baseline: Domain.Inspection?
    private(set) var placeName = ""
    /// The editable copy; saved after edits settle.
    private(set) var findings: [Finding] = []
    var summary = "" { didSet { if summary != oldValue && !isApplying { scheduleSave() } } }
    /// True while a loaded report is copied in, so that isn't a "change".
    private var isApplying = false
    private(set) var isSaving = false
    private(set) var isUploading = false
    var errorMessage: String?
    /// The filed PDF, ready to share.
    private(set) var pdfURL: URL?

    private let repository: ConditionReportRepositoryProtocol
    private let properties: PropertyRepositoryProtocol
    private let documents: DocumentRepositoryProtocol
    private var saveTask: Task<Void, Never>?

    init(reportID: String, container: AppContainer) {
        self.reportID = reportID
        self.repository = container.lifecycle.conditionReports
        self.properties = container.properties
        self.documents = container.documents
    }

    var report: Domain.Inspection? { state.value }
    var isLocked: Bool { report?.isLockedForEdits ?? false }

    /// Rooms in report order, each with its items.
    var rooms: [(room: String, findings: [Finding])] {
        var order: [String] = []
        for finding in findings where !order.contains(finding.room ?? finding.area) {
            order.append(finding.room ?? finding.area)
        }
        return order.map { room in (room, findings.filter { ($0.room ?? $0.area) == room }) }
    }

    var concerns: Int { findings.filter { $0.severity == .major || $0.severity == .hazard }.count }

    func baseline(for finding: Finding) -> Finding? {
        baseline?.findings.first { $0.matchKey == finding.matchKey }
    }

    // MARK: Loading

    func load() async {
        if state.value == nil { state = .loading }
        do {
            let report = try await repository.report(id: reportID)
            apply(report)
            if let compared = report.comparedToID {
                baseline = try? await repository.report(id: compared.description)
            }
            if placeName.isEmpty, let unitID = report.unitID,
               let unit = try? await properties.unit(id: unitID.description) {
                placeName = "\(unit.unit.displayName) · \(unit.propertyName)"
            }
        } catch is CancellationError {
        } catch {
            AppLog.sync.failure("Condition report load failed", error: error)
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    private func apply(_ report: Domain.Inspection) {
        isApplying = true
        defer { isApplying = false }
        state = .loaded(report)
        findings = report.findings
        summary = report.summary ?? ""
    }

    // MARK: Editing

    func setSeverity(_ severity: Finding.Severity, for id: UUID) {
        edit(id) { $0.severity = severity }
    }

    func setNotes(_ notes: String, for id: UUID) {
        edit(id) { $0.notes = notes.isEmpty ? nil : notes }
    }

    func addRoom(_ name: String) {
        let room = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !room.isEmpty, !isLocked else { return }
        for item in ["Walls", "Floor", "Lights and outlets"] {
            findings.append(Finding(area: "\(room) · \(item)", room: room, item: item))
        }
        scheduleSave()
    }

    func addPhoto(_ image: UIImage, to id: UUID) async {
        guard !isLocked, let jpeg = image.resizedForReport().jpegData(compressionQuality: 0.72) else { return }
        isUploading = true
        defer { isUploading = false }
        do {
            let attachment = try await repository.addPhoto(jpeg, findingID: id, reportID: reportID)
            edit(id) { $0.photos.append(attachment) }
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That photo didn't upload. Try again."
        }
    }

    func removePhoto(_ attachment: Domain.Attachment, from id: UUID) {
        edit(id) { $0.photos.removeAll { $0.id == attachment.id } }
    }

    func url(for attachment: Domain.Attachment) async -> URL? {
        try? await repository.fileURL(path: attachment.storagePath)
    }

    private func edit(_ id: UUID, _ change: (inout Finding) -> Void) {
        guard !isLocked, let index = findings.firstIndex(where: { $0.id == id }) else { return }
        change(&findings[index])
        scheduleSave()
    }

    private func scheduleSave() {
        guard state.value != nil, !isLocked else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    func save() async {
        guard !isLocked else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await repository.save(findings: findings, summary: summary, reportID: reportID)
            state = .loaded(saved)
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "Your changes didn't save. Try again."
        }
    }

    // MARK: Sign-off

    func sendToTenant() async {
        saveTask?.cancel()
        await save()
        do {
            apply(try await repository.sendToTenant(reportID: reportID))
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't send. Try again."
        }
    }

    func signAsStaff(name: String, signature: Data) async -> Bool {
        saveTask?.cancel()
        await save()
        do {
            apply(try await repository.signAsStaff(reportID: reportID, name: name, signaturePNG: signature))
            return true
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't sign. Try again."
            return false
        }
    }

    func signAsTenant(name: String, comments: String?, signature: Data) async -> Bool {
        do {
            apply(try await repository.signAsTenant(reportID: reportID, name: name, comments: comments, signaturePNG: signature))
            return true
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't sign. Try again."
            return false
        }
    }

    // MARK: PDF

    /// Renders the report, files it in Documents ▸ Inspections, and keeps
    /// the file ready to share.
    func fileReport() async {
        guard let report else { return }
        let staff = await image(at: report.staffSignaturePath)
        let tenant = await image(at: report.tenantSignaturePath)
        let data = ConditionReportPDF.render(.init(
            report: report, baseline: baseline, placeName: placeName,
            staffSignature: staff, tenantSignature: tenant
        ))
        let kind = report.kind == .moveOut ? "Move-out" : "Move-in"
        let name = "\(kind) report · \(placeName.isEmpty ? "Unit" : placeName) · \(report.createdAt.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())).pdf"
            .replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        do {
            try data.write(to: url, options: .atomic)
            let imported = try DocumentFiles.importCopy(of: url)
            try await documents.add(imported, folderID: "inspections")
            pdfURL = url
        } catch {
            errorMessage = "The PDF didn't save. Try again."
        }
    }

    private func image(at path: String?) async -> UIImage? {
        guard let path, let url = try? await repository.fileURL(path: path) else { return nil }
        if url.isFileURL { return UIImage(contentsOfFile: url.path) }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

private extension UIImage {
    /// Long edge 1600 px: enough to see damage, small enough to upload.
    func resizedForReport() -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > 1600 else { return self }
        let scale = 1600 / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
