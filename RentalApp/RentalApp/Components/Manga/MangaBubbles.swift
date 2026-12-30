//
//  MangaBubbles.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — Speech bubbles whose shape says how something is
//  said: round for a fact, spiky for anything urgent, a cloud for Purr's
//  guesses (anything AI wrote), and a square narration box for context.
//  And the marks that sit by Purr's head to show how things are.
//

import SwiftUI

// MARK: - Round

/// Where a round bubble's tail points.
enum BubbleTail { case down, leading, trailing, none }

/// A round speech bubble: a fact, said plainly.
struct SayBubble<Content: View>: View {
    var tail: BubbleTail = .down
    var fill: Color = DS.Colors.surfaceRaised
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .font(DS.Typography.brand(.callout, weight: .medium))
            .foregroundStyle(DS.Colors.textPrimary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(SayShape(tail: tail).fill(fill))
            .overlay(SayShape(tail: tail).stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 3, lineJoin: .round)))
    }
}

/// A rounded rectangle with a little tail.
struct SayShape: Shape {
    var tail: BubbleTail
    var radius: CGFloat = 20

    func path(in r: CGRect) -> Path {
        let path = Path(roundedRect: r, cornerRadius: min(radius, r.height / 2), style: .continuous)
        var t = Path()
        switch tail {
        case .down:
            t.move(to: CGPoint(x: r.midX - 11, y: r.maxY - 1))
            t.addLine(to: CGPoint(x: r.midX - 2, y: r.maxY + 15))
            t.addLine(to: CGPoint(x: r.midX + 10, y: r.maxY - 1))
        case .leading:
            // Rooted well inside, so a one-line pill's round end has no gap.
            t.move(to: CGPoint(x: r.minX + 10, y: r.midY - 12))
            t.addLine(to: CGPoint(x: r.minX - 14, y: r.midY + 2))
            t.addLine(to: CGPoint(x: r.minX + 10, y: r.midY + 11))
        case .trailing:
            t.move(to: CGPoint(x: r.maxX - 10, y: r.midY - 12))
            t.addLine(to: CGPoint(x: r.maxX + 14, y: r.midY + 2))
            t.addLine(to: CGPoint(x: r.maxX - 10, y: r.midY + 11))
        case .none:
            break
        }
        // One outline: the tail merges into the body.
        return path.union(t)
    }
}

// MARK: - Shout

/// A spiky shout bubble: anything urgent.
struct ShoutBubble<Content: View>: View {
    var line: Color = DS.Colors.brand
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .font(DS.Typography.brand(.callout, weight: .semibold))
            .foregroundStyle(DS.Colors.textPrimary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 38)
            .padding(.vertical, 20)
            .background(ShoutShape().fill(DS.Colors.surfaceRaised))
            .overlay(ShoutShape().stroke(line, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round)))
    }
}

/// A burst outline: spikes around an ellipse.
struct ShoutShape: Shape {
    var spikes = 16

    func path(in r: CGRect) -> Path {
        var path = Path()
        let n = spikes * 2
        for i in 0..<n {
            let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
            // Alternate long and short points, a little uneven, like a hand drew it.
            let out = i.isMultiple(of: 2) ? 1.0 : 0.8 + 0.04 * Double((i * 7) % 3)
            let p = CGPoint(x: r.midX + cos(a) * r.width / 2 * out, y: r.midY + sin(a) * r.height / 2 * out)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Thought

/// A cloud: Purr's guess, never a fact. Two small puffs lead to it.
struct ThinkBubble<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .font(DS.Typography.brand(.subheadline, weight: .medium))
            .foregroundStyle(DS.Colors.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule(style: .continuous).fill(DS.Ink.paper))
            .overlay(Capsule(style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 3))
            .overlay(alignment: .bottomLeading) {
                ZStack(alignment: .bottomLeading) {
                    puff(16).offset(x: -8, y: 8)
                    puff(9).offset(x: -18, y: 18)
                }
            }
    }

    private func puff(_ size: CGFloat) -> some View {
        Circle().fill(DS.Ink.paper).overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5)).frame(width: size, height: size)
    }
}

