//
//  PaidInFull.swift
//  RentalApp (Purrperty)
//
//  Dashboard — Rent as a power-up. The collected amount counts up like a
//  power counter and lands on "CHING!"; the month every tenant pays in
//  full gets one impact frame, with a card to share.
//

import SwiftUI
import UIKit

// MARK: - Power counter

/// Counts up from zero the first time it shows, then lands on "CHING!".
/// Under Reduce Motion it shows the amount straight away.
struct PowerCounter: View {
    let amount: Int
    let format: (Int) -> String
    var size: CGFloat = 50

    @State private var shown = 0
    @State private var landed = false
    @State private var counting: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feedback) private var feedback

    var body: some View {
        Text(format(shown))
            .font(DS.Typography.brandFixed(size, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .overlay(alignment: .topTrailing) {
                if landed {
                    SFXText(text: "CHING!", size: 18, fill: DS.Ink.gold, tilt: 10)
                        .offset(x: 34, y: -12)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .accessibilityLabel(format(amount))
            .onAppear { count(to: amount) }
            .onChange(of: amount) { _, new in count(to: new) }
            .onDisappear { counting?.cancel() }
    }

    private func count(to target: Int) {
        counting?.cancel()
        guard !reduceMotion, target > 0, shown != target else { shown = target; return }
        let start = shown
        counting = Task { @MainActor in
            let steps = 24
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(28))
                guard !Task.isCancelled else { return }
                // Ease out: fast at first, settling on the number.
                let t = Double(step) / Double(steps)
                let eased = 1 - pow(1 - t, 3)
                shown = start + Int(Double(target - start) * eased)
            }
            shown = target
            feedback?.play(.coin(2))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { landed = true }
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.easeOut(duration: 0.3)) { landed = false }
        }
    }
}

// MARK: - Impact frame

/// The once-a-month moment every tenant has paid: focus lines, Purr
/// cheering, the total, and a card to share.
struct PaidInFullFrame: View {
    let amount: String
    let month: String
    let homes: Int
    let onClose: () -> Void

    @State private var hit = false
    @State private var shareImage: Image?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feedback) private var feedback
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            DS.Ink.paper.ignoresSafeArea()
            FocusLines(color: DS.Ink.gold.opacity(0.55), center: UnitPoint(x: 0.5, y: 0.42), count: 64)
                .ignoresSafeArea()
                .scaleEffect(hit || reduceMotion ? 1 : 1.6)
                .opacity(hit || reduceMotion ? 1 : 0)

            VStack(spacing: 18) {
                Spacer(minLength: 0)
                SFXText(text: "PAID IN FULL!", size: 46, fill: DS.Ink.gold, tilt: -6)
                    .scaleEffect(hit || reduceMotion ? 1 : 2.4)
                PurrMascot(mood: .moneyDance, size: 210)
                PaidInFullCard(amount: amount, month: month, homes: homes)
                    .padding(.horizontal, 24)
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    if let image = shareImage {
                        ShareLink(item: image, preview: SharePreview("Paid in full", image: image)) {
                            Label("Share card", systemImage: "square.and.arrow.up")
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .padding(.horizontal, 18)
                                .frame(height: 52)
                                .inkPanel(radius: 26, lift: .ink, line: 2.5, drop: CGSize(width: 3, height: 4))
                        }
                    }
                    Button(action: onClose) {
                        Text("Nice!")
                            .font(DS.Typography.brand(.headline, weight: .bold))
                            .foregroundStyle(DS.Colors.textOnBrand)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .inkPanel(radius: 26, lift: .ink, fill: DS.Colors.brand, line: 2.5, drop: CGSize(width: 3, height: 4))
                    }
                    .buttonStyle(SquishStyle(scale: 0.95))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .onAppear {
            shareImage = renderShareImage()
            feedback?.play(.celebrate)
            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.55)) { hit = true }
        }
        .accessibilityAddTraits(.isModal)
    }

    /// The card, rendered once for sharing. Amounts follow the Home
    /// privacy setting, since `amount` already does.
    private func renderShareImage() -> Image? {
        let renderer = ImageRenderer(content:
            PaidInFullCard(amount: amount, month: month, homes: homes, seal: Color("AccentColor"))
                .frame(width: 340)
                .padding(20)
                .background(DS.Ink.paper)
                .environment(\.colorScheme, colorScheme)
        )
        renderer.scale = displayScale
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// The shareable card: the month, the total, a seal.
struct PaidInFullCard: View {
    let amount: String
    let month: String
    let homes: Int
    var seal: Color = DS.Colors.brand

    var body: some View {
        InkBannerCard(title: "Rent · \(month)") {
            Text("Purrperty")
        } content: {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Every tenant paid")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                    Text(amount)
                        .font(DS.Typography.brandFixed(40, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("\(homes) \(homes == 1 ? "home" : "homes")")
                        .font(DS.Typography.brand(.footnote))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                PaidSeal(size: 84, ink: seal)
            }
        }
    }
}
