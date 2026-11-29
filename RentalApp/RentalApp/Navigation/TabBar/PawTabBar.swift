//
//  PawTabBar.swift
//  RentalApp (Purrperty)
//
//  Navigation — The tab bar, drawn in ink: a paper bar with a dip, where
//  Properties sits on an ink-outlined paw. A cherry ink blob springs to the
//  tab you choose with paw prints walking there; on Properties the paw
//  itself turns cherry. The bar shrinks and the paw rocks as the screen
//  scrolls.
//
//  Tap a tab, or slide a finger along the bar (each tab ticks as you cross
//  it) and let go. VoiceOver and Switch Control get five plain buttons.
//

import SwiftUI

struct PawTabBar: View {

    /// Room a screen leaves for it.
    static let height: CGFloat = 88

    @Binding var selection: AppTab
    let model: TabBarModel

    @State private var walk: (from: Int, to: Int) = (2, 2)
    @State private var steps = 0
    @Environment(\.feedback) private var feedback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the bar shows as active: the finger leads.
    private var active: AppTab { model.hovered ?? selection }
    private var index: Int { AppTab.pawOrder.firstIndex(of: active) ?? 2 }
    private var isOnPaw: Bool { active == .properties }

    var body: some View {
        let dip: CGFloat = isOnPaw ? 52 : 44
        ZStack(alignment: .top) {
            NotchedBar(dip: dip)
                .fill(DS.Ink.shade)
                .offset(x: 5, y: 6)
                .frame(height: model.isCollapsed ? 54 : 66)
                .padding(.top, 22)
            NotchedBar(dip: dip)
                .fill(DS.Ink.paper)
                .overlay(NotchedBar(dip: dip).stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 3, lineJoin: .round)))
                .frame(height: model.isCollapsed ? 54 : 66)
                .padding(.top, 22)

            blob

            prints.frame(height: 66).padding(.top, 22)

