//
//  DSSkeleton.swift
//  RentalApp
//
//  Design System — Loading skeletons with shimmer.
//

import SwiftUI

// MARK: - Shimmer Effect

/// A moving highlight band. Applied automatically by `DSSkeleton`,
/// or add to any placeholder with `.dsShimmer()`.
struct DSShimmerModifier: ViewModifier {

    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [
                            DS.Colors.surfaceRaised.opacity(0),
                            DS.Colors.surfaceRaised.opacity(0.9),
                            DS.Colors.surfaceRaised.opacity(0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.6)
                    .offset(x: phase * proxy.size.width * 1.6)
                    .blendMode(.plusLighter)
                }
                .allowsHitTesting(false)
            )
            .clipped()
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

extension View {

    /// Adds a moving shimmer highlight. For custom skeleton layouts.
    func dsShimmer() -> some View {
        modifier(DSShimmerModifier())
    }
}

// MARK: - Sketch

/// A placeholder pencilled in before the ink: a faint tone fill and a
/// dashed pencil line that slowly travels while it waits. Holds still
/// under Reduce Motion.
private struct PencilSketch<S: SwiftUI.Shape>: View {
    let shape: S
    @State private var phase: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        shape.fill(DS.Ink.tone.opacity(0.45))
            .overlay(shape.stroke(DS.Ink.line.opacity(0.28), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5], dashPhase: phase)))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = -20 }
            }
    }
}

// MARK: - Skeleton Shapes

/// A pencilled-in placeholder block, waiting for its ink.
struct DSSkeleton: View {

    enum Shape {
        case line(width: CGFloat? = nil, height: CGFloat = 12)
        case rect(height: CGFloat, cornerRadius: CGFloat = DS.Radius.md)
        case circle(diameter: CGFloat)
    }

    let shape: Shape

    var body: some View {
        switch shape {
        case .line(let width, let height):
            PencilSketch(shape: Capsule())
                .frame(width: width, height: height)
                .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        case .rect(let height, let cornerRadius):
            PencilSketch(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .frame(height: height)
        case .circle(let diameter):
            PencilSketch(shape: Circle())
                .frame(width: diameter, height: diameter)
        }
    }
}

// MARK: - Skeleton Card

/// A card pencilled in: the panel's outline sketched, its contents faint.
/// The real ink panel replaces it when the data lands.
struct DSSkeletonCard: View {

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            DSSkeleton(shape: .circle(diameter: 44))

            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSkeleton(shape: .line(width: 140, height: 12))
                DSSkeleton(shape: .line(width: 90, height: 10))
            }

            Spacer()
        }
        .padding(DS.Spacing.lg)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DS.Ink.paper))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(DS.Ink.line.opacity(0.3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 6]))
        )
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}

// MARK: - Previews

#Preview("Skeletons") {
    ZStack {
        DS.Colors.background.ignoresSafeArea()

        VStack(spacing: DS.Spacing.md) {
            DSSkeleton(shape: .rect(height: 120, cornerRadius: DS.Radius.lg))
            DSSkeletonCard()
            DSSkeletonCard()
        }
        .padding(DS.Spacing.xxl)
    }
}
