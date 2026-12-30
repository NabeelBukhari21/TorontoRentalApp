//
//  TenantRewardsViews.swift
//  RentalApp (Purrperty)
//
//  Tenant portal — The trophy room: a wall of medals that turn and catch
//  the light once earned. Tap one and it flips over to the costume it
//  unlocked for Purr, ready to wear. Just for fun: no perks are offered or
//  implied.
//

import SwiftUI

// MARK: - Home's card

/// The on-time streak and what's next, on Home. Opens the trophy room.
struct TenantTrophyCard: View {
    let rewards: TenantRewards

    var body: some View {
        InkBannerCard(title: "Your trophies") {
            Text("\(rewards.earned.count) of \(rewards.badges.count)")
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    TenantMedal(symbol: rewards.currentStreak > 0 ? "flame.fill" : "star.fill", isEarned: rewards.currentStreak > 0, size: 64)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(rewards.currentStreak == 1 ? "1 month" : "\(rewards.currentStreak) months")
                            .font(DS.Typography.brand(.title, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .contentTransition(.numericText())
                        Text("of rent on time")
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(DS.Typography.brandFixed(15, weight: .bold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                if let next = rewards.nextMilestone, let badge = rewards.badges.first(where: { $0.title == next.title }) {
                    HPGauge(value: Double(rewards.currentStreak) / Double(next.target), height: 18, ticks: false)
                        .padding(.trailing, 4)
                    Text("\(next.target - rewards.currentStreak) more to unlock Purr's \(badge.id.costumeTitle.lowercased())")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textPrimary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your trophies")
    }
}

// MARK: - Medal

/// A medal on a ribbon. Earned: gold, its rim turning slowly and a glint
/// crossing it now and then. Still to earn: pencilled in, with how far
/// along you are around the edge.
struct TenantMedal: View {
    let symbol: String
    let isEarned: Bool
    var progress: Double = 0
    var size: CGFloat = 92
    /// Turning and glinting is for the trophy room; elsewhere it rests.
    var isLively = false

    private var moves: Bool { isLively && !reduceMotion }
    @State private var isTurning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ribbon
            if isEarned { gold } else { pencilled }
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .black))
                .foregroundStyle(isEarned ? Color(hex: 0x2B1712) : DS.Colors.textTertiary)
        }
        .frame(width: size, height: size * 1.12, alignment: .top)
        .accessibilityHidden(true)
    }

    private var ribbon: some View {
        HStack(spacing: -size * 0.06) {
            tail.rotationEffect(.degrees(16), anchor: .top)
            tail.rotationEffect(.degrees(-16), anchor: .top)
        }
        .offset(y: size * 0.36)
        .opacity(isEarned ? 1 : 0.35)
    }

    private var tail: some View {
        RibbonTail()
            .fill(isEarned ? DS.Colors.brand : DS.Colors.surfaceRaised)
            .overlay(RibbonTail().stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)))
            .frame(width: size * 0.26, height: size * 0.5)
    }

    private var gold: some View {
        ZStack {
            // Its shadow turns with it but stays below.
            MedalRim().fill(DS.Ink.line)
                .rotationEffect(.degrees(isTurning ? 360 : 0))
                .offset(x: 2, y: 3)
            ZStack {
                MedalRim().fill(DS.Ink.gold)
                MedalRim().stroke(DS.Ink.line, style: StrokeStyle(lineWidth: size * 0.032, lineJoin: .round))
            }
            .rotationEffect(.degrees(isTurning ? 360 : 0))
            Circle().fill(DS.Ink.goldLight).padding(size * 0.15)
            Circle().strokeBorder(DS.Ink.line, lineWidth: size * 0.026).padding(size * 0.15)
            if moves { glint }
        }
        .frame(width: size * 0.92, height: size * 0.92)
        .onAppear {
            guard moves else { return }
            withAnimation(.linear(duration: 16).repeatForever(autoreverses: false)) { isTurning = true }
        }
    }

    private var glint: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing))
            .frame(width: size * 0.22)
            .rotationEffect(.degrees(24))
            .phaseAnimator([false, true]) { view, crossed in
                view.offset(x: crossed ? size : -size)
            } animation: { crossed in
                // Across, then a wait before the next.
                crossed ? .easeInOut(duration: 0.8).delay(2.4) : .linear(duration: 0.01)
            }
            .mask(Circle().padding(size * 0.16))
            .allowsHitTesting(false)
    }

    private var pencilled: some View {
        ZStack {
            Circle().fill(DS.Ink.paper)
            Circle().strokeBorder(DS.Ink.line.opacity(0.35), style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
            Circle().trim(from: 0, to: progress)
                .stroke(DS.Colors.brand, style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(size * 0.03)
        }
        .frame(width: size * 0.84, height: size * 0.84)
        .padding(size * 0.04)
    }
}

/// A scalloped edge.
private struct MedalRim: Shape {
    func path(in r: CGRect) -> Path {
        let bumps = 14, steps = bumps * 12
        var path = Path()
        for i in 0..<steps {
            let a = Double(i) / Double(steps) * 2 * .pi
            let reach = 0.94 + 0.06 * cos(a * Double(bumps))
            let p = CGPoint(x: r.midX + cos(a) * r.width / 2 * reach, y: r.midY + sin(a) * r.height / 2 * reach)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

private struct RibbonTail: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                       CGPoint(x: r.midX, y: r.maxY - r.height * 0.2), CGPoint(x: r.minX, y: r.maxY)])
        path.closeSubpath()
        return path
    }
}

