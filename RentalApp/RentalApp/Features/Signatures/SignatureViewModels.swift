//
//  SignatureViewModels.swift
//  RentalApp (Purrperty)
//
//  Signatures — The list of documents out for signature, one document's
//  page, and sending a new one.
//

import Foundation
import Observation
import OSLog
import UniformTypeIdentifiers

// MARK: - List

@MainActor
@Observable
final class EnvelopeListViewModel {

    private(set) var state: LoadState<[EnvelopeDetail]> = .idle
    private let repository: SignatureRepositoryProtocol
    let session: AuthSession?

    init(repository: SignatureRepositoryProtocol, session: AuthSession?) {
        self.repository = repository
        self.session = session
    }

    var all: [EnvelopeDetail] { state.value ?? [] }

    /// Waiting on the signed-in person right now.
    var waitingOnMe: [EnvelopeDetail] {
        all.filter { detail in detail.currentSigner.map { SignerIdentity.isMe($0, session: session) } ?? false }
    }
    var outForSignature: [EnvelopeDetail] {
        let mine = Set(waitingOnMe.map(\.id))
        return all.filter { ($0.envelope.status == .sent || $0.envelope.status == .signed) && !mine.contains($0.id) }
    }
    var finished: [EnvelopeDetail] {
        all.filter { [.completed, .declined, .voided].contains($0.envelope.status) }
    }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await repository.envelopes(subjectKind: nil, subjectID: nil))
        } catch is CancellationError {
        } catch {
            AppLog.sync.failure("Envelopes load failed", error: error)
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }
}

// MARK: - Detail

@MainActor
@Observable
final class EnvelopeDetailViewModel {

    let envelopeID: String
    private(set) var state: LoadState<EnvelopeDetail> = .idle
    var previewURL: URL?
    var shared: SharedLink?
    var errorMessage: String?
    private(set) var isWorking = false

    private let repository: SignatureRepositoryProtocol
    private let links: PublicLinkServiceProtocol
    let session: AuthSession?

    init(envelopeID: String, container: AppContainer) {
        self.envelopeID = envelopeID
        self.repository = container.lifecycle.signatures
        self.links = container.lifecycle.publicLinks
        self.session = container.auth.currentSession
    }

    var detail: EnvelopeDetail? { state.value }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await repository.envelope(id: envelopeID))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    func openDocument() async {
        guard let envelope = detail?.envelope else { return }
        do {
            previewURL = try await repository.documentURL(for: envelope)
        } catch {
            errorMessage = "The document couldn't be opened."
        }
    }

    func isMe(_ signer: Domain.SignatureSigner) -> Bool { SignerIdentity.isMe(signer, session: session) }

    /// A signing link for someone without the app.
    func shareLink(for signer: Domain.SignatureSigner) async {
        do {
            shared = try await links.issue(.signing, for: signer.id.rawValue, lasting: 30 * 86_400)
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "The link couldn't be made."
        }
    }

    func sign(_ signer: Domain.SignatureSigner, name: String, png: Data) async -> Bool {
        await work {
            state = .loaded(try await repository.sign(signerID: signer.id.description, typedName: name, signaturePNG: png))
        }
    }

    func void(reason: String) async {
        _ = await work {
            state = .loaded(try await repository.void(envelopeID: envelopeID, reason: reason))
        }
    }

    private func work(_ body: () async throws -> Void) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        do {
            try await body()
            return true
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't go through. Try again."
            return false
        }
    }
}

// MARK: - New

@MainActor
@Observable
final class NewEnvelopeViewModel {

    var title: String
    var message = ""
    var pdf: Data?
    var fileName: String?
    var signers: [SignerDraft]
    var reminderEveryDays = 3
    let subjectKind: String?
    let subjectID: UUID?
    private(set) var tenants: [Tenant] = []
    private(set) var isSending = false
    var errorMessage: String?

    private let repository: SignatureRepositoryProtocol
    private let tenantRepository: TenantRepositoryProtocol
    let session: AuthSession?

    /// Prefilled when another feature (a lease) sends its own document.
    init(container: AppContainer, prefill: EnvelopeDraft? = nil) {
        repository = container.lifecycle.signatures
        tenantRepository = container.tenants
        session = container.auth.currentSession
        title = prefill?.title ?? ""
        message = prefill?.message ?? ""
        pdf = prefill?.pdf
        fileName = prefill.map { _ in "Generated document" }
        signers = prefill?.signers ?? []
        subjectKind = prefill?.subjectKind
        subjectID = prefill?.subjectID
    }

    var draft: EnvelopeDraft {
        EnvelopeDraft(title: title, message: message, pdf: pdf ?? Data(), signers: signers,
                      reminderEveryDays: reminderEveryDays, subjectKind: subjectKind, subjectID: subjectID)
    }

    var problem: String? { draft.problem }

    func loadTenants() async {
        guard tenants.isEmpty else { return }
        let query = TenantQuery(filter: .all, sort: SortOrder(.name, .ascending), page: PageRequest(page: 0, size: 200))
        tenants = (try? await tenantRepository.tenants(matching: query, forceRefresh: false).items) ?? []
    }

    func pick(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            errorMessage = "That file couldn't be read."
            return
        }
        pdf = data
        fileName = url.lastPathComponent
        if title.isEmpty { title = url.deletingPathExtension().lastPathComponent }
    }

    func addMe() {
        guard let session, !signers.contains(where: { $0.userID == session.userID }) else { return }
        signers.append(SignerDraft(name: session.fullName, email: session.email, role: .landlord, userID: session.userID))
    }

    func add(_ tenant: Tenant) {
        guard !signers.contains(where: { $0.tenantID == tenant.id }) else { return }
        signers.append(SignerDraft(name: tenant.name, email: tenant.email, role: .tenant, tenantID: tenant.id))
    }

    func addSomeoneElse() {
        signers.append(SignerDraft(name: "", role: .guarantor))
    }

    func send() async -> EnvelopeDetail? {
        isSending = true
        defer { isSending = false }
        do {
            return try await repository.send(draft)
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "It didn't send. Try again."
            return nil
        }
    }
}
