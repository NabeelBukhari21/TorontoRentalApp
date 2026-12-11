//
//  MangaTabPage.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — A tab's page: a caps eyebrow and the title, then Purr
//  big in the middle on focus lines, saying the one thing that matters in
//  a bubble, with a mark by his head for how things are. The content
//  scrolls under; once Purr is off screen a compact ink header (a small
//  Purr and the title) takes his place.
//

import SwiftUI

/// Purr on stage: focus lines, his bubble above him, his mark beside him.
struct PurrHostStage<Bubble: View>: View {
    let mood: PurrMood
    var mark: EmotionMark? = nil
    var purrSize: CGFloat = 176
    @ViewBuilder var bubble: () -> Bubble

    var body: some View {
        VStack(spacing: 2) {
            bubble()
                .frame(maxWidth: 300)
                .zIndex(1)
            PurrMascot(mood: mood, size: purrSize)
                .overlay(alignment: .topTrailing) {
                    if let mark {
                        EmotionMarkView(mark: mark)
                            .offset(x: -purrSize * 0.06, y: purrSize * 0.14)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .background { FocusLines().padding(.horizontal, -16).padding(.vertical, -24) }
        .animation(DS.Motion.bouncy, value: mark)
    }
}

/// Purr's stage as the first section of a system List (the tenant and
/// vendor portals): clear background, no separator, the same stage the
/// staff tabs use.
struct PurrStageSection<Bubble: View>: View {
    let mood: PurrMood
    var mark: EmotionMark? = nil
    var purrSize: CGFloat = 140
    @ViewBuilder var bubble: () -> Bubble

    var body: some View {
        Section {
            PurrHostStage(mood: mood, mark: mark, purrSize: purrSize, bubble: bubble)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }
}

/// A main tab, laid out the manga way.
struct MangaTabPage<Bubble: View, Trailing: View, Content: View>: View {
    let title: String
    var eyebrow: String? = nil
    let mood: PurrMood
    var mark: EmotionMark? = nil
    var onRefresh: (() async -> Void)? = nil
    /// Folds Purr's stage away, for when the page needs the room (typing
    /// a search with the keyboard up).
    var hidesStage = false
    @ViewBuilder var bubble: () -> Bubble
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @State private var isCompact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if !hidesStage {
                    PurrHostStage(mood: mood, mark: mark, bubble: bubble)
                        .padding(.top, 4)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                }
                content()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 140)
            .animation(reduceMotion ? nil : DS.Motion.smooth, value: hidesStage)
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top > 330
        } action: { _, compact in
            withAnimation(reduceMotion ? nil : DS.Motion.smooth) { isCompact = compact }
        }
        .modifier(OptionalRefresh(action: onRefresh))
        .overlay(alignment: .top) {
            if isCompact { compactBar.transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .kerning(1)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .contentTransition(.numericText())
                }
                Text(title)
                    .font(DS.Typography.brand(.title, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.top, 8)
    }

    private var compactBar: some View {
        HStack(spacing: 10) {
            PurrMascot(mood: mood, size: 46, isInteractive: false)
                .padding(-6)
            Text(title)
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .inkPanel(radius: 18, lift: .soft)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 10)
        // A band of page behind the status bar, so nothing scrolls under it.
        .background(DS.Colors.background.ignoresSafeArea(edges: .top))
    }
}

extension MangaTabPage where Trailing == EmptyView {
    init(title: String, eyebrow: String? = nil, mood: PurrMood, mark: EmotionMark? = nil,
         onRefresh: (() async -> Void)? = nil, hidesStage: Bool = false,
         @ViewBuilder bubble: @escaping () -> Bubble, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, eyebrow: eyebrow, mood: mood, mark: mark, onRefresh: onRefresh,
                  hidesStage: hidesStage, bubble: bubble, trailing: { EmptyView() }, content: content)
    }
}

/// Pull to refresh, when the page has something to refresh.
private struct OptionalRefresh: ViewModifier {
    let action: (() async -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.purrRefreshable { await action() }
        } else {
            content
        }
    }
}

/// A round ink button for a page's header: new, notifications, profile.
struct InkIconButton: View {
    let symbol: String
    let label: String
    var isHot = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(DS.Typography.brandFixed(18, weight: .bold))
                .foregroundStyle(isHot ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(isHot ? DS.Colors.brand : DS.Colors.surfaceRaised))
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3))
        }
        .buttonStyle(SquishStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}
