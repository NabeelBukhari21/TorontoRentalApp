//
//  TenantSignatures.swift
//  RentalApp (Purrperty)
//
//  Signatures — The tenant's side: documents sent to them to sign, in
//  their portal. They read it, agree to sign electronically, and sign when
//  it's their turn, or decline with a reason.
//

import SwiftUI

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
                PurrPlayStage(mood: .loading, game: .papers, purrSize: 220) { SayBubble { Text("Fetching your papers…") } }
                    .padding(.horizontal, 20)
                    .frame(maxHeight: .infinity)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let detail):
                page(detail)
            }
        }
        .background(DS.Colors.background)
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

    private func page(_ detail: EnvelopeDetail) -> some View {
        let me = mine(detail)
        let myTurn = me.map(detail.isTurn(of:)) ?? false
        let isDone = detail.envelope.status == .completed
        return PurrSheetPage(title: detail.envelope.title,
                             mood: isDone ? .leaseSigned : myTurn ? (hasOpened ? .signLease : .help) : .assistantIdle,
                             line: line(detail, me: me, myTurn: myTurn)) {
            InkStepTrack(names: ["Read", "Sign", "Sealed"], current: me?.status == .signed ? 2 : hasOpened ? 1 : 0, isComplete: isDone)
            // Until it's read, reading it is the button below.
            if hasOpened || !myTurn {
                InkTile(symbol: "doc.text.fill", accent: .sky, title: isDone ? "Open the signed copy" : "Read it again", action: read)
            }
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Who signs", info: "In this order. Once everyone has signed, you get a sealed copy.")
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(detail.signers) { signer in
                        SignerRow(signer: signer, isTurn: detail.isTurn(of: signer), isMe: signer.id == me?.id)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkPanel(radius: 18)
            }
            if myTurn {
                Button("Something's wrong? Decline") { isDeclining = true }
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        } footer: {
            if myTurn, let me {
                if hasOpened {
                    SakugaButton(title: "Sign It", symbol: "signature", isFullWidth: true, isLoading: viewModel.isWorking) { signing = me }
                } else {
                    SakugaButton(title: "Read It First", impact: .light, symbol: "doc.text.fill", isFullWidth: true, action: read)
                }
            } else {
                SakugaButton(title: "Done", impact: .light, isFullWidth: true) { dismiss() }
            }
        }
    }

    private func read() {
        hasOpened = true
        Task { await viewModel.openDocument() }
    }

    private func line(_ detail: EnvelopeDetail, me: Domain.SignatureSigner?, myTurn: Bool) -> String {
        if detail.envelope.status == .completed { return "All signed and sealed!" }
        if myTurn { return hasOpened ? "Happy with it? Let's sign!" : "Read it all first. Paws off the pen!" }
        return me?.status == .signed ? "You've signed. Waiting for the others." : "Not your turn yet."
    }
}
