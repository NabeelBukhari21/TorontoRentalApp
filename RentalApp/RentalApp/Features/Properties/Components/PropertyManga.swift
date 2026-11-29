//
//  PropertyManga.swift
//  RentalApp (Purrperty)
//
//  Properties — A home's page, drawn as a manga: its status sheet (a rank
//  and five stat bars, the weakest in cherry with Purr saying why), its
//  tenants as character cards, and what happened lately in narration
//  boxes.
//

import SwiftUI

// MARK: - Status sheet

struct PropertyStatusCard: View {
    let property: Property
    let status: PropertyStatus
    let tenants: [PropertyTenantRow]
    let conversations: [Conversation]

    var body: some View {
        InkBannerCard(title: "Status") {
            Text("\(property.unitCount) \(property.unitCount == 1 ? "unit" : "units")")
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 8) {
                        Text(status.rank)
                            .font(DS.Typography.brandFixed(48, weight: .bold))
                            .foregroundStyle(Color(hex: 0x2B1712))
                            .frame(width: 74, height: 74)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.gold))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 3.5))
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.line).offset(x: 4, y: 5))
                            .rotationEffect(.degrees(-6))
                        Text("RANK")
                            .font(DS.Typography.brand(.caption, weight: .bold))
                            .kerning(1)
                            .foregroundStyle(DS.Colors.textPrimary)
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Rank \(status.rank)")

                    VStack(spacing: 9) {
                        ForEach(status.stats) { stat in
                            row(stat, isWeakest: stat == status.weakest)
                        }
                    }
                }
                if let weakest = status.weakest {
                    HStack(alignment: .center, spacing: 4) {
                        PurrMascot(mood: .urgentIssue, size: 64, isInteractive: false)
                            .padding(-6)
                        SayBubble(tail: .leading) { Text(reason(for: weakest)) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 8)
                    }
                }
            }
        }
    }

    private func row(_ stat: PropertyStatus.Stat, isWeakest: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isWeakest ? "\(stat.name) !" : stat.name)
                .font(DS.Typography.brand(.subheadline, weight: isWeakest ? .bold : .semibold))
                .foregroundStyle(isWeakest ? DS.Colors.brandInk : DS.Colors.textPrimary)
                .frame(width: 68, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HPGauge(value: stat.value, fill: isWeakest ? DS.Colors.brand : DS.Ink.gold,
                    highlight: isWeakest ? DS.Ink.cherryLight : DS.Ink.goldLight, height: 15, ticks: false)
            Text("\(stat.score)")
                .font(DS.Typography.brand(.subheadline, weight: .bold))
                .foregroundStyle(isWeakest ? DS.Colors.brandInk : DS.Colors.textPrimary)
                .frame(width: 30, alignment: .trailing)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stat.name), \(stat.score) out of 100")
    }

    /// Why the weakest stat is weak, in Purr's words.
    private func reason(for stat: PropertyStatus.Stat) -> String {
        switch stat.name {
        case "Rented":
            return "\(stat.name) is the weak spot: \(property.vacantCount) \(property.vacantCount == 1 ? "unit sits" : "units sit") empty."
        case "On time":
            let behind = tenants.count { $0.rentKind == .danger }
            return "\(stat.name) is the weak spot: \(behind) behind on rent."
        case "Fixes":
            return "Fixes is the weak spot: \(property.openRequests) repairs open, \(property.urgentRequests) urgent."
        case "Leases":
            return "Leases is the weak spot: some end within 60 days."
        default:
            let waiting = conversations.count { $0.unreadCount > 0 }
            return "Replies is the weak spot: \(waiting) \(waiting == 1 ? "chat has" : "chats have") unread messages."
        }
    }
}

// MARK: - Cast

/// The home's tenants as character cards: a face, their unit, and how
/// their rent stands.
struct PropertyCast: View {
    let tenants: [PropertyTenantRow]
    let vacant: Int
    let onOpen: (PropertyTenantRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The cast")
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(tenants) { tenant in
                        Button { onOpen(tenant) } label: { card(tenant) }
                            .buttonStyle(SquishStyle(scale: 0.95))
                    }
                    if vacant > 0 { emptyCard }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private func card(_ tenant: PropertyTenantRow) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                DSAvatar(name: tenant.name, size: .large)
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 3))
                Text(tenant.name)
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                InkChip(text: tenant.unit)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Screentone(color: DS.Ink.shade.opacity(0.5), spacing: 7, dot: 1.2))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DS.Ink.line, lineWidth: 2))
            VStack(spacing: 3) {
                line("Rent", tenant.rentKind == .danger ? "Overdue" : "On time", hot: tenant.rentKind == .danger)
                line("Lease to", tenant.leaseEnds, hot: false)
            }
            .padding(.top, 8)
            .padding(.horizontal, 4)
        }
        .padding(6)
        .frame(width: 156)
        .inkPanel(radius: 14, lift: tenant.rentKind == .danger ? .hot : .ink)
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: String, _ value: String, hot: Bool) -> some View {
        HStack {
            Text(label).foregroundStyle(DS.Colors.textSecondary)
            Spacer(minLength: 4)
            Text(value).fontWeight(.bold).foregroundStyle(hot ? DS.Colors.brandInk : DS.Colors.textPrimary)
        }
        .font(DS.Typography.brand(.caption))
        .lineLimit(1)
    }

    private var emptyCard: some View {
        Text(vacant == 1 ? "1 unit is empty" : "\(vacant) units are empty")
            .font(DS.Typography.brand(.subheadline, weight: .semibold))
            .foregroundStyle(DS.Colors.textSecondary)
            .multilineTextAlignment(.center)
            .padding(12)
            .frame(width: 140, height: 150)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Colors.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])))
    }
}

// MARK: - Lately

/// What's open at this home, each under a narration box with when.
struct PropertyLately: View {
    let property: Property
    let requests: [PropertyRequestRow]
    let onOpen: (PropertyRequestRow) -> Void

    var body: some View {
        if !requests.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Lately at \(property.name)")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(requests.prefix(4).enumerated()), id: \.element.id) { index, request in
                    VStack(alignment: .leading, spacing: -4) {
                        NarrationBox(text: index == 0 ? "Meanwhile, \(request.time)…" : request.time, isGold: index == 0)
                            .zIndex(1)
                            .padding(.leading, 10)
                        Button { onOpen(request) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(request.title)
                                        .font(DS.Typography.brand(.headline, weight: .semibold))
                                        .foregroundStyle(DS.Colors.textPrimary)
                                    Text("\(request.unit) · \(request.status)")
                                        .font(DS.Typography.brand(.footnote))
                                        .foregroundStyle(request.kind == .danger ? DS.Colors.brandInk : DS.Colors.textSecondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(DS.Colors.textSecondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 16)
                            .padding(.bottom, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .inkPanel(radius: 16, lift: request.kind == .danger ? .hot : .soft)
                        }
                        .buttonStyle(SquishStyle(scale: 0.97))
                        .disabled(request.requestID == nil)
                    }
                }
            }
        }
    }
}
