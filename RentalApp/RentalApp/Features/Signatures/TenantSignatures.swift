//
//  TenantSignatures.swift
//  RentalApp (Purrperty)
//
//  Signatures — The tenant's side: documents sent to them to sign, in
//  their portal. They read it, agree to sign electronically, and sign when
//  it's their turn, or decline with a reason.
//

import SwiftUI

/// The portal Home's list. Opening one is the page's job (sheets on List
/// sections don't present reliably).
struct TenantSignaturesSection: View {
    let envelopes: [EnvelopeDetail]
    let tenantID: String?
    let onOpen: (EnvelopeDetail) -> Void

    var body: some View {
        Section("To sign") {
            ForEach(envelopes) { detail in
                Button { onOpen(detail) } label: {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: needsMe(detail) ? "signature" : detail.envelope.status == .completed ? "checkmark.seal.fill" : "hourglass")
                            .font(DS.Typography.brandFixed(16, weight: .bold))
                            .foregroundStyle(needsMe(detail) ? DS.Colors.brandInk : DS.Colors.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(detail.envelope.title)
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Ink.line)
                            Text(needsMe(detail) ? "Ready for you to read and sign" : detail.envelope.status.title)
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
            }
        }
        .inkFormRows()
    }

    private func needsMe(_ detail: EnvelopeDetail) -> Bool {
        guard let current = detail.currentSigner, let tenantID else { return false }
        return current.tenantID?.rawValue == SignerIdentity.uuid(for: tenantID)
    }
}

/// One document, for the tenant.
struct TenantEnvelopeView: View {

    @State private var viewModel: EnvelopeDetailViewModel
    @State private var signing: Domain.SignatureSigner?
    @State private var isDeclining = false
    @State private var declineReason = ""
    @State private var hasOpened = false
    let tenantID: String?
    private let repository: SignatureRepositoryProtocol
    @Environment(\.dismiss) private var dismiss

    init(envelopeID: String, tenantID: String?, container: AppContainer) {
        _viewModel = State(initialValue: EnvelopeDetailViewModel(envelopeID: envelopeID, container: container))
        self.tenantID = tenantID
        self.repository = container.lifecycle.signatures
    }

    private func mine(_ detail: EnvelopeDetail) -> Domain.SignatureSigner? {
        guard let tenantID else { return nil }
        return detail.signers.first { $0.tenantID?.rawValue == SignerIdentity.uuid(for: tenantID) }
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 3).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let detail):
                content(detail)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle(viewModel.detail?.envelope.title ?? "Document")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .sheet(isPresented: Binding(get: { viewModel.previewURL != nil },
                                    set: { if !$0 { viewModel.previewURL = nil } })) {
            if let url = viewModel.previewURL {
                PDFPreviewSheet(url: url, title: viewModel.detail?.envelope.title ?? "")
            }
        }
        .sheet(item: $signing) { signer in
            SignReportSheet(
                title: "Sign",
                statement: "Your signature, name, time and device are recorded in the document's history. You'll get the sealed copy once everyone has signed.",
                suggestedName: signer.name,
                requiresConsent: true
            ) { name, _, png in
                await viewModel.sign(signer, name: name, png: png)
            }
        }
        .alert("Decline to sign?", isPresented: $isDeclining) {
            TextField("Why (optional)", text: $declineReason)
            Button("Decline", role: .destructive) {
                Task {
                    if let signer = viewModel.detail.flatMap(mine) {
                        _ = try? await repository.decline(signerID: signer.id.description, reason: declineReason)
                        await viewModel.load()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your landlord is told, with your reason.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            await viewModel.load()
            if let signer = viewModel.detail.flatMap(mine) { await repository.markViewed(signerID: signer.id.description) }
        }
    }

    private func content(_ detail: EnvelopeDetail) -> some View {
        let me = mine(detail)
        let myTurn = me.map(detail.isTurn(of:)) ?? false
        return ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                MascotGuide(mood: myTurn ? .help : detail.envelope.status == .completed ? .success : .assistantIdle,
                            message: myTurn
                                ? "Open the document and read it all. When you're ready, sign below. If something's wrong, decline and say why."
                                : detail.envelope.status == .completed ? "Everyone signed. The sealed copy has every signature and its history."
                                : me?.status == .signed ? "You've signed. Waiting for the others." : "Not your turn yet.",
                            mascotSize: 80)
                DSButton(title: detail.envelope.sealedPath == nil ? "Read the document" : "Open the signed copy",
                         icon: "doc.text", variant: myTurn ? .secondary : .primary, isFullWidth: true) {
                    hasOpened = true
                    Task { await viewModel.openDocument() }
                }
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    ForEach(detail.signers) { signer in
                        SignerRow(signer: signer, isTurn: detail.isTurn(of: signer), isMe: signer.id == me?.id)
                    }
                }
                .padding(14)
                .inkPanel(radius: 16, lift: .soft)
                if myTurn, let me {
                    DSButton(title: "Sign", icon: "signature", isFullWidth: true, isLoading: viewModel.isWorking) { signing = me }
                    if !hasOpened {
                        Text("Read the document before you sign.")
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    DSButton(title: "Decline", variant: .ghost, isFullWidth: true) { isDeclining = true }
                }
            }
            .padding(DS.Spacing.lg)
        }
    }
}
