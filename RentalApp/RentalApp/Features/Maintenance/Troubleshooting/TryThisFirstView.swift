//
//  TryThisFirstView.swift
//  RentalApp (Purrperty)
//
//  Maintenance — Before a tenant's request is sent: what their Home Guide
//  says about it, and a safe thing or two to check. One tap says it's
//  fixed; the big button sends it anyway.
//

import SwiftUI

struct TryThisFirstView: View {
    let tips: RepairTroubleshooting
    let onFixed: () -> Void
    let onSend: () -> Void
    @State private var tried: Set<String> = []
    @Environment(\.feedback) private var feedback

    var body: some View {
        PurrSheet(title: "Try this first", mood: .dailyTip, line: "Quick! See if this fixes it.",
                  actionTitle: "Still Broken, Send It", action: onSend) {
            if let entry = tips.guideEntry {
                InkBannerCard(title: "From your Home Guide", lift: .soft) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title).font(DS.Typography.brand(.headline, weight: .bold))
                        Text(tips.purrText ?? entry.body).font(DS.Typography.brand(.subheadline))
                    }
                    .foregroundStyle(DS.Colors.textPrimary)
                }
            }
            ForEach(tips.safeChecks, id: \.self) { check in
                let isDone = tried.contains(check)
                Button {
                    feedback?.play(.tick)
                    withAnimation(DS.Motion.bouncy) { if isDone { tried.remove(check) } else { tried.insert(check) } }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: isDone ? "checkmark" : "pawprint.fill")
                            .font(DS.Typography.brandFixed(16, weight: .black))
                            .foregroundStyle(isDone ? Color(hex: 0x2B1712) : DS.Ink.tone)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(isDone ? DS.Colors.accentMint : DS.Colors.surfaceRaised))
                            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                        Text(check)
                            .font(DS.Typography.brand(.body, weight: .medium))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .inkPanel(radius: 18)
                    .contentShape(.rect)
                }
                .buttonStyle(SquishStyle(scale: 0.98))
                .accessibilityAddTraits(isDone ? .isSelected : [])
            }
            InkPick(title: "That fixed it!", action: onFixed)
            InkHelp(text: "Smell gas, or see sparks, smoke or a flood? Leave and call 911.", isProblem: true)
        }
    }
}
