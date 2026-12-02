//
//  SignatureComponents.swift
//  RentalApp (Purrperty)
//
//  Signatures — Pieces shared by the staff pages and the tenant portal: an
//  envelope card, a signer row, and the history timeline.
//

import SwiftUI

extension Domain.SignatureEnvelope.Status {
    var chipStyle: InkChip.Style {
        switch self {
        case .completed: .mint
        case .sent, .signed: .gold
        case .declined, .voided: .hot
        case .draft, .unknown: .plain
        }
    }
}

/// One envelope in a list.
struct EnvelopeCard: View {
    let detail: EnvelopeDetail
    var lift: InkLift = .soft

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(detail.envelope.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .lineLimit(2)
                Spacer(minLength: 0)
                InkChip(text: detail.envelope.status.title, style: detail.envelope.status.chipStyle)
            }
            Text(subtitle)
                .font(DS.Typography.brand(.caption, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
            SignerProgress(detail: detail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        let names = detail.signers.map(\.name).joined(separator: ", ")
        if let current = detail.currentSigner { return "Waiting for \(current.name) · \(names)" }
        return names
    }
}

/// One dot per signer, filled once they've signed.
struct SignerProgress: View {
    let detail: EnvelopeDetail

    var body: some View {
        HStack(spacing: 4) {
            ForEach(detail.signers) { signer in
                Capsule()
                    .fill(fill(signer))
                    .frame(height: 8)
                    .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 1.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(detail.signedCount) of \(detail.signers.count) signed")
    }

    private func fill(_ signer: Domain.SignatureSigner) -> Color {
        switch signer.status {
        case .signed: DS.Colors.accentMint
        case .declined: DS.Colors.brand
        default: detail.isTurn(of: signer) ? DS.Ink.gold : DS.Ink.paper
        }
    }
}

/// A signer, in order, with where they are.
struct SignerRow: View {
    let signer: Domain.SignatureSigner
    let isTurn: Bool
    /// The person looking at it: says "you" instead of "they".
    var isMe = false

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            Text("\(signer.position)")
                .font(DS.Typography.brandFixed(14, weight: .heavy))
                .foregroundStyle(signer.status == .signed ? DS.Ink.line : DS.Colors.textOnBrand)
                .frame(width: 30, height: 30)
                .background(Circle().fill(signer.status == .signed ? DS.Colors.accentMint : isTurn ? DS.Colors.brand : DS.Colors.textTertiary))
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
            VStack(alignment: .leading, spacing: 2) {
                Text(signer.name)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                Text(status)
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer(minLength: 0)
            InkChip(text: signer.role.title)
        }
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        switch signer.status {
        case .signed: "Signed \(signer.signedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")"
        case .declined: "Declined" + (signer.declineReason.map { ": \($0)" } ?? "")
        case .viewed: isTurn ? (isMe ? "Your turn" : "Opened it, hasn't signed yet") : "Opened it"
        case .pending, .unknown: isTurn ? (isMe ? "Your turn" : "Their turn") : "Waiting for the people before"
        }
    }
}

/// The envelope's history, oldest first.
struct SignatureTimeline: View {
    let events: [Domain.SignatureEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(events) { event in
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Image(systemName: event.kind.symbol)
                        .font(DS.Typography.brandFixed(12, weight: .bold))
                        .foregroundStyle(event.kind == .sealFailed || event.kind == .declined ? DS.Colors.brandInk : DS.Ink.line)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.kind.title + (event.actorName.map { " · \($0)" } ?? ""))
                            .font(DS.Typography.brand(.subheadline, weight: .semibold))
                            .foregroundStyle(DS.Ink.line)
                        Text(event.at.formatted(date: .abbreviated, time: .shortened) + (event.ip.map { " · \($0)" } ?? ""))
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                        if let detail = event.detail, event.kind != .sealed {
                            Text(detail)
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
