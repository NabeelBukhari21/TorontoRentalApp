//
//  ScreeningRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Screening on the demo backend. A request moves through
//  the steps the real company's webhook would report: waiting for consent,
//  in progress, done, a few seconds apart, so the screens can be seen
//  working. Results and reports are clearly marked as samples. The rules
//  match the server's request_screening: complete applications only, one
//  open request per person, an email to write to.
//

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class InMemoryScreeningRepository: ScreeningRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "screening.requests") private var saved: [Domain.ScreeningRequest] = []
    private let applications: InMemoryApplicationRepository

    /// How long each demo step takes.
    static let consentAfter: TimeInterval = 6
    static let doneAfter: TimeInterval = 15

    init(applications: InMemoryApplicationRepository) {
        self.applications = applications
    }

    func screenings(applicationID: String) async throws -> [Domain.ScreeningRequest] {
        try await SimulatedLatency.wait(.list)
        advance()
        return saved.filter { $0.applicationID.description == applicationID }.sorted { $0.createdAt < $1.createdAt }
    }

    func request(personID: String, checks: [Domain.ScreeningRequest.Check],
                 payer: Domain.ScreeningRequest.Payer) async throws -> Domain.ScreeningRequest {
        try await SimulatedLatency.wait(.write)
        let all = try await applications.applications(listingID: nil)
        guard let detail = all.first(where: { $0.people.contains { $0.id.description == personID } }),
              let person = detail.people.first(where: { $0.id.description == personID }) else {
            throw AppError.notFound("Applicant")
        }
        guard [.submitted, .approved].contains(detail.application.status) else {
            throw AppError.validation("Ask for screening once the application is complete.")
        }
        guard person.isDone else { throw AppError.validation("They haven't sent their part yet.") }
        guard person.email != nil else {
            throw AppError.validation("They need an email address: the screening company writes to them there.")
        }
        let checks = Array(Set(checks.filter { $0 != .unknown })).sorted { $0.rawValue < $1.rawValue }
        guard !checks.isEmpty else { throw AppError.validation("Choose at least one check.") }
        guard !saved.contains(where: { $0.personID == person.id && $0.status.isOpen }) else {
            throw AppError.validation("Screening is already under way for them.")
        }
        let request = Domain.ScreeningRequest(
            id: .init(), organizationID: detail.application.organizationID, applicationID: detail.application.id,
            personID: person.id, provider: "certn", checks: checks, payer: payer, status: .invited,
            inviteURL: nil, results: [], reportPath: nil, failure: nil, completedAt: nil,
            createdAt: .now, updatedAt: .now)
        saved.append(request)
        return request
    }

    func cancel(requestID: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = saved.firstIndex(where: { $0.id.description == requestID }),
              [.requested, .invited, .actionNeeded].contains(saved[index].status) else {
            throw AppError.validation("It can't be cancelled now.")
        }
        saved[index].status = .cancelled
        saved[index].updatedAt = .now
    }

    func reportURL(_ request: Domain.ScreeningRequest) async throws -> URL {
        try await SimulatedLatency.wait(.detail)
        guard request.status == .complete else { throw AppError.validation("The report isn't ready yet.") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "screening/\(request.id)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Screening report.pdf")
        try Self.samplePDF(request).write(to: url, options: .completeFileProtection)
        return url
    }

    func checkDocument(_ document: Domain.ApplicationDocument) async throws -> Domain.ApplicationDocument {
        try await SimulatedLatency.wait(.write)
        try await Task.sleep(for: .seconds(1))
        var checked = document
        checked.checkStatus = .looksOK
        checked.checkNote = "Sample result: no signs of editing were found."
        checked.checkedAt = .now
        applications.replaceDocument(checked)
        return checked
    }

    // MARK: Demo progress

    /// Moves requests along as the company's webhook would.
    private func advance(now: Date = .now) {
        for index in saved.indices where saved[index].status.isOpen {
            let age = now.timeIntervalSince(saved[index].createdAt)
            if age >= Self.doneAfter {
                saved[index].status = .complete
                saved[index].results = Self.sampleResults(saved[index])
                saved[index].completedAt = saved[index].createdAt.addingTimeInterval(Self.doneAfter)
                saved[index].updatedAt = now
            } else if age >= Self.consentAfter, saved[index].status == .invited {
                saved[index].status = .inProgress
                saved[index].updatedAt = now
            }
        }
    }

    /// Steady per person, so the same applicant always reads the same.
    static func sampleResults(_ request: Domain.ScreeningRequest) -> [Domain.ScreeningRequest.Result] {
        let seed = request.personID.rawValue.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return request.checks.map { check in
            switch check {
            case .credit:
                .init(check: .credit, outcome: .clear, score: 640 + seed % 150, summary: "Sample: no collections or bankruptcies.")
            case .criminal:
                .init(check: .criminal, outcome: .clear, score: nil, summary: nil)
            case .tenantRecords:
                .init(check: .tenantRecords, outcome: seed % 3 == 0 ? .notAvailable : .clear, score: nil, summary: nil)
            case .unknown:
                .init(check: .unknown, outcome: .unknown, score: nil, summary: nil)
            }
        }
    }

    private static func samplePDF(_ request: Domain.ScreeningRequest) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let heading: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 24)]
            let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: UIColor.darkGray]
            "Screening report (sample)".draw(at: CGPoint(x: 56, y: 72), withAttributes: heading)
            let lines = request.results.map { result in
                "\(result.check.title): \(result.outcome.title)\(result.score.map { " · score \($0)" } ?? "")"
            }
            (lines + ["", "Sample from the Purrperty demo. On the live service this is the report from \(request.providerName)."])
                .joined(separator: "\n")
                .draw(in: CGRect(x: 56, y: 120, width: 500, height: 400), withAttributes: body)
        }
    }
}
