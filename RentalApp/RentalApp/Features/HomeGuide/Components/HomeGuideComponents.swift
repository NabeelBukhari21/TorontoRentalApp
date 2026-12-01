//
//  HomeGuideComponents.swift
//  RentalApp (Purrperty)
//
//  Home Guide — Pieces shared by the landlord's editor and the tenant's
//  guide: an entry card (private text hidden until tapped, with copy) and
//  a section header.
//

import SwiftUI
import UIKit

/// One guide entry as an ink card.
struct HomeGuideEntryCard: View {

    let entry: Domain.HomeGuideEntry
    var lift: InkLift = .soft
    /// Shows "Whole building" or "This unit" (landlord's view).
    var showsScope = false

    @State private var isRevealed = false
    @State private var didCopy = false
    @Environment(\.feedback) private var feedback

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(entry.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if entry.isPrivate {
                    Image(systemName: "lock.fill")
                        .font(DS.Typography.brandFixed(12, weight: .bold))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .accessibilityLabel("Private")
                }
            }

            if entry.isPrivate && !isRevealed {
                Text("••••••••••")
                    .font(DS.Typography.brand(.body, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .accessibilityLabel("Hidden")
            } else if !entry.body.isEmpty {
                Text(entry.body)
                    .font(DS.Typography.brand(.body, weight: .medium))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if entry.isPrivate || showsScope {
                HStack(spacing: 8) {
                    if showsScope {
                        InkChip(text: entry.isShared ? "Whole building" : "This unit",
                                symbol: entry.isShared ? "building.2.fill" : "door.left.hand.closed")
                    }
                    Spacer(minLength: 0)
                    if entry.isPrivate {
                        smallButton(isRevealed ? "Hide" : "Show", symbol: isRevealed ? "eye.slash.fill" : "eye.fill") {
                            withAnimation(DS.Motion.snappy) { isRevealed.toggle() }
                        }
                        smallButton(didCopy ? "Copied" : "Copy", symbol: didCopy ? "checkmark" : "doc.on.doc.fill") {
                            UIPasteboard.general.string = entry.body
                            feedback?.play(.tick)
                            didCopy = true
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 16, lift: lift)
        .accessibilityElement(children: .contain)
    }

    private func smallButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(DS.Typography.brand(.caption, weight: .bold))
                .foregroundStyle(DS.Ink.line)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .inkPanel(radius: 12, lift: .flat, line: 2, drop: CGSize(width: 2, height: 2))
        }
        .buttonStyle(DSPressStyle(scale: 0.94))
    }
}

/// A section's title with its symbol.
struct HomeGuideSectionHeader: View {
    let section: Domain.HomeGuideEntry.Section

    var body: some View {
        Label(section.title, systemImage: section.symbol)
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
            .labelStyle(GuideHeaderLabelStyle())
            .accessibilityAddTraits(.isHeader)
    }

    private struct GuideHeaderLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) {
                configuration.icon
                    .font(DS.Typography.brandFixed(13, weight: .bold))
                    .foregroundStyle(DS.Colors.textOnBrand)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DS.Colors.brand))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
                configuration.title
            }
        }
    }
}