// MARK: - Narration

/// A square narration box: dates, history, "Meanwhile…".
struct NarrationBox: View {
    let text: String
    var isGold = true

    var body: some View {
        Text(text)
            .font(DS.Typography.brand(.subheadline, weight: .medium))
            .foregroundStyle(isGold ? Color(hex: 0x2B1712) : DS.Colors.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isGold ? DS.Ink.gold : DS.Ink.paper)
            .overlay(Rectangle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .background(Rectangle().fill(DS.Ink.line).offset(x: 3, y: 4))
    }
}

// MARK: - Emotion marks

/// What Purr shows by his head before you read a word.
enum EmotionMark: Equatable {
    /// Rent is overdue.
    case sweat
    /// Urgent repairs piling up.
    case anger
    /// Everything's paid, homes full.
    case sparkles
    /// Something new: a message, a request.
    case exclaim
    /// Nothing to do.
    case sleepy
    /// Looking for something.
    case question
    /// Something failed.
    case scribble

    var label: String {
        switch self {
        case .sweat: "Worried"
        case .anger: "Annoyed"
        case .sparkles: "Delighted"
        case .exclaim: "Alert"
        case .sleepy: "Sleepy"
        case .question: "Curious"
        case .scribble: "Confused"
        }
    }
}

struct EmotionMarkView: View {
    let mark: EmotionMark
    var size: CGFloat = 34

    var body: some View {
        Group {
            switch mark {
            case .sweat:
                Image(systemName: "drop.fill")
                    .font(.system(size: size * 0.8, weight: .bold))
                    .foregroundStyle(Color(hex: 0x8FD0FF))
                    .overlay(Image(systemName: "drop").font(.system(size: size * 0.8, weight: .bold)).foregroundStyle(DS.Ink.line))
            case .anger:
                AngerVein().stroke(DS.Colors.brand, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round, lineJoin: .round))
                    .frame(width: size, height: size)
            case .sparkles:
                ZStack {
                    Image(systemName: "sparkle").font(.system(size: size * 0.8, weight: .black)).foregroundStyle(DS.Ink.gold)
                        .offset(x: -size * 0.15, y: -size * 0.1)
                    Image(systemName: "sparkle").font(.system(size: size * 0.42, weight: .black)).foregroundStyle(DS.Ink.line)
                        .offset(x: size * 0.35, y: size * 0.3)
                }
            case .exclaim:
                SFXText(text: "!", size: size * 1.15, fill: DS.Colors.brand, tilt: 12)
            case .sleepy:
                VStack(alignment: .leading, spacing: -size * 0.2) {
                    SFXText(text: "z", size: size * 0.7, fill: .white, tilt: -10)
                    SFXText(text: "z", size: size * 0.5, fill: .white, tilt: -10).padding(.leading, size * 0.4)
                }
            case .question:
                SFXText(text: "?", size: size * 1.1, fill: .white, tilt: 14)
            case .scribble:
                Image(systemName: "scribble").font(.system(size: size * 0.8, weight: .heavy)).foregroundStyle(DS.Ink.line)
                    .padding(6)
                    .background(Capsule().fill(DS.Ink.paper))
                    .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 2))
            }
        }
        .accessibilityLabel(mark.label)
    }
}

/// The cross-shaped anger vein: four bent strokes.
struct AngerVein: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var path = Path()
        for (a, b, c) in [(p(0.38, 0.1), p(0.38, 0.38), p(0.1, 0.38)), (p(0.62, 0.1), p(0.62, 0.38), p(0.9, 0.38)),
                          (p(0.38, 0.9), p(0.38, 0.62), p(0.1, 0.62)), (p(0.62, 0.9), p(0.62, 0.62), p(0.9, 0.62))] {
            path.move(to: a); path.addLine(to: b); path.addLine(to: c)
        }
        return path
    }
}
