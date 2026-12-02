//
//  SignatureRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — E-signatures on the demo backend.
//
//  The same rules as the server: signers sign in order, once, only while
//  the envelope is out; nothing changes after sending; every step is an
//  event; the document's fingerprint is checked before sealing. Files live
//  in Application Support; the demo seeds one document waiting for the
//  demo tenant, so the portal has something to sign.
//

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class InMemorySignatureRepository: SignatureRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "signatures.envelopes") private var envelopes: [Domain.SignatureEnvelope] = []
    @ObservationIgnored @WorkspaceLocal(saved: "signatures.signers") private var signers: [Domain.SignatureSigner] = []
    @ObservationIgnored @WorkspaceLocal(saved: "signatures.events") private var events: [Domain.SignatureEvent] = []
    @ObservationIgnored @WorkspaceLocal(saved: "signatures.seeded") private var seeded = false

    // MARK: Reads

    func envelopes(subjectKind: String?, subjectID: UUID?) async throws -> [EnvelopeDetail] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        return envelopes
            .filter { subjectKind == nil || ($0.subjectKind == subjectKind && $0.subjectID == subjectID) }
            .sorted { $0.createdAt > $1.createdAt }
            .map(detail)
    }

    func envelope(id: String) async throws -> EnvelopeDetail {
        try await SimulatedLatency.wait(.detail)
        seedIfNeeded()
        guard let envelope = envelopes.first(where: { $0.id.description == id }) else { throw AppError.notFound("Document") }
        return detail(envelope)
    }

    func waitingForMe(tenantID: String?, userID: String?) async throws -> [EnvelopeDetail] {
        try await SimulatedLatency.wait(.list)
        seedIfNeeded()
        let mine = signers.filter {
            (tenantID != nil && $0.tenantID?.rawValue == tenantID.map(SignerIdentity.uuid(for:)))
                || (userID != nil && $0.userID?.rawValue == userID.map(SignerIdentity.uuid(for:)))
        }
        let ids = Set(mine.map(\.envelopeID))
        return envelopes
            .filter { ids.contains($0.id) && $0.status != .draft }
            .sorted { $0.createdAt > $1.createdAt }
            .map(detail)
    }

    func documentURL(for envelope: Domain.SignatureEnvelope) async throws -> URL {
        guard let path = envelope.sealedPath ?? envelope.documentPath else { throw AppError.notFound("Document") }
        let stored = Self.folder.appending(path: path)
        guard FileManager.default.fileExists(atPath: stored.path) else { throw AppError.notFound("Document") }
        // A copy named after the document, for sharing.
        let name = envelope.title.replacingOccurrences(of: "/", with: "-") + (envelope.sealedPath == nil ? "" : " (signed)")
        let copy = FileManager.default.temporaryDirectory.appending(path: "\(name).pdf")
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: stored, to: copy)
        return copy
    }

    // MARK: Sending

    func send(_ draft: EnvelopeDraft) async throws -> EnvelopeDetail {
        try await SimulatedLatency.wait(.write)
        return try create(draft)
    }

    private func create(_ draft: EnvelopeDraft) throws -> EnvelopeDetail {
        if let problem = draft.problem { throw AppError.validation(problem) }
        let org = FakeBackend.shared.organization.id
        let id = Domain.Identifier<Domain.SignatureEnvelope>()
        let path = "\(id.description)/original.pdf"
        try write(draft.pdf, to: path)

        let now = Date.now
        let envelope = Domain.SignatureEnvelope(
            id: id, organizationID: org, title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            message: draft.message.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty, status: .sent,
            documentPath: path, documentSHA256: LocalSeal.sha256(draft.pdf), sealedPath: nil, sealedSHA256: nil,
            subjectKind: draft.subjectKind, subjectID: draft.subjectID, reminderEveryDays: draft.reminderEveryDays,
            createdBy: nil, sentAt: now, completedAt: nil, voidedAt: nil, voidReason: nil, createdAt: now, updatedAt: now
        )
        envelopes.append(envelope)
        for (index, signer) in draft.signers.enumerated() {
            signers.append(Domain.SignatureSigner(
                id: .init(), organizationID: org, envelopeID: id, position: index + 1,
                name: signer.name.trimmingCharacters(in: .whitespacesAndNewlines),
                email: signer.email.trimmingCharacters(in: .whitespaces).nilIfEmpty, role: signer.role,
                tenantID: signer.tenantID.map { .init(SignerIdentity.uuid(for: $0)) }, userID: signer.userID.map { .init(SignerIdentity.uuid(for: $0)) },
                status: .pending, viewedAt: nil, signedAt: nil, typedName: nil, consentAt: nil, signedIP: nil,
                declineReason: nil, lastRemindedAt: nil, reminderCount: 0, createdAt: now, updatedAt: now
            ))
        }
        log(id, nil, .created, nil)
        log(id, nil, .sent, nil)
        return detail(envelope)
    }

    func void(envelopeID: String, reason: String) async throws -> EnvelopeDetail {
        try await SimulatedLatency.wait(.write)
        guard var envelope = envelopes.first(where: { $0.id.description == envelopeID }) else { throw AppError.notFound("Document") }
        guard envelope.status == .sent || envelope.status == .signed else {
            throw AppError.validation("Only a document out for signature can be voided.")
        }
        envelope.status = .voided
        envelope.voidedAt = .now
        envelope.voidReason = reason.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        store(envelope)
        log(envelope.id, nil, .voided, nil, detail: envelope.voidReason)
        return detail(envelope)
    }

    // MARK: Signing

    func markViewed(signerID: String) async {
        guard let index = signers.firstIndex(where: { $0.id.description == signerID }), signers[index].status == .pending else { return }
        signers[index].status = .viewed
        signers[index].viewedAt = .now
        log(signers[index].envelopeID, signers[index].id, .viewed, signers[index].name)
    }

    func sign(signerID: String, typedName: String, signaturePNG: Data) async throws -> EnvelopeDetail {
        try await SimulatedLatency.wait(.write)
        guard let index = signers.firstIndex(where: { $0.id.description == signerID }),
              var envelope = envelopes.first(where: { $0.id == signers[index].envelopeID })
        else { throw AppError.notFound("Document") }
        let signer = signers[index]
        guard envelope.status == .sent else { throw AppError.validation("This document isn't out for signature.") }
        guard !signer.status.isDone else { throw AppError.validation("You've already answered this one.") }
        guard detail(envelope).isTurn(of: signer) else {
            throw AppError.validation("It's not your turn yet: someone before you still has to sign.")
        }
        let name = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError.validation("Type your full name to sign.") }
        guard signaturePNG.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { throw AppError.validation("Draw your signature to sign.") }

        try write(signaturePNG, to: "\(envelope.id.description)/signature-\(signer.id.description).png")
        signers[index].status = .signed
        signers[index].signedAt = .now
        signers[index].typedName = name
        signers[index].consentAt = .now
        signers[index].viewedAt = signers[index].viewedAt ?? .now
        log(envelope.id, signer.id, .signed, name)

        if signers.filter({ $0.envelopeID == envelope.id }).allSatisfy({ $0.status == .signed }) {
            envelope.status = .signed
            store(envelope)
            envelope = seal(envelope)
        }
        return detail(envelope)
    }

    func decline(signerID: String, reason: String?) async throws -> EnvelopeDetail {
        try await SimulatedLatency.wait(.write)
        guard let index = signers.firstIndex(where: { $0.id.description == signerID }),
              var envelope = envelopes.first(where: { $0.id == signers[index].envelopeID }),
              envelope.status == .sent, !signers[index].status.isDone
        else { throw AppError.validation("There's nothing here to decline.") }
        signers[index].status = .declined
        signers[index].declineReason = reason?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        envelope.status = .declined
        store(envelope)
        log(envelope.id, signers[index].id, .declined, signers[index].name, detail: signers[index].declineReason)
        return detail(envelope)
    }

    // MARK: Sealing

    private func seal(_ envelope: Domain.SignatureEnvelope) -> Domain.SignatureEnvelope {
        var envelope = envelope
        guard let path = envelope.documentPath,
              let original = try? Data(contentsOf: Self.folder.appending(path: path))
        else {
            log(envelope.id, nil, .sealFailed, nil, detail: "The original document couldn't be read.")
            return envelope
        }
        guard LocalSeal.sha256(original) == envelope.documentSHA256 else {
            log(envelope.id, nil, .sealFailed, nil, detail: "The document changed after it was sent. Nothing was sealed.")
            return envelope
        }
        let mine = signers.filter { $0.envelopeID == envelope.id }
        let signatures = mine.map { signer in
            LocalSeal.Signature(signer: signer, image: UIImage(contentsOfFile: Self.folder
                .appending(path: "\(envelope.id.description)/signature-\(signer.id.description).png").path))
        }
        guard let sealed = LocalSeal.seal(original: original, envelope: envelope,
                                          organization: FakeBackend.shared.organization.name,
                                          signatures: signatures, events: events.filter { $0.envelopeID == envelope.id }),
              (try? write(sealed, to: "\(envelope.id.description)/sealed.pdf")) != nil
        else {
            log(envelope.id, nil, .sealFailed, nil, detail: "The sealed copy couldn't be made.")
            return envelope
        }
        envelope.sealedPath = "\(envelope.id.description)/sealed.pdf"
        envelope.sealedSHA256 = LocalSeal.sha256(sealed)
        envelope.status = .completed
        envelope.completedAt = .now
        store(envelope)
        log(envelope.id, nil, .sealed, nil, detail: envelope.sealedSHA256)
        return envelope
    }

    // MARK: Storage

    private func detail(_ envelope: Domain.SignatureEnvelope) -> EnvelopeDetail {
        EnvelopeDetail(
            envelope: envelope,
            signers: signers.filter { $0.envelopeID == envelope.id }.sorted { $0.position < $1.position },
            events: events.filter { $0.envelopeID == envelope.id }.sorted { $0.at < $1.at }
        )
    }

    private func store(_ envelope: Domain.SignatureEnvelope) {
        var envelope = envelope
        envelope.updatedAt = .now
        envelopes.removeAll { $0.id == envelope.id }
        envelopes.append(envelope)
    }

    private func log(_ envelopeID: Domain.Identifier<Domain.SignatureEnvelope>, _ signerID: Domain.Identifier<Domain.SignatureSigner>?,
                     _ kind: Domain.SignatureEvent.Kind, _ actor: String?, detail: String? = nil) {
        events.append(Domain.SignatureEvent(id: UUID(), envelopeID: envelopeID, signerID: signerID, kind: kind,
                                            at: .now, actorName: actor, ip: nil, detail: detail))
    }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Signatures", directoryHint: .isDirectory)
    }

    private func write(_ data: Data, to path: String) throws {
        let url = Self.folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    // MARK: Demo seed

    /// One document waiting for the demo tenant, so the portal has
    /// something to sign: a parking agreement for their building.
    private func seedIfNeeded() {
        guard !seeded, FakeBackend.workspace == .demo else { return }
        seeded = true
        let backend = FakeBackend.shared
        guard let tenant = InMemoryTenantPortalRepository.demoTenant(in: backend) else { return }
        let pdf = SampleDocuments.parkingAgreement(tenant: tenant.fullName, landlord: backend.organization.name)
        let draft = EnvelopeDraft(
            title: "Parking agreement", message: "Here's the agreement for your parking spot. Sign when you've read it.",
            pdf: pdf,
            signers: [
                SignerDraft(name: tenant.fullName, email: tenant.email, role: .tenant, tenantID: tenant.id.description),
                // The demo owner's mock session id, so they can sign in the app.
                SignerDraft(name: backend.users.first?.fullName ?? "Landlord", role: .landlord,
                            userID: "usr_owner_0001"),
            ]
        )
        _ = try? create(draft)
    }
}

// MARK: - Sample documents

enum SampleDocuments {
    /// A one-page agreement, for the demo.
    static func parkingAgreement(tenant: String, landlord: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            pdf.beginPage()
            var y: CGFloat = 64
            func text(_ s: String, _ size: CGFloat, _ weight: UIFont.Weight = .regular) {
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: weight)]
                let box = CGSize(width: 500, height: 1000)
                let h = ceil((s as NSString).boundingRect(with: box, options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height)
                (s as NSString).draw(in: CGRect(x: 56, y: y, width: 500, height: h), withAttributes: attributes)
                y += h + 10
            }
            text("Parking Agreement", 22, .bold)
            text("Between \(landlord) (the landlord) and \(tenant) (the tenant).", 12)
            text("1. The landlord rents the tenant one parking spot at the back of the building, for $75 a month, due with the rent.", 12)
            text("2. Either side may end this agreement with 30 days' written notice. Ending it doesn't affect the tenancy.", 12)
            text("3. The spot is for one passenger vehicle in working order. No storage in the spot.", 12)
            text("4. This agreement is separate from the residential lease. Parking is a service the tenant may choose; it isn't a condition of the tenancy.", 12)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
