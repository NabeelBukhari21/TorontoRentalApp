//
//  EmptyJarStage.swift
//  RentalApp (Purrperty)
//
//  Accounting — No money yet, made fun: Purr beside an empty jar. Tap it
//  and a coin drops in with a clink while he dances; fill it and he goes
//  wild, then tips it out. Pretend coins, and the page says so.
//

import SwiftUI

struct EmptyJarStage: View {

    private static let capacity = 12
    private static let columns = 4
    private static let coin: CGFloat = 30

    @State private var coins = 0
    /// The coin on its way in.
    @State private var isFalling = false
    @State private var move: PurrMood?
    @State private var shout: String?
    @State private var round = 0
    @Environment(\.feedback) private var feedback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFull: Bool { coins >= Self.capacity }

    private var line: String {
        if isFull { return "RICH! Oh wait, they're pretend." }
        return coins == 0 ? "Not a cent! Drop a pretend coin in?" : "More! More!"
    }

    var body: some View {
        VStack(spacing: 4) {
            SayBubble { Text(line).contentTransition(.opacity) }
                .frame(maxWidth: 300)
                .zIndex(1)
            HStack(alignment: .bottom, spacing: -14) {
                jar
                PurrMascot(mood: move ?? .begging, size: 214, isInteractive: false)
                    .overlay(alignment: .top) {
                        if let shout {
                            SFXText(text: shout, size: 30).fixedSize()
                                .transition(.scale(scale: 0.3).combined(with: .opacity))
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .background { FocusLines().padding(.horizontal, -16).padding(.vertical, -20) }
        .contentShape(.rect)
        .onTapGesture { drop() }
        .animation(DS.Motion.smooth, value: line)
        // Fresh task per coin: he settles down after the last one.
        .task(id: round) { await react() }
        .accessibilityElement()
        .accessibilityLabel("Purr with an empty money jar. Nothing earned or spent yet this year.")
    }

    // MARK: Jar

    private var jar: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: -3) {
            RoundedRectangle(cornerRadius: 6)
                .fill(DS.Ink.gold)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.Ink.line, lineWidth: 3))
                .frame(width: 104, height: 16)
                // The lid hops as each coin goes by.
                .rotationEffect(.degrees(isFalling ? -16 : 0), anchor: .bottomLeading)
                .offset(y: isFalling ? -10 : 0)
            ZStack(alignment: .bottom) {
                shape.fill(DS.Colors.surfaceRaised)
                shape.fill(DS.Colors.accentSky.opacity(0.12))
                pile
                if coins == 0 { cobweb }
                shape.strokeBorder(DS.Ink.line, lineWidth: 3)
                Capsule().fill(DS.Colors.accentSky.opacity(0.35)).frame(width: 7, height: 62).offset(x: -52, y: -50)
            }
            .frame(width: 140, height: 134)
            .background(shape.fill(DS.Ink.line).offset(x: 4, y: 5))
        }
        .overlay(alignment: .top) {
            if isFalling { face.offset(y: -44).transition(.asymmetric(insertion: .offset(y: -90).combined(with: .opacity), removal: .identity)) }
        }
        .padding(.bottom, 12)
    }

    private var pile: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            ForEach(0..<coins, id: \.self) { i in
                let column = CGFloat(i % Self.columns), row = CGFloat(i / Self.columns)
                face
                    .rotationEffect(.degrees(Double((i * 37) % 30) - 15))
                    .offset(x: (column - 1.5) * 29 + (Int(row).isMultiple(of: 2) ? -3 : 3), y: -9 - row * 25)
                    .transition(.offset(y: -120).combined(with: .opacity))
            }
        }
    }

    private var face: some View {
        Circle().fill(DS.Ink.gold)
            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .overlay(Image(systemName: "pawprint.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.Ink.line))
            .frame(width: Self.coin, height: Self.coin)
    }

    /// Nobody's touched it in a while.
    private var cobweb: some View {
        Canvas { context, _ in
            let corner = CGPoint(x: 132, y: 8)
            var web = Path()
            for angle in [95.0, 122, 150, 175] {
                let a = angle * .pi / 180
                web.move(to: corner)
                web.addLine(to: CGPoint(x: corner.x + cos(a) * 50, y: corner.y + sin(a) * 50))
            }
            for radius in [18.0, 32, 46] {
                for (i, angle) in [95.0, 122, 150, 175].enumerated() {
                    let a = angle * .pi / 180
                    let p = CGPoint(x: corner.x + cos(a) * radius, y: corner.y + sin(a) * radius)
                    if i == 0 { web.move(to: p) } else { web.addLine(to: p) }
                }
            }
            context.stroke(web, with: .color(DS.Ink.line.opacity(0.35)), lineWidth: 1.5)
        }
        .transition(.opacity)
    }

    // MARK: Play

    private func drop() {
        guard !isFalling else { return }
        if isFull {
            // Tip it out and go again.
            withAnimation(DS.Motion.smooth) { coins = 0; shout = nil }
            feedback?.play(.back)
            return
        }
        feedback?.play(.press)
        withAnimation(reduceMotion ? nil : DS.Motion.bouncy) { isFalling = true }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 230))
            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.6)) {
                isFalling = false
                coins += 1
            }
            feedback?.play(isFull ? .celebrate : .coin(coins))
            round += 1
        }
    }

    private func react() async {
        guard round > 0 else { return }
        move = isFull ? .victoryLap : .moneyDance
        withAnimation(DS.Motion.bouncy) { shout = isFull ? "JACKPOT!" : "CHING!" }
        try? await Task.sleep(for: .seconds(isFull ? 3 : 1.4))
        guard !Task.isCancelled else { return }
        withAnimation(DS.Motion.smooth) { shout = nil }
        move = nil
    }
}

#Preview { EmptyJarStage().padding() }
