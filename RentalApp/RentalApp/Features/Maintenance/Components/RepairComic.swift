//
//  RepairComic.swift
//  RentalApp (Purrperty)
//
//  Maintenance — A repair's story told as a manga page: one slanted panel
//  per event, oldest at the top, each with its time in a narration box.
//  The tenant's report opens it (in a shout bubble when it's urgent), and
//  a finished repair closes on the red paw seal.
//

import SwiftUI

struct RepairComicStrip: View {
    let ticket: MaintenanceTicket
    /// Newest first, as the timeline arrives.
    let events: [TenantEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The story so far")
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                report
                ForEach(Array(events.reversed().enumerated()), id: \.element.id) { index, event in
                    panel(event, index: index)
                }
                if ticket.status == .done { finale }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.Ink.banner))
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.Ink.shade).offset(x: 5, y: 6))
        }
    }

    // MARK: Panels

    /// The tenant's own words, first.
    private var report: some View {
        ComicPanel(slant: 10, flip: false, fill: Color(light: Color(hex: 0xEAF6FF), dark: Color(hex: 0x1D2A33))) {
            VStack(alignment: .leading, spacing: 10) {
                NarrationBox(text: ticket.createdAgo)
                HStack(alignment: .center, spacing: 10) {
                    Group {
                        if ticket.priority == .urgent {
                            ShoutBubble { Text("\(ticket.title)!").lineLimit(2) }
                        } else {
                            SayBubble(tail: .trailing) { Text("\u{201C}\(ticket.description)\u{201D}").lineLimit(3) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 4) {
                        DSAvatar(name: ticket.tenantName, size: .medium)
                            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                        Text(ticket.tenantName.split(separator: " ").first.map(String.init) ?? ticket.tenantName)
                            .font(DS.Typography.brand(.caption, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func panel(_ event: TenantEvent, index: Int) -> some View {
        ComicPanel(slant: index.isMultiple(of: 2) ? 8 : 6, flip: index.isMultiple(of: 2)) {
            VStack(alignment: .leading, spacing: 10) {
                NarrationBox(text: event.date, isGold: false)
                HStack(alignment: .top, spacing: 12) {
                    IconTile(symbol: event.icon, accent: accent(event.kind), size: 44, isPlain: event.kind == .neutral)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title)
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                        // The report panel already quotes the tenant.
                        if !event.detail.isEmpty, event.detail != ticket.description {
                            Text(event.detail)
                                .font(DS.Typography.brand(.subheadline))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The last panel of a finished repair: the paw seal.
    private var finale: some View {
        ComicPanel(slant: 12, flip: true, fill: DS.Ink.paper) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Fixed.")
                        .font(DS.Typography.brandFixed(26, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                    Text("Marked done. Nice work.")
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                PawSeal()
                    .overlay(alignment: .topTrailing) { SFXText(text: "THUD!", size: 18, fill: .white, tilt: 8).offset(x: 10, y: -14) }
            }
            .padding(.vertical, 6)
        }
    }

    private func accent(_ kind: DSStatusKind) -> DSAccent {
        switch kind {
        case .danger: .cherry
        case .warning: .gold
        case .success: .mint
        case .info: .sky
        default: .sky
        }
    }
}

/// A comic panel: paper, an ink edge, its top edge slanted one way.
struct ComicPanel<Content: View>: View {
    var slant: CGFloat = 8
    var flip = false
    var fill: Color = DS.Ink.paper
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = SlantedPanel(slant: slant, flip: flip)
        content()
            .padding(.horizontal, 14)
            .padding(.top, 12 + slant)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill))
            .overlay(shape.stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 3, lineJoin: .round)))
    }
}

struct SlantedPanel: Shape {
    var slant: CGFloat
    var flip: Bool

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + (flip ? 0 : slant)))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + (flip ? slant : 0)))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The red double-ringed paw seal stamped on a finished repair.
struct PawSeal: View {
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().strokeBorder(DS.Colors.brand, lineWidth: size * 0.045)
            Circle().strokeBorder(DS.Colors.brand, lineWidth: size * 0.03).padding(size * 0.09)
            VStack(spacing: 0) {
                Image(systemName: "pawprint.fill").font(.system(size: size * 0.3, weight: .bold))
                Text("DONE").font(DS.Typography.brandFixed(size * 0.19, weight: .bold)).kerning(1)
            }
            .foregroundStyle(DS.Colors.brand)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-14))
        .accessibilityElement()
        .accessibilityLabel("Done")
    }
}
