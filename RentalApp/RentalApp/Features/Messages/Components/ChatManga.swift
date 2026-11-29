//
//  ChatManga.swift
//  RentalApp (Purrperty)
//
//  Messages — The thread drawn as a manga: speech bubbles with ink edges
//  and tails, Purr thinking out loud when a tenant describes a repair, and
//  "SENT!" lettering when a message goes.
//

import SwiftUI

// MARK: - Bubble shape

/// A chat speech bubble: rounded, with a tail at the bottom corner on the
/// speaker's side.
struct ChatSpeechShape: Shape {
    var isMine: Bool
    var radius: CGFloat = 18

    func path(in r: CGRect) -> Path {
        let body = Path(roundedRect: r, cornerRadius: min(radius, r.height / 2), style: .continuous)
        var tail = Path()
        if isMine {
            tail.move(to: CGPoint(x: r.maxX - 24, y: r.maxY - 1))
            tail.addLine(to: CGPoint(x: r.maxX + 6, y: r.maxY + 9))
            tail.addLine(to: CGPoint(x: r.maxX - 8, y: r.maxY - 12))
        } else {
            tail.move(to: CGPoint(x: r.minX + 24, y: r.maxY - 1))
            tail.addLine(to: CGPoint(x: r.minX - 6, y: r.maxY + 9))
            tail.addLine(to: CGPoint(x: r.minX + 8, y: r.maxY - 12))
        }
        return body.union(tail)
    }
}

// MARK: - Purr's offer

/// Purr, thinking: this sounds like a repair. Start one, or wave it off.
struct PurrRepairOffer: View {
    let prefill: RepairPrefill
    let onStart: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            PurrMascot(mood: .assistantIdea, size: 64, isInteractive: false)
                .padding(-6)
            VStack(alignment: .leading, spacing: 10) {
                ThinkBubble {
                    Text(prefill.priority == .urgent ? "Sounds urgent. Start a repair?" : "Sounds like a repair. Start one?")
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 12)
                HStack(spacing: 8) {
                    Button(action: onStart) {
                        Label("Start repair", systemImage: "wrench.and.screwdriver.fill")
                            .font(DS.Typography.brand(.subheadline, weight: .bold))
                            .foregroundStyle(DS.Colors.textOnBrand)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .inkPanel(radius: 20, lift: .ink, fill: DS.Colors.brand, line: 2.5, drop: CGSize(width: 2, height: 3))
                    }
                    .buttonStyle(SquishStyle(scale: 0.94))
                    Button("Not now", action: onDismiss)
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                }
                .padding(.leading, 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - SENT!

/// "SENT!" lettering that pops by the send button and fades.
struct SentBurst: View {
    let count: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SFXText(text: "SENT!", size: 22, fill: DS.Ink.gold, tilt: -10)
            .scaleEffect(shown ? 1 : 0.4)
            .opacity(shown ? 1 : 0)
            .offset(y: shown && !reduceMotion ? -10 : 0)
            .allowsHitTesting(false)
            .onChange(of: count) { _, _ in
                guard count > 0 else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.5)) { shown = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(1100))
                    withAnimation(.easeIn(duration: 0.25)) { shown = false }
                }
            }
    }
}
