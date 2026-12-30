//
//  MangaTransitions.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — How a card leaves. Archived: three claw slashes
//  cut across it and it drops away. Deleted: it tears in two along a
//  ragged line and the halves fall apart. Under Reduce Motion, a fade.
//
//  The exit plays on the card first (`leaveEffect` + `LeaveStyle.play`),
//  then the caller removes it. A list's own removal transition can be
//  skipped (a context menu closing over the card, a lazy stack), so the
//  exit doesn't rely on one.
//

import SwiftUI

/// Why a card is leaving a list, which picks its exit.
enum LeaveStyle: Equatable {
    case archive
    case delete

    /// How long the exit plays before the card should be removed.
    static let duration: Duration = .milliseconds(800)
}

extension View {
    /// Plays a card's exit while `style` is set: claws for archive, a
    /// tear for delete. Animate the change (`withAnimation(.leave)`), wait
    /// `LeaveStyle.duration`, then remove the card. A plain fade under
    /// Reduce Motion.
    func leaveEffect(_ style: LeaveStyle?, reduceMotion: Bool) -> some View {
        modifier(LeaveEffect(style: style, reduceMotion: reduceMotion))
    }
}

extension Animation {
    /// The pace of a card's exit.
    static let leave = Animation.linear(duration: 0.8)
}

private struct LeaveEffect: ViewModifier {
    let style: LeaveStyle?
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        if reduceMotion {
            content.opacity(style == nil ? 1 : 0)
        } else {
            content
                .modifier(ClawSlashEffect(progress: style == .archive ? 1 : 0))
                .modifier(PaperTearEffect(progress: style == .delete ? 1 : 0))
                .allowsHitTesting(style == nil)
        }
    }
}

// MARK: - Claw slash

/// One progress drives the beats: the claws rake across in the first
/// half, then the card drops and fades in the second.
private struct ClawSlashEffect: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let rake = min(1, progress * 2)
        let fall = max(0, progress * 2 - 1)
        content
            .overlay {
                ClawMarks()
                    .trim(from: 0, to: rake)
                    .stroke(DS.Colors.brand, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .shadow(color: DS.Ink.line, radius: 0, x: 2, y: 2)
                    .opacity(progress > 0 ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .scaleEffect(1 - 0.06 * fall)
            .offset(y: 30 * fall)
            .opacity(1 - fall)
    }
}

/// Three diagonal claw strokes, drawn top-right to bottom-left together.
private struct ClawMarks: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for i in 0..<3 {
            let dx = r.width * (0.3 + 0.14 * CGFloat(i))
            p.move(to: CGPoint(x: r.minX + dx + r.width * 0.25, y: r.minY + r.height * 0.12))
            p.addQuadCurve(to: CGPoint(x: r.minX + dx - r.width * 0.12, y: r.maxY - r.height * 0.12),
                           control: CGPoint(x: r.minX + dx + r.width * 0.02, y: r.midY))
        }
        return p
    }
}

// MARK: - Paper tear

/// The halves part and tilt first; they fade out only at the end.
private struct PaperTearEffect: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let fade = max(0, progress * 1.6 - 0.6)
        // Whole until it tears: the halves' ragged edges nick the shadow,
        // and drawing every card twice costs.
        if progress == 0 { content } else {
        ZStack {
            content
                .mask(TornHalf(isLeft: true))
                .rotationEffect(.degrees(-10 * progress), anchor: .bottomLeading)
                .offset(x: -30 * progress, y: 46 * progress * progress)
            content
                .mask(TornHalf(isLeft: false))
                .rotationEffect(.degrees(10 * progress), anchor: .bottomTrailing)
                .offset(x: 30 * progress, y: 46 * progress * progress)
        }
        .opacity(1 - fade)
        }
    }
}

/// One side of a ragged vertical tear down the middle.
private struct TornHalf: Shape {
    let isLeft: Bool

    func path(in r: CGRect) -> Path {
        let steps = 9
        var edge: [CGPoint] = []
        for i in 0...steps {
            let y = r.minY + r.height * CGFloat(i) / CGFloat(steps)
            let x = r.midX + (i.isMultiple(of: 2) ? -1 : 1) * r.width * 0.035
            edge.append(CGPoint(x: x, y: y))
        }
        var p = Path()
        if isLeft {
            p.move(to: CGPoint(x: r.minX - 40, y: r.minY - 40))
            for point in edge { p.addLine(to: point) }
            p.addLine(to: CGPoint(x: r.minX - 40, y: r.maxY + 40))
        } else {
            p.move(to: CGPoint(x: r.maxX + 40, y: r.minY - 40))
            for point in edge { p.addLine(to: point) }
            p.addLine(to: CGPoint(x: r.maxX + 40, y: r.maxY + 40))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Panel cut

/// A cut to the next panel: when `trigger` changes, a sheet of paper
/// with a slanted ink edge covers the page and sweeps off to the left,
/// revealing the new one. Nothing under Reduce Motion.
struct PanelCut<Trigger: Equatable>: View {
    let trigger: Trigger
    @State private var progress: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PanelCutShape(progress: progress)
            .fill(DS.Ink.paper)
            .overlay(PanelCutEdge(progress: progress).stroke(DS.Ink.line, lineWidth: 4))
            .overlay(PanelCutEdge(progress: progress, inset: 14).stroke(DS.Ink.line, lineWidth: 2))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: trigger) { _, _ in
                guard !reduceMotion else { return }
                progress = 0
                withAnimation(.easeOut(duration: 0.34)) { progress = 1 }
            }
    }
}

/// The covered part: everything left of a slanted line that moves from
/// past the right edge to past the left.
private struct PanelCutShape: Shape {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        let lean = r.height * 0.18
        let x = r.maxX + lean - (r.width + lean * 2) * progress
        var p = Path()
        p.move(to: CGPoint(x: r.minX - lean, y: r.minY))
        p.addLine(to: CGPoint(x: x, y: r.minY))
        p.addLine(to: CGPoint(x: x - lean, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX - lean, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The ink line along the cut, and a gutter line just inside it.
private struct PanelCutEdge: Shape {
    var progress: CGFloat
    var inset: CGFloat = 0
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        let lean = r.height * 0.18
        let x = r.maxX + lean - (r.width + lean * 2) * progress - inset
        var p = Path()
        p.move(to: CGPoint(x: x, y: r.minY))
        p.addLine(to: CGPoint(x: x - lean, y: r.maxY))
        return p
    }
}