// MARK: - Room

struct TenantTrophyRoom: View {
    let rewards: TenantRewards
    let closet: TenantCloset

    @State private var flipped: TenantRewards.Badge.ID?
    @Environment(\.feedback) private var feedback

    /// Earned first, then the nearest.
    private var badges: [TenantRewards.Badge] {
        rewards.badges.enumerated().sorted { a, b in
            if a.element.isEarned != b.element.isEarned { return a.element.isEarned }
            if a.element.progress != b.element.progress { return a.element.progress > b.element.progress }
            return a.offset < b.offset
        }
        .map(\.element)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PurrPlayStage(mood: closet.worn?.costume ?? .celebrate, mark: closet.worn == nil ? .sparkles : nil,
                              game: .trophies, purrSize: 220) {
                    SayBubble { Text(line).contentTransition(.opacity) }
                }
                if closet.worn != nil {
                    InkPick(title: "Just be Purr") {
                        feedback?.play(.deselect)
                        withAnimation(DS.Motion.bouncy) { closet.wear(nil) }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 18) {
                    ForEach(badges) { badge in
                        TrophyTile(badge: badge, isFlipped: flipped == badge.id, isWorn: closet.worn == badge.id) {
                            feedback?.play(badge.isEarned ? .coin(1) : .tap)
                            withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) {
                                flipped = flipped == badge.id ? nil : badge.id
                            }
                        } onWear: {
                            feedback?.play(.celebrate)
                            withAnimation(DS.Motion.bouncy) {
                                closet.wear(badge.id)
                                flipped = nil
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(DS.Colors.background)
        .navigationTitle("Trophies")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var line: String {
        if closet.worn != nil { return "How do I look? I'll wear it at Home!" }
        let count = rewards.earned.count
        return count == 0 ? "Pay on time and we fill this wall!" : "\(count) so far! Tap one to dress me up."
    }
}

/// One medal, and on its back the costume it unlocks.
private struct TrophyTile: View {
    let badge: TenantRewards.Badge
    let isFlipped: Bool
    let isWorn: Bool
    let onFlip: () -> Void
    let onWear: () -> Void

    var body: some View {
        FlipCard(angle: isFlipped ? 180 : 0) { front } back: { back }
            .frame(height: 208)
    }

    private var front: some View {
        Button(action: onFlip) {
            VStack(spacing: 6) {
                TenantMedal(symbol: badge.symbol, isEarned: badge.isEarned, progress: badge.progress, isLively: true)
                Text(badge.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(note)
                    .font(DS.Typography.brand(.caption))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(2, reservesSpace: true)
            }
            .multilineTextAlignment(.center)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inkPanel(radius: 22, lift: isWorn ? .hot : badge.isEarned ? .ink : .flat, line: badge.isEarned ? 3 : 2)
            .contentShape(.rect)
        }
        .buttonStyle(SquishStyle(scale: 0.95))
        .accessibilityLabel("\(badge.title). \(badge.detail)")
        .accessibilityValue(badge.isEarned ? (isWorn ? "Earned, Purr is wearing it" : "Earned") : "\(Int(badge.progress * 100)) percent there")
    }

    private var note: String {
        if isWorn { return "Purr's wearing it" }
        if badge.isEarned, badge.isDated, let day = badge.earnedOn { return day.formatted(.dateTime.month(.wide).year()) }
        return badge.detail
    }

    private var back: some View {
        VStack(spacing: 6) {
            Button(action: onFlip) {
                VStack(spacing: 2) {
                    if badge.isEarned {
                        PurrMascot(mood: badge.id.costume, size: 104, isInteractive: false)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 34, weight: .black))
                            .foregroundStyle(DS.Colors.textTertiary)
                            .frame(height: 104)
                    }
                    Text(badge.id.costumeTitle)
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(badge.id.costumeTitle), back to the medal")
            if badge.isEarned {
                InkPick(title: isWorn ? "On him now" : "Wear it", isOn: !isWorn, action: onWear)
                    .disabled(isWorn)
            } else {
                Text("Earn it to unlock")
                    .font(DS.Typography.brand(.caption))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .inkPanel(radius: 22, lift: badge.isEarned ? .ink : .flat, fill: badge.isEarned ? DS.Ink.goldLight.mix(with: DS.Ink.paper, by: 0.6) : DS.Ink.paper)
    }
}

/// Turns over like a card: the front to a quarter turn, then the back.
/// Only the side you can see exists, so a wall of them costs one Purr.
private struct FlipCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    nonisolated var animatableData: Double {
        get { MainActor.assumeIsolated { angle } }
        set { MainActor.assumeIsolated { angle = newValue } }
    }

    var body: some View {
        ZStack {
            if angle < 90 { front } else { back.scaleEffect(x: -1) }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.4)
    }
}