            HStack(spacing: 0) {
                ForEach(AppTab.pawOrder) { tab in
                    if tab == .properties {
                        paw.frame(maxWidth: .infinity)
                    } else {
                        TabGlyph(tab: tab, isActive: active == tab, showsTitle: !model.isCollapsed && active != tab, activeInk: DS.Colors.textOnBrand)
                            .scaleEffect(active == tab ? 1.08 : 1)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 22)
                            .frame(height: model.isCollapsed ? 76 : 88)
                    }
                }
            }
        }
        .frame(height: Self.height, alignment: .top)
        .animation(reduceMotion ? nil : DS.Motion.bouncy, value: active)
        .frame(maxWidth: 460)
        .overlay { GeometryReader { proxy in touchLayer(proxy.size) } }
        .padding(.horizontal, 14)
        .padding(.bottom, -8)
        .onChange(of: index) { old, new in
            walk = (old, new)
            steps += 1
        }
    }

    // MARK: Blob

    /// The ink blob behind the picked tab; it springs from tab to tab.
    private var blob: some View {
        GeometryReader { proxy in
            let cell = proxy.size.width / 5
            let size: CGFloat = model.isCollapsed ? 48 : 56
            ZStack {
                InkBlob().fill(DS.Ink.line).offset(x: 3, y: 4)
                InkBlob().fill(DS.Colors.brand)
                InkBlob().stroke(DS.Ink.line, lineWidth: 3)
            }
            .frame(width: size, height: size)
            .position(x: (CGFloat(index) + 0.5) * cell, y: 22 + (model.isCollapsed ? 27 : 33))
            .opacity(isOnPaw ? 0 : 1)
            .scaleEffect(isOnPaw ? 0.4 : 1)
        }
        .frame(height: Self.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Paw

    private var paw: some View {
        let shape = PawShape(spread: isOnPaw ? 1 : model.hovered != nil ? 0.4 : 0)
        return ZStack {
            shape.fill(DS.Ink.line).offset(x: 3, y: 4)
            shape.fill(isOnPaw ? DS.Colors.brand : DS.Ink.shade)
            shape.stroke(DS.Ink.line, lineWidth: 2.6)
        }
        .frame(width: 76, height: 72)
        .overlay {
            Image(systemName: AppTab.properties.icon)
                .font(DS.Typography.brandFixed(19, weight: .bold))
                .foregroundStyle(isOnPaw ? DS.Colors.textOnBrand : DS.Ink.line)
                .symbolVariant(isOnPaw ? .fill : .none)
                .symbolEffect(.bounce, value: isOnPaw)
                .offset(y: 15)
        }
        .rotationEffect(.degrees(reduceMotion ? 0 : Double(model.energy) * 14))
        .scaleEffect(model.isCollapsed ? 0.86 : 1)
        .offset(y: (isOnPaw ? -14 : -10) + (reduceMotion ? 0 : model.energy * 5))
    }

    /// Prints from the old tab to the new, one after another, then fading.
    private var prints: some View {
        GeometryReader { proxy in
            let cell = proxy.size.width / 5
            let count = 5
            ForEach(0..<count, id: \.self) { i in
                let p = CGFloat(i + 1) / CGFloat(count + 1)
                let x = (CGFloat(walk.from) + (CGFloat(walk.to - walk.from)) * p + 0.5) * cell
                Image(systemName: "pawprint.fill")
                    .font(DS.Typography.brandFixed(11, weight: .regular))
                    .foregroundStyle(DS.Ink.line)
                    .rotationEffect(.degrees(walk.to > walk.from ? 90 : -90))
                    .position(x: x, y: 12 + (i.isMultiple(of: 2) ? 0 : 9))
                    .keyframeAnimator(initialValue: 0.0, trigger: steps) { [reduceMotion] view, v in
                        view.opacity(reduceMotion ? 0 : v)
                    } keyframes: { _ in
                        LinearKeyframe(0, duration: Double(i) * 0.05)
                        CubicKeyframe(0.9, duration: 0.08)
                        LinearKeyframe(0.9, duration: 0.22)
                        CubicKeyframe(0, duration: 0.35)
                    }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Touch

    private func touchLayer(_ size: CGSize) -> some View {
        Color.clear
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let tab = tab(at: value.location.x, width: size.width)
                        guard tab != model.hovered else { return }
                        feedback?.play(model.hovered == nil ? .tabPress : .scrub)
                        model.hovered = tab
                    }
                    .onEnded { value in
                        let tab = model.hovered
                        model.hovered = nil
                        // Dragged well off the bar: never mind.
                        guard let tab, value.location.y > -70 else { return }
                        selection = tab
                        feedback?.play(.tabSelect)
                    }
            )
            .accessibilityRepresentation {
                HStack {
                    ForEach(AppTab.pawOrder) { tab in
                        Button(tab.title) { selection = tab }
                            .accessibilityAddTraits(selection == tab ? .isSelected : [])
                    }
                }
            }
    }

    private func tab(at x: CGFloat, width: CGFloat) -> AppTab {
        AppTab.pawOrder[min(4, max(0, Int(x / max(1, width) * 5)))]
    }
}

// MARK: - Glyph

/// A tab's icon (filled when active) and name.
struct TabGlyph: View {
    let tab: AppTab
    let isActive: Bool
    var size: CGFloat = 21
    var showsTitle = true
    var ink: Color = DS.Colors.textPrimary
    var activeInk: Color = DS.Colors.brandInk

    var body: some View {
        VStack(spacing: 3) {
            // Outline at rest, filled when picked, as iOS's own bars do.
            Image(systemName: tab.icon)
                .font(.system(size: size, weight: .semibold))
                .symbolVariant(isActive ? .fill : .none)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isActive)
                .frame(height: size + 5)
            if showsTitle {
                Text(tab.title)
                    .font(DS.Typography.brandFixed(11, weight: isActive ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(isActive ? activeInk : ink)
    }
}
