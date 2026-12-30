//
//  PurrPlayStage.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — Purr's stage as a little game. He doesn't sit still:
//  he strolls across it, hops, and does a skit that fits the page. Tap the
//  floor to toss him something (a coin on Rent, a letter on Messages) and
//  he races over to catch it; tap Purr himself for a trick. Catches count
//  up, and every fifth in a row earns a big move.
//
//  He only plays while the stage can be seen: scrolled off, covered or on
//  another tab, everything stops. Under Reduce Motion he stays in the
//  middle and just changes pose.
//

import SwiftUI

// MARK: - Games

/// What Purr chases on a page, and what he gets up to between throws.
struct PurrGame: Equatable {
    /// The thing you toss.
    let symbol: String
    let accent: DSAccent
    /// "Tap to toss a coin."
    let toy: String
    /// Lettering when he catches one.
    let cheer: String
    let skits: [PurrMood]

    /// Big moves that stay in his own frame. The ones that fly, ride or
    /// sprint leave it, and he'd be cut off mid-stage.
    static let tricks: [PurrMood] = [
        .workout, .boxing, .karateChop, .dab, .floss, .peekaboo, .clapping, .victoryLap, .drumRoll,
        .partyTime, .royalWave, .vibing, .moneyDance, .yogaStretch, .boxSurprise, .blowKiss, .meditate,
    ]

    static let yarn = PurrGame(symbol: "pawprint.fill", accent: .cherry, toy: "a treat", cheer: "NOM!",
                               skits: [.royalWave, .yogaStretch, .floss, .drumRoll, .clapping, .vibing])
    static let keys = PurrGame(symbol: "key.fill", accent: .gold, toy: "a key", cheer: "MINE!",
                               skits: [.builder, .dab, .peekaboo, .drumRoll, .floss, .royalWave])
    static let coins = PurrGame(symbol: "dollarsign", accent: .gold, toy: "a coin", cheer: "CHING!",
                                skits: [.moneyDance, .begging, .drumRoll, .clapping, .hiccups, .floss])
    static let letters = PurrGame(symbol: "envelope.fill", accent: .sky, toy: "a letter", cheer: "POSTED!",
                                  skits: [.typing, .blowKiss, .royalWave, .peekaboo, .clapping, .vibing])
    static let papers = PurrGame(symbol: "doc.fill", accent: .sky, toy: "a page", cheer: "FILED!",
                                 skits: [.scanDocument, .sneeze, .drumRoll, .vibing, .boxSurprise, .clapping])
    static let trophies = PurrGame(symbol: "star.fill", accent: .gold, toy: "a star", cheer: "SHINY!",
                                   skits: [.victoryLap, .clapping, .royalWave, .partyTime, .dab, .drumRoll])
    static let hearts = PurrGame(symbol: "heart.fill", accent: .blush, toy: "a heart", cheer: "AWW!",
                                 skits: [.blowKiss, .royalWave, .partyTime, .vibing, .clapping, .floss])
    static let tools = PurrGame(symbol: "wrench.adjustable.fill", accent: .sky, toy: "a wrench", cheer: "CLANK!",
                                skits: [.builder, .workout, .karateChop, .boxing, .dab, .floss])
    static let clues = PurrGame(symbol: "magnifyingglass", accent: .gold, toy: "a clue", cheer: "AHA!",
                                skits: [.searching, .peekaboo, .hiccups, .sneeze, .dab, .assistantIdea])
    static let ideas = PurrGame(symbol: "lightbulb.fill", accent: .gold, toy: "an idea", cheer: "BING!",
                                skits: [.assistantIdea, .assistantThinking, .meditate, .stargazing, .vibing, .yogaStretch])
}

// MARK: - Locked moves

extension EnvironmentValues {
    /// Moves Purr keeps to himself: a costume still to be unlocked isn't
    /// given away in a skit.
    @Entry var purrLockedMoves: Set<PurrMood> = []
}

// MARK: - Stage

struct PurrPlayStage<Bubble: View>: View {
    let mood: PurrMood
    var mark: EmotionMark? = nil
    var game: PurrGame = .yarn
    var purrSize: CGFloat = 196
    @ViewBuilder var bubble: () -> Bubble

    /// Something tossed onto the stage, in stage points from its centre.
    private struct Toss: Equatable {
        let id: Int
        let x: CGFloat
        let y: CGFloat
    }

