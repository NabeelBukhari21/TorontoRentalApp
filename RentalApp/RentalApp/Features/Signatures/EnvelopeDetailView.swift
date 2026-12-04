//
//  EnvelopeDetailView.swift
//  RentalApp (Purrperty)
//
//  Signatures — One document out for signature: who's signed, whose turn it
//  is, a signing link for people without the app, signing yourself when
//  it's your turn, and the full history. The sealed copy opens once done.
//

import SwiftUI

struct EnvelopeDetailView: View {

    @State private var viewModel: EnvelopeDetailViewModel
    @State private var signing: Domain.SignatureSigner?
    @State private var isVoiding = false
    @State private var voidReason = ""

    init(envelopeID: String, container: AppContainer) {
        _viewModel = State(initialValue: EnvelopeDetailViewModel(envelopeID: envelopeID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let detail):
                content(detail)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle(viewModel.detail?.envelope.title ?? "Signature")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { viewModel.previewURL != nil },
                                    set: { if !$0 { viewModel.previewURL = nil } })) {
            if let url = viewModel.previewURL {
                PDFPreviewSheet(url: url, title: viewModel.detail?.envelope.title ?? "")
            }
        }
        .sheet(item: $signing) { signer in
            SignReportSheet(
                title: "Sign as \(signer.role.title.lowercased())",
                statement: "Read the document first. Your signature, name, time and device are recorded in its history.",
                suggestedName: signer.name,
                requiresConsent: true
            ) { name, _, png in
                await viewModel.sign(signer, name: name, png: png)
            }
        }
        .sheet(item: $viewModel.shared) { link in
            ShareLinkSheet(link: link)
        }
        .alert("Void this document?", isPresented: $isVoiding) {
            TextField("Why (optional)", text: $voidReason)
            Button("Void", role: .destructive) { Task { await viewModel.void(reason: voidReason) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nobody can sign it after this. Its history is kept.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private func content(_ detail: EnvelopeDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                summary(detail)
                signers(detail)
                InkBannerCard(title: "History", lift: .soft) {
                    SignatureTimeline(events: detail.events)
                }
                if detail.envelope.status.isOpen {
                    DSButton(title: "Void", icon: "xmark.circle", variant: .ghost, isFullWidth: true) { isVoiding = true }
                }
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }

    // MARK: Summary

    private func summary(_ detail: EnvelopeDetail) -> some View {
        InkBannerCard(title: "Document", lift: .ink) {
            InkChip(text: detail.envelope.status.title, style: detail.envelope.status.chipStyle)
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("\(detail.signedCount) of \(detail.signers.count) signed")
                    .font(DS.Typography.brand(.title2, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                SignerProgress(detail: detail)
                if let message = detail.envelope.message {
                    Text("“\(message)”")
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                DSButton(title: detail.envelope.sealedPath == nil ? "Open the document" : "Open the signed copy",
                         icon: detail.envelope.sealedPath == nil ? "doc.text" : "checkmark.seal.fill",
                         variant: .secondary, isFullWidth: true) {
                    Task { await viewModel.openDocument() }
                }
                if let hash = detail.envelope.sealedSHA256 ?? detail.envelope.documentSHA256 {
                    Text("\(detail.envelope.sealedSHA256 == nil ? "Fingerprint" : "Sealed fingerprint"): \(hash.prefix(16))…")
                        .font(.caption2.monospaced())
                        .foregroundStyle(DS.Colors.textSecondary)
                        .textSelection(.enabled)
                }
                if let reason = detail.envelope.voidReason {
                    Text("Voided: \(reason)")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.brandInk)
                }
            }
        }
    }

    // MARK: Signers

    private func signers(_ detail: EnvelopeDetail) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text("Signers, in order")
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(detail.signers) { signer in
                let isTurn = detail.isTurn(of: signer)
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    SignerRow(signer: signer, isTurn: isTurn, isMe: viewModel.isMe(signer))
                    if isTurn {
                        if viewModel.isMe(signer) {
                            DSButton(title: "It's your turn: sign", icon: "signature", isFullWidth: true,
                                     isLoading: viewModel.isWorking) { signing = signer }
                        } else if signer.tenantID != nil {
                            Text("They can sign in their tenant portal, or with a link.")
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        if !viewModel.isMe(signer) {
                            DSButton(title: "Share a signing link", icon: "link", variant: .secondary, size: .small) {
                                Task { await viewModel.shareLink(for: signer) }
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkPanel(radius: 16, lift: isTurn ? .hot : signer.status == .signed ? .flat : .soft)
            }
        }
    }
}

// MARK: - Share sheet

extension Domain.PublicLink.Kind {
    /// What the person receiving the link can do with it.
    var shareMessage: String {
        switch self {
        case .listing: "Send this link to anyone looking. It opens the listing on any phone or computer."
        case .application: "Send this link to them. It opens their own application, which they can fill in and send on any phone or computer."
        default: "Send this link to them. It opens the document and lets them sign on any phone or computer."
        }
    }

    /// Said honestly on the demo backend, where links can't open for others.
    var notLiveMessage: String {
        switch self {
        case .application: "Application links start working once Purrperty is connected to its server. Until then, the demo shows sample applications."
        case .listing: "Listing links start working once Purrperty is connected to its server."
        default: "Signing links start working once Purrperty is connected to its server. Until then, people sign in the app."
        }
    }
}

/// A link for someone without the app. On the demo backend it isn't live,
/// and says so instead of pretending.
struct ShareLinkSheet: View {
    let link: SharedLink
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                if link.isLive {
                    MascotGuide(mood: .inviteFriends, message: link.kind.shareMessage, mascotSize: 80)
                    Text(link.url.absoluteString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(DS.Spacing.md)
                        .inkPanel(radius: 12, lift: .flat, line: 2)
                    if let expires = link.expiresAt {
                        Text("Works until \(expires.formatted(date: .abbreviated, time: .omitted)).")
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    ShareLink(item: link.url) {
                        Label("Share the link", systemImage: "square.and.arrow.up")
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .foregroundStyle(DS.Colors.textOnBrand)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.Colors.brand))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    }
                } else {
                    MascotGuide(mood: .comingSoon, message: link.kind.notLiveMessage, mascotSize: 80)
                }
                Spacer()
            }
            .padding(DS.Spacing.lg)
            .navigationTitle("Signing link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

extension SharedLink: Identifiable {
    var id: String { url.absoluteString }
}
