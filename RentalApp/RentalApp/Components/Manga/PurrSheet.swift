//
//  PurrSheet.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — A short task in a sheet, the manga way: an ink close
//  button, the title, Purr leaning in with a word of help, ink fields, and
//  one big button at the bottom. For a job's quote, visit and wrap-up.
//

import SwiftUI

struct PurrSheet<Content: View>: View {
    let title: String
    let mood: PurrMood
    /// What Purr says about it.
    let line: String
    let actionTitle: String
    var canSubmit = true
    var isWorking = false
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(title)
                        .font(DS.Typography.brand(.title, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    InkIconButton(symbol: "xmark", label: "Close") { dismiss() }
                }
                HStack(spacing: 14) {
                    PurrMascot(mood: mood, size: 116, surprisesOnTap: true)
                        .padding(-6)
                    SayBubble(tail: .leading) {
                        Text(line).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                content()
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DS.Colors.background)
        .safeAreaInset(edge: .bottom) {
            SakugaButton(title: actionTitle, isFullWidth: true, isLoading: isWorking, action: action)
                .disabled(!canSubmit || isWorking)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 14)
                .background {
                    DS.Colors.background
                        .overlay(alignment: .top) { Rectangle().fill(DS.Ink.line).frame(height: 2) }
                        .ignoresSafeArea(edges: .bottom)
                }
        }
        .sakugaScreen()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// A labelled ink panel in a sheet or page: the label, what goes in it,
/// and a line of help below.
struct InkField<Content: View>: View {
    let label: String
    var help: String? = nil
    /// Help that says something's wrong.
    var isProblem = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            content()
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkPanel(radius: 18, lift: isProblem ? .hot : .soft)
            if let help { InkHelp(text: help, isProblem: isProblem) }
        }
    }
}

/// The small print under a field.
struct InkHelp: View {
    let text: String
    var isProblem = false

    var body: some View {
        Label {
            Text(text)
        } icon: {
            if isProblem { Image(systemName: "exclamationmark.triangle.fill") }
        }
        .font(DS.Typography.brand(.footnote))
        .foregroundStyle(isProblem ? DS.Colors.brandInk : DS.Colors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
    }
}

/// A chip you pick: a day, a time, a ready-made phrase.
struct InkPick: View {
    let title: String
    var detail: String? = nil
    var isOn = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                if let detail {
                    Text(detail).font(DS.Typography.brand(.caption, weight: .semibold))
                }
                Text(title).font(DS.Typography.brand(.subheadline, weight: .bold))
            }
            .lineLimit(1)
            .foregroundStyle(isOn ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: detail == nil ? 44 : 54)
            .inkPanel(radius: 14, lift: isOn ? .ink : isEnabled ? .soft : .flat, fill: isOn ? DS.Colors.brand : DS.Ink.paper,
                      line: 2.5, drop: CGSize(width: 2, height: 3))
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(SquishStyle(scale: 0.93))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
