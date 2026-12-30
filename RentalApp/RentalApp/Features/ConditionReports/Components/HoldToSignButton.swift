//
//  HoldToSignButton.swift
//  RentalApp (Purrperty)
//
//  Signatures — The button that signs: hold it and ink floods across while
//  a pen writes along it, harder and faster, until it lands. Then the page
//  is stamped SIGNED. Letting go early drains the ink and signs nothing.
//

import SwiftUI

struct HoldToSignButton: View {
    let isEnabled: Bool
    let isWorking: Bool
    let action: () -> Void

    @State private var ink: CGFloat = 0
    @State private var isHolding = false
    @State private var frame: CGRect = .zero
    @Environment(\.feedback) private var feedback
    @Environment(\.sakuga) private var stage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let hold = 1.1

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(isEnabled ? DS.Colors.brand : DS.Colors.surfaceRaised)
            InkFlood(progress: ink)
                .fill(Color(hex: 0x2B1712))
            Scribble()
                .trim(from: 0, to: ink)
                .stroke(DS.Ink.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .padding(.horizontal, 26)
                .padding(.vertical, 12)
            HStack(spacing: 10) {
                if isWorking { ProgressView().tint(.white) } else { Image(systemName: "signature") }
                Text(isWorking ? "Signing…" : isHolding ? "Keep holding…" : "Hold to Sign")
            }
            .font(DS.Typography.brand(.title3, weight: .bold))
            .foregroundStyle(isEnabled || isWorking ? .white : DS.Colors.textSecondary)
            .opacity(isHolding && !reduceMotion ? 0.35 : 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 3))
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(DS.Ink.line).offset(x: 4, y: 5))
        .frame(height: 62)
        .scaleEffect(isHolding && !reduceMotion ? 1 + ink * 0.05 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .contentShape(.rect)
        .onLongPressGesture(minimumDuration: Self.hold, maximumDistance: 60) { fire() } onPressingChanged: { press($0) }
        .allowsHitTesting(isEnabled && !isWorking)
        .accessibilityElement()
        .accessibilityLabel(isWorking ? "Signing" : "Sign")
        .accessibilityHint("Touch and hold")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if isEnabled, !isWorking { fire() } }
        .onChange(of: isWorking) { _, working in
            if !working { withAnimation(.easeOut(duration: 0.3)) { ink = 0 } }
        }
    }

    private func press(_ pressing: Bool) {
        isHolding = pressing
        if pressing {
            feedback?.play(.charge(0.5))
            withAnimation(.easeIn(duration: Self.hold)) { ink = 1 }
            guard !reduceMotion else { return }
            // Ink flecks off the nib as it goes.
            for i in 1...5 {
                stage?.later(i * 190) {
                    guard isHolding else { return }
                    let x = frame.minX + frame.width * pow(Double(i) / 5.8, 1.7)
                    stage?.shards(x, frame.minY, n: 3 + i, speed: 90 + Double(i) * 34, size: 4)
                }
            }
        } else if !isWorking {
            withAnimation(.easeOut(duration: 0.25)) { ink = 0 }
        }
    }

    private func fire() {
        isHolding = false
        ink = 1
        feedback?.play(.stamp)
        if !reduceMotion {
            stage?.burst(frame.midX, frame.midY, r: 120, spikes: 17)
            stage?.ring(frame.midX, frame.midY, rx: 170, ry: 46)
            stage?.slash(frame.midX, frame.midY - 20, len: 330, ang: -0.16)
        }
        action()
    }
}

/// Ink filling from the leading edge, its front a wave.
private struct InkFlood: Shape {
    var progress: CGFloat
    var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func path(in r: CGRect) -> Path {
        guard progress > 0 else { return Path() }
        let front = -16 + (r.width + 32) * progress
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY))
        for i in 0...16 {
            let t = CGFloat(i) / 16
            path.addLine(to: CGPoint(x: front + sin(t * .pi * 3 + progress * 14) * 11, y: r.minY + r.height * t))
        }
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

/// A signature nobody can read, as they are.
private struct Scribble: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        for i in 0...140 {
            let t = Double(i) / 140
            let height = 0.42 * (1 - t * 0.55)
            let x = r.minX + r.width * t + sin(t * 46) * r.height * 0.22
            let y = r.midY - sin(t * 46 + 1.1) * r.height * height * (0.55 + 0.45 * sin(t * 9))
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

/// SIGNED, slammed on the page, with Purr and confetti.
struct SignedCelebration: View {
    @State private var hasLanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()
            if !reduceMotion { FocusLines().ignoresSafeArea().opacity(0.5) }
            VStack(spacing: 26) {
                PurrMascot(mood: .celebrate, size: 240, isInteractive: false)
                Text("SIGNED!")
                    .font(DS.Typography.brandFixed(54, weight: .bold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DS.Colors.brandInk, lineWidth: 6))
                    .rotationEffect(.degrees(-8))
                    .scaleEffect(hasLanded || reduceMotion ? 1 : 3.2)
                    .opacity(hasLanded || reduceMotion ? 1 : 0)
            }
            if !reduceMotion { OrgConfettiBurst().ignoresSafeArea().allowsHitTesting(false) }
        }
        .onAppear { withAnimation(.spring(response: 0.32, dampingFraction: 0.55).delay(0.12)) { hasLanded = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signed")
        .accessibilityAddTraits(.isModal)
    }
}