    // Where Purr is and what he's doing.
    @State private var x: CGFloat = 0
    @State private var lift: CGFloat = 0
    @State private var facing: CGFloat = 1
    @State private var act: PurrMood?
    @State private var isWalking = false

    // The game.
    @State private var toss: Toss?
    @State private var handled = 0
    @State private var hasLanded = false
    @State private var caught = 0
    @State private var shout: String?

    @State private var width: CGFloat = 360
    @State private var isOnScreen = true
    @AppStorage("purr.play.learned") private var hasLearned = false
    @Environment(\.feedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.purrLockedMoves) private var locked

    /// How far from the middle he can go without leaving the page.
    private var reach: CGFloat { max(0, width / 2 - purrSize * 0.36) }
    private var floorHeight: CGFloat { purrSize + 34 }
    private var isPlaying: Bool { isOnScreen && scenePhase == .active }

    var body: some View {
        VStack(spacing: 0) {
            bubble()
                .frame(maxWidth: 310)
                // Leans after him, so it's still his.
                .offset(x: reach > 0 ? x / reach * 18 : 0)
                .zIndex(1)
            floor
            // Always there, so the page below never jumps.
            Color.clear.frame(height: 28).overlay { score }
        }
        .frame(maxWidth: .infinity)
        .background { FocusLines().padding(.horizontal, -16).padding(.vertical, -24) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onScrollVisibilityChange(threshold: 0.15) { isOnScreen = $0 }
        .task(id: Beat(toss: toss, isPlaying: isPlaying)) { await play() }
        .animation(DS.Motion.bouncy, value: mark)
        // A new mood (a costume put on) is shown at once, not after the skit.
        .onChange(of: mood) { _, _ in act = nil }
    }

    /// Restarts the routine for a new throw, and when it comes into view.
    private struct Beat: Equatable {
        let toss: Toss?
        let isPlaying: Bool
    }

    // MARK: Floor

    private var floor: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            PurrMascot(mood: act ?? mood, size: purrSize, isInteractive: false, isWalking: isWalking)
                .scaleEffect(x: facing, y: 1)
                .overlay(alignment: .topTrailing) {
                    if let mark, act == nil {
                        EmotionMarkView(mark: mark)
                            // Tucks in when he's by the edge, so it stays on the page.
                            .offset(x: -purrSize * 0.04 - max(0, x + purrSize / 2 - width / 2 + 6), y: purrSize * 0.14)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .offset(x: x, y: lift)
            if let toss, handled != toss.id {
                IconTile(symbol: game.symbol, accent: game.accent, size: 38, isRound: true)
                    .rotationEffect(.degrees(hasLanded ? 340 : 0))
                    .offset(x: toss.x, y: hasLanded ? -10 : toss.y - floorHeight)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
            if let shout {
                SFXText(text: shout, size: 30, tilt: x > 0 ? 8 : -8)
                    .fixedSize()
                    .offset(x: x * 0.7, y: -purrSize * 0.94)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(height: floorHeight)
        .contentShape(.rect)
        .gesture(SpatialTapGesture().onEnded { tapped(at: $0.location) })
        .accessibilityHidden(true)
    }

    /// How many he's caught, or how to play before the first one.
    @ViewBuilder private var score: some View {
        Group {
            if caught > 0 {
                InkChip(text: "\(caught) caught", symbol: game.symbol, style: .gold)
                    .contentTransition(.numericText())
            } else if !hasLearned {
                InkChip(text: "Tap to toss \(game.toy)", symbol: "hand.tap.fill")
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.scale.combined(with: .opacity))
    }

    // MARK: Play

    private func tapped(at point: CGPoint) {
        let away = point.x - width / 2
        // Purr himself: a trick, not a throw.
        if abs(away - x) < purrSize * 0.24, point.y > floorHeight - purrSize * 0.8 {
            feedback?.play(.purr)
            let trick = pick(PurrGame.tricks) ?? .tapReaction
            Task {
                act = trick
                try? await Task.sleep(for: .seconds(3))
                if act == trick { act = nil }
            }
            return
        }
        hasLanded = reduceMotion
        feedback?.play(.press)
        withAnimation(DS.Motion.bouncy) {
            toss = Toss(id: (toss?.id ?? 0) + 1, x: min(max(away, -width / 2 + 24), width / 2 - 24), y: point.y)
        }
    }

    private func play() async {
        guard isPlaying else {
            act = nil
            return
        }
        do {
            if let toss, handled != toss.id { try await chase(toss) }
            guard !reduceMotion else { return }
            try await wander()
        } catch {
            // Thrown again, or off screen: the next beat takes over.
        }
    }

    /// Off he goes, and he always gets it.
    private func chase(_ toss: Toss) async throws {
        shout = nil
        guard !reduceMotion else {
            handled = toss.id
            land(in: .celebrate)
            try await Task.sleep(for: .seconds(1.6))
            shout = nil
            act = nil
            return
        }
        withAnimation(.easeIn(duration: 0.3)) { hasLanded = true }
        let goal = min(max(toss.x, -reach), reach)
        let run = min(0.75, max(0.28, abs(goal - x) / 420))
        face(goal)
        act = nil
        isWalking = true
        defer { isWalking = false }
        withAnimation(.easeInOut(duration: run)) { x = goal }
        try await Task.sleep(for: .seconds(run * 0.55))
        // The pounce.
        withAnimation(.easeOut(duration: 0.18)) { lift = -54 }
        try await Task.sleep(for: .seconds(0.18))
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { lift = 0 }
        try await Task.sleep(for: .seconds(0.12))
        withAnimation(DS.Motion.bouncy) { handled = toss.id }
        isWalking = false
        let isBig = (caught + 1).isMultiple(of: 5)
        land(in: isBig ? (pick(PurrGame.tricks) ?? .celebrate) : .celebrate)
        try await Task.sleep(for: .seconds(isBig ? 1.6 : 0.9))
        withAnimation(.easeOut(duration: 0.25)) { shout = nil }
        try await Task.sleep(for: .seconds(isBig ? 1.6 : 0.5))
        act = nil
    }

    private func land(in move: PurrMood) {
        withAnimation(DS.Motion.bouncy) {
            caught += 1
            hasLearned = true
            shout = caught.isMultiple(of: 5) ? "PURRFECT!" : game.cheer
        }
        act = move
        feedback?.play(caught.isMultiple(of: 5) ? .celebrate : .coin(caught))
    }

    /// Left to himself: a stroll, a hop or a skit, with a breather between.
    private func wander() async throws {
        try await Task.sleep(for: .seconds(1.4))
        var turn = Int.random(in: 0...2)
        while true {
            switch turn % 3 {
            case 0: try await stroll()
            case 1: try await skit()
            default: try await hop()
            }
            turn += 1
            try await Task.sleep(for: .seconds(.random(in: 1.2...2.4)))
        }
    }

    private func stroll() async throws {
        // Somewhere worth walking to: the other side, or back to the middle.
        let goal = abs(x) > reach * 0.4 ? .random(in: -0.2...0.2) * reach : (Bool.random() ? 1 : -1) * .random(in: 0.65...1) * reach
        let time = Double(max(0.7, abs(goal - x) / 85))
        face(goal)
        isWalking = true
        defer { isWalking = false }
        withAnimation(.linear(duration: time)) { x = goal }
        try await Task.sleep(for: .seconds(time))
        facing = 1
    }

    private func skit() async throws {
        facing = 1
        act = pick(game.skits)
        try await Task.sleep(for: .seconds(3))
        act = nil
    }

    private func pick(_ moves: [PurrMood]) -> PurrMood? {
        moves.filter { !locked.contains($0) }.randomElement()
    }

    private func hop() async throws {
        let goal = min(max(x + .random(in: -70...70), -reach), reach)
        for height in [-34.0, -20.0] {
            withAnimation(.easeOut(duration: 0.2)) {
                lift = height
                x += (goal - x) / 2
            }
            try await Task.sleep(for: .seconds(0.2))
            withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { lift = 0 }
            try await Task.sleep(for: .seconds(0.26))
        }
    }

    /// He walks to his right as drawn; mirrored, to his left.
    private func face(_ goal: CGFloat) { facing = goal < x ? -1 : 1 }
}

#Preview("Play") {
    PurrPlayStage(mood: .dashboard, game: .coins, purrSize: 230) {
        SayBubble { Text("Toss me a coin!") }
    }
    .padding()
}
