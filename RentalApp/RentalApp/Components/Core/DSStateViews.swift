//
//  DSStateViews.swift
//  RentalApp (Purrperty)
//
//  Components — Shared renderings for the asynchronous states every
//  screen can be in. One error view means one retry affordance, one
//  tone of voice, and one place to change either.
//

import SwiftUI

// MARK: - Error + Retry

/// The failure state. Always offers a way forward — an error screen
/// without a retry button is a dead end.
struct DSErrorView: View {

    let error: AppError
    var retry: (() async -> Void)?
    /// Purr's reaction. Defaults to one that fits the error.
    var mood: PurrMood? = nil

    @State private var isRetrying = false

    private var isOffline: Bool { error == .network }

    var body: some View {
        VStack(spacing: DS.Spacing.lg) {
            // Purr reacts to what went wrong: dizzy for a fault, and for no
            // connection, nothing to say at all.
            VStack(spacing: 4) {
                if isOffline {
                    SayBubble { Text("…").font(DS.Typography.brandFixed(30, weight: .bold)) }
                        .accessibilityHidden(true)
                }
                PurrMascot(mood: mood ?? Self.mood(for: error), size: 146)
                    .overlay(alignment: .topTrailing) {
                        if !isOffline {
                            EmotionMarkView(mark: .scribble, size: 38).offset(x: -4, y: 18)
                        }
                    }
            }

            VStack(spacing: DS.Spacing.sm) {
                NarrationBox(text: isOffline ? "Offline" : "Something went wrong", isGold: !isOffline)

                Text(isOffline ? "Changes wait here until you're back online." : (error.errorDescription ?? "Please try again."))
                    .font(DS.Typography.callout)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let retry {
                DSButton(
                    title: "Try Again",
                    icon: "arrow.clockwise",
                    variant: .primary,
                    isLoading: isRetrying
                ) {
                    Task {
                        isRetrying = true
                        await retry()
                        isRetrying = false
                    }
                }
                .padding(.top, DS.Spacing.sm)
            }
        }
        .padding(DS.Spacing.xxxl)
        .frame(maxWidth: .infinity)
        .inkPanel(radius: 22, lift: isOffline ? .soft : .hot)
        .padding(DS.Spacing.lg)
        .dsEntrance()
    }

    static func mood(for error: AppError) -> PurrMood {
        switch error {
        case .network: .offline
        case .notFound: .notFound
        case .unauthorized: .sessionExpired
        case .invalidCredentials: .loginFailed
        case .validation, .unknown: .error
        }
    }
}

// MARK: - List Skeleton

/// First-load placeholder for list screens. Matches the row rhythm so
/// content does not jump when it arrives.
struct DSListSkeleton: View {

    var rows: Int = 5

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            ForEach(0..<rows, id: \.self) { _ in
                DSSkeletonCard()
            }
        }
        .transition(.opacity)
    }
}

/// Card-grid placeholder, for the property and document screens.
struct DSCardSkeleton: View {

    var cards: Int = 3

    var body: some View {
        VStack(spacing: DS.Spacing.lg) {
            ForEach(0..<cards, id: \.self) { _ in
                DSSkeleton(shape: .rect(height: 190, cornerRadius: DS.Radius.xl))
            }
        }
        .transition(.opacity)
    }
}

// MARK: - Pagination Footer

/// Shown beneath a list while the next page loads.
struct DSPaginationFooter: View {

    let isLoading: Bool

    var body: some View {
        if isLoading {
            HStack(spacing: DS.Spacing.sm) {
                ProgressView()
                    .controlSize(.small)
                    .tint(DS.Colors.brand)

                Text("Loading more…")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.lg)
            .transition(.opacity)
        }
    }
}

// MARK: - State Switch

/// Renders the right thing for a `LoadState`, so screens don't each
/// re-implement the same four-branch `switch`.
struct DSStateView<Value, Content: View, Skeleton: View>: View {

    let state: LoadState<Value>
    var retry: (() async -> Void)?
    @ViewBuilder let content: (Value) -> Content
    @ViewBuilder let skeleton: () -> Skeleton

    var body: some View {
        switch state {
        case .idle, .loading:
            skeleton()
        case .loaded(let value):
            content(value)
        case .failed(let error):
            DSErrorView(error: error, retry: retry)
        }
    }
}

// MARK: - Previews

#Preview("States") {
    ZStack {
        DSAmbientBackground()

        ScrollView {
            VStack(spacing: DS.Spacing.xxl) {
                DSErrorView(error: .network) {}
                DSListSkeleton(rows: 2)
                DSPaginationFooter(isLoading: true)
            }
            .padding(DS.Spacing.xl)
        }
    }
}
