//
//  MangaTabPage.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — A tab's page: a caps eyebrow and the title, then Purr
//  big on focus lines, playing (`PurrPlayStage`), saying the one thing that matters in
//  a bubble, with a mark by his head for how things are. The content
//  scrolls under; once Purr is off screen a compact ink header (a small
//  Purr and the title) takes his place.
//

import SwiftUI

/// Purr's stage as the first section of a system List (the tenant and
/// vendor portals): clear background, no separator, the same stage the
/// staff tabs use.
struct PurrStageSection<Bubble: View>: View {
    let mood: PurrMood
    var mark: EmotionMark? = nil
    var game: PurrGame = .yarn
    var purrSize: CGFloat = 180
    @ViewBuilder var bubble: () -> Bubble

    var body: some View {
        Section {
            PurrPlayStage(mood: mood, mark: mark, game: game, purrSize: purrSize, bubble: bubble)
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
    /// What Purr plays with on this page.
    var game: PurrGame = .yarn
    /// A page with little on it yet gives Purr the room.
    var isRoomy = false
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
                    PurrPlayStage(mood: mood, mark: mark, game: game, purrSize: isRoomy ? 260 : 196, bubble: bubble)
                        .zIndex(-1)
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
         game: PurrGame = .yarn, isRoomy: Bool = false, onRefresh: (() async -> Void)? = nil, hidesStage: Bool = false,
         @ViewBuilder bubble: @escaping () -> Bubble, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, eyebrow: eyebrow, mood: mood, mark: mark, game: game, isRoomy: isRoomy, onRefresh: onRefresh,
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

/// The round ink face of a header button. Also a Menu's label.
struct InkIcon: View {
    let symbol: String
    var isHot = false
    var size: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Image(systemName: symbol)
            .font(DS.Typography.brandFixed(size * 0.41, weight: .bold))
            .foregroundStyle(isHot ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
            .frame(width: size, height: size)
            .background(Circle().fill(isHot ? DS.Colors.brand : DS.Colors.surfaceRaised))
            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
            // Flat while there's nothing to press; faded, the shadow would
            // show through the face.
            .background(Circle().fill(isEnabled ? DS.Ink.line : .clear).offset(x: 2, y: 3))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// A round ink button for a page's header: new, notifications, profile.
struct InkIconButton: View {
    let symbol: String
    let label: String
    var isHot = false
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) { InkIcon(symbol: symbol, isHot: isHot, size: size) }
            .buttonStyle(SquishStyle(scale: 0.9))
            .accessibilityLabel(label)
    }
}

/// Ink buttons in a navigation bar, without the system's glass bubble
/// around them. Holds `InkIconButton`s, or Menus labelled with `InkIcon`;
/// size them 38 so they sit level with the system's back button.
struct InkToolbarItem<Content: View>: ToolbarContent {
    var placement: ToolbarItemPlacement = .topBarTrailing
    @ViewBuilder var content: () -> Content

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            HStack(spacing: 10) { content() }
                // Room for the hard shadow, which the bar would clip.
                .padding(.trailing, 3)
                .padding(.bottom, 4)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}
