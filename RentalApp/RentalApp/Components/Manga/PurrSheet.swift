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

    var body: some View {
        PurrSheetPage(title: title, mood: mood, line: line, content: content) {
            SakugaButton(title: actionTitle, isFullWidth: true, isLoading: isWorking, action: action)
                .disabled(!canSubmit || isWorking)
        }
    }
}

/// The same sheet with a bottom of its own: hold to sign, back and next.
struct PurrSheetPage<Content: View, Footer: View>: View {
    let title: String
    let mood: PurrMood
    let line: String
    /// Instead of just closing, when there's something to lose.
    var onClose: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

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
                    InkIconButton(symbol: "xmark", label: "Close") { if let onClose { onClose() } else { dismiss() } }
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
            footer()
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity)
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

/// A field's name, with an "i" in front when there's more to say.
struct InkLabel: View {
    let text: String
    var info: String? = nil

    var body: some View {
        HStack(spacing: 0) {
            if let info {
                SakugaHint(text: info, glyph: "i")
                    .padding(.leading, -9)
                    .padding(.trailing, -3)
            }
            Text(text)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
        }
        .frame(minHeight: info == nil ? 0 : 26)
        .padding(.vertical, info == nil ? 0 : -9)
    }
}

/// A labelled ink panel in a sheet or page. Its help waits behind an "i";
/// only a problem is spelled out below.
struct InkField<Content: View>: View {
    let label: String
    var help: String? = nil
    /// Help that says something's wrong.
    var isProblem = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkLabel(text: label, info: isProblem ? nil : help)
            content()
                .font(DS.Typography.brand(.body))
                .foregroundStyle(DS.Colors.textPrimary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkPanel(radius: 18, lift: isProblem ? .hot : .soft)
            if let help, isProblem { InkHelp(text: help, isProblem: true) }
        }
    }
}

/// A big button with a picture: a choice, or a way in. Two or more to a
/// row, where a list of long bars would be all words.
struct InkTile: View {
    let symbol: String
    var accent: DSAccent = .cherry
    let title: String
    var detail: String? = nil
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            InkTileFace(symbol: symbol, accent: accent, title: title, detail: detail, isOn: isOn)
        }
        .buttonStyle(SquishStyle(scale: 0.94))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Tiles two to a row, each row one height. An odd one out takes the whole
/// row, so there's never a hole beside it.
struct InkTileGrid: Layout {
    var spacing = CGSize(width: 16, height: 18)

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(range: Range<Int>, width: CGFloat, height: CGFloat)] {
        stride(from: 0, to: subviews.count, by: 2).map { start in
            let range = start..<min(start + 2, subviews.count)
            let each = range.count == 2 ? (width - spacing.width) / 2 : width
            let height = range.map { subviews[$0].sizeThatFits(.init(width: each, height: nil)).height }.max() ?? 0
            return (range, each, height)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 340, height: 0)).width
        let rows = rows(subviews, width: width)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing.height * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            for (column, index) in row.range.enumerated() {
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (row.width + spacing.width), y: y),
                                      proposal: .init(width: row.width, height: row.height))
            }
            y += row.height + spacing.height
        }
    }
}

/// `InkTile`'s face alone, for a photo picker or a link to wear.
struct InkTileFace: View {
    let symbol: String
    var accent: DSAccent = .cherry
    let title: String
    var detail: String? = nil
    var isOn = false

    var body: some View {
        VStack(spacing: 8) {
            IconTile(symbol: symbol, accent: accent, size: 48)
            VStack(spacing: 1) {
                Text(title)
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(isOn ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
                if let detail {
                    Text(detail)
                        .font(DS.Typography.brand(.caption))
                        .foregroundStyle(isOn ? DS.Colors.textOnBrand : DS.Colors.textSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 116, maxHeight: .infinity)
        .inkPanel(radius: 20, lift: isOn ? .ink : .soft, fill: isOn ? DS.Colors.brand : DS.Ink.paper)
        .contentShape(.rect)
    }
}

/// Agreeing to something: the words in full, and a paw to press.
struct InkConsent: View {
    let text: String
    @Binding var isOn: Bool
    @Environment(\.feedback) private var feedback

    var body: some View {
        Button {
            feedback?.play(.stamp)
            withAnimation(DS.Motion.bouncy) { isOn.toggle() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "checkmark" : "pawprint.fill")
                    .font(DS.Typography.brandFixed(18, weight: .black))
                    .foregroundStyle(isOn ? Color(hex: 0x2B1712) : DS.Ink.tone)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isOn ? DS.Colors.accentMint : DS.Colors.surfaceRaised))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                Text(text)
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14)
            .inkPanel(radius: 18, lift: isOn ? .soft : .hot)
            .contentShape(.rect)
        }
        .buttonStyle(SquishStyle(scale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(isOn ? "Agreed" : "Not agreed")
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { isOn.toggle() }
    }
}

/// How far along something is: a few stops, a paw on the one it's at.
struct InkStepTrack: View {
    let names: [String]
    let current: Int
    /// Past the last stop.
    var isComplete = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(names.indices, id: \.self) { i in
                let isPast = i < current || isComplete
                let isHere = i == current && !isComplete
                VStack(spacing: 6) {
                    ZStack {
                        Circle().fill(isPast ? DS.Colors.accentMint : isHere ? DS.Colors.brand : DS.Colors.surfaceRaised)
                        Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5)
                        Image(systemName: isPast ? "checkmark" : "pawprint.fill")
                            .font(DS.Typography.brandFixed(14, weight: .bold))
                            .foregroundStyle(isPast ? Color(hex: 0x2B1712) : isHere ? DS.Colors.textOnBrand : DS.Ink.tone)
                    }
                    .frame(width: 38, height: 38)
                    .scaleEffect(isHere ? 1.15 : 1)
                    Text(names[i])
                        .font(DS.Typography.brand(.caption, weight: isHere ? .bold : .medium))
                        .foregroundStyle(isHere ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                // The line to the next stop, behind both.
                .background(alignment: .top) {
                    if i < names.count - 1 {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(isPast ? DS.Colors.accentMint : DS.Ink.tone)
                                .frame(width: max(0, proxy.size.width - 38), height: 5)
                                .offset(x: proxy.size.width / 2 + 19, y: 16.5)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 14)
        .inkPanel(radius: 18)
        .accessibilityElement()
        .accessibilityLabel("Step \(min(current + 1, names.count)) of \(names.count): \(names[min(current, names.count - 1)])")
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
