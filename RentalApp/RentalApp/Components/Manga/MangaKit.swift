//
//  MangaKit.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — The app drawn as a manga. Every surface is a paper
//  panel with an ink edge and a hard shadow; numbers sit in cards under an
//  ink banner; icons are flat tiles outlined in ink. Colour has jobs:
//  cherry for what needs you, gold for money and wins, ink for the rest.
//  In dark mode the page turns to night: dark paper, light ink lines.
//

import SwiftUI

// MARK: - Ink

extension DS {
    /// The manga palette. Adaptive, so ink lines stay readable at night.
    enum Ink {
        /// Panel paper.
        static let paper = Color(light: Color(hex: 0xFFFDF8), dark: Color(hex: 0x261A17))
        /// Lines, outlines, and text on paper.
        static let line = DS.Colors.textPrimary
        /// The soft hard-shadow under ordinary panels.
        static let shade = Color(light: Color(hex: 0xFFB3A6), dark: Color(hex: 0x5C2B27))
        /// Screentone dots and faint rules.
        static let tone = Color(light: Color(hex: 0xE9D6CC), dark: Color(hex: 0x4A3631))
        /// The ink banner's ground and its words.
        static let banner = Color(light: Color(hex: 0x2B1712), dark: Color(hex: 0xF8EDE6))
        static let onBanner = Color(light: Color(hex: 0xFFFDF8), dark: Color(hex: 0x1A1210))
        /// Gold for money and wins, the same at night (it carries ink text).
        static let gold = Color(hex: 0xF2B83A)
        static let goldLight = Color(hex: 0xFFE08A)
        /// Cherry's highlight stripe, on gauges.
        static let cherryLight = Color(hex: 0xFF7468)
    }
}

/// How a panel's hard shadow reads.
enum InkLift {
    /// Soft pink: an ordinary panel.
    case soft
    /// Cherry: this needs you.
    case hot
    /// Ink: a hero card, a button.
    case ink
    /// None: a panel inside a panel.
    case flat

    var color: Color {
        switch self {
        case .soft: DS.Ink.shade
        case .hot: DS.Colors.brand
        case .ink: DS.Ink.line
        case .flat: .clear
        }
    }
}

extension View {
    /// A paper panel: ink edge and a hard offset shadow.
    func inkPanel(radius: CGFloat = 18, lift: InkLift = .soft, fill: Color = DS.Ink.paper, line: CGFloat = 3, drop: CGSize = CGSize(width: 5, height: 6)) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(DS.Ink.line, lineWidth: line))
            .background(shape.fill(lift.color).offset(drop))
    }
}

// MARK: - Banner card

/// A hero card: an ink banner with a caps label, then its content.
struct InkBannerCard<Content: View, Trailing: View>: View {
    let title: String
    var lift: InkLift = .ink
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            // A Spacer, not a flexible trailing frame: with no trailing view
            // the frame collapses and the title would sit centred.
            HStack(spacing: 8) {
                Text(title.uppercased())
                    .kerning(1.3)
                Spacer(minLength: 0)
                trailing()
                    .kerning(0.5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(DS.Typography.brand(.footnote, weight: .semibold))
            .foregroundStyle(DS.Ink.onBanner)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(DS.Ink.banner)
            content()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .inkPanel(radius: 16, lift: lift)
    }
}

extension InkBannerCard where Trailing == EmptyView {
    init(title: String, lift: InkLift = .ink, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, lift: lift, trailing: { EmptyView() }, content: content)
    }
}

// MARK: - Chip

/// A small capsule label, outlined in ink.
struct InkChip: View {
    let text: String
    var symbol: String? = nil
    var style: Style = .plain

    enum Style { case plain, hot, gold, mint }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(DS.Typography.brandFixed(10, weight: .bold)) }
            Text(text)
        }
        .font(DS.Typography.brand(.caption, weight: .semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(background, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 2))
    }

    private var background: Color {
        switch style {
        case .plain: DS.Colors.surfaceRaised
        case .hot: DS.Colors.brand
        case .gold: DS.Ink.gold
        case .mint: DS.Colors.accentMint
        }
    }

    private var foreground: Color {
        switch style {
        case .plain: DS.Colors.textPrimary
        case .hot: DS.Colors.textOnBrand
        case .gold, .mint: Color(hex: 0x2B1712)
        }
    }
}

// MARK: - Gauges

/// An anime HP bar: slanted, outlined, a highlight stripe, ticks every
/// tenth.
struct HPGauge: View {
    /// 0…1.
    let value: Double
    var fill: Color = DS.Ink.gold
    var highlight: Color = DS.Ink.goldLight
    var height: CGFloat = 22
    var ticks = true

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(DS.Colors.surfaceRaised)
                LinearGradient(stops: [.init(color: highlight, location: 0), .init(color: highlight, location: 0.32),
                                       .init(color: fill, location: 0.32), .init(color: fill, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: w * min(1, max(0, value)))
                if ticks {
                    ForEach(1..<10, id: \.self) { i in
                        Rectangle().fill(DS.Ink.line.opacity(0.5)).frame(width: 2).offset(x: w * CGFloat(i) / 10 - 1)
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(DS.Ink.line, lineWidth: 3))
        .background(RoundedRectangle(cornerRadius: 4).fill(DS.Ink.line).offset(x: 3, y: 3))
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.21, d: 1, tx: height * 0.21, ty: 0))
        .accessibilityElement()
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }
}

/// One slanted segment per unit: filled ones in cherry (gold when every
/// unit is full), empty ones dashed. Charges up once, segment by segment,
/// when it first appears; then it holds still.
struct ChargeGauge: View {
    let total: Int
    let filled: Int
    var segmentWidth: CGFloat = 24
    var height: CGFloat = 22
    @State private var charged = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFull: Bool { total > 0 && filled >= total }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(total, 0), id: \.self) { i in
                segment(on: i < filled)
                    .scaleEffect(y: charged ? 1 : 0, anchor: .bottom)
                    .opacity(charged ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.5).delay(Double(i) * 0.05), value: charged)
            }
        }
        .padding(.leading, 4)
        .onAppear { charged = true }
        .accessibilityElement()
        .accessibilityLabel("\(filled) of \(total) rented")
    }

    private func segment(on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        let fill = isFull ? DS.Ink.gold : DS.Colors.brand
        let light = isFull ? DS.Ink.goldLight : DS.Ink.cherryLight
        return Group {
            if on {
                shape.fill(LinearGradient(stops: [.init(color: light, location: 0), .init(color: light, location: 0.34),
                                                  .init(color: fill, location: 0.34), .init(color: fill, location: 1)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    .background(shape.fill(DS.Ink.line).offset(x: 2, y: 3))
            } else {
                shape.fill(DS.Colors.surfaceRaised)
                    .overlay(shape.strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, dash: [4, 3])))
            }
        }
        .frame(width: segmentWidth, height: height)
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.28, d: 1, tx: height * 0.28, ty: 0))
    }
}

// MARK: - Lettering

/// Manga sound-effect lettering: a fill colour inside an ink outline.
struct SFXText: View {
    let text: String
    var size: CGFloat = 26
    var fill: Color = DS.Ink.gold
    var tilt: Double = -8

    var body: some View {
        let base = Text(text).font(DS.Typography.brandFixed(size, weight: .bold))
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) / 8 * 2 * .pi
                base.foregroundStyle(DS.Ink.line).offset(x: cos(a) * size * 0.08, y: sin(a) * size * 0.08)
            }
            base.foregroundStyle(fill)
        }
        .rotationEffect(.degrees(tilt))
        .accessibilityHidden(true)
    }
}

// MARK: - Screentone

/// Printed halftone dots, for shading behind art (never behind words).
struct Screentone: View {
    var color: Color = DS.Ink.tone
    var spacing: CGFloat = 6
    var dot: CGFloat = 1.3

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = spacing / 2
            while y < size.height {
                var x: CGFloat = spacing / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - dot, y: y - dot, width: dot * 2, height: dot * 2)), with: .color(color))
                    x += spacing
                }
                y += spacing
            }
        }
        .accessibilityHidden(true)
    }
}

/// Manga focus lines radiating from a point, fading toward it.
struct FocusLines: View {
    var color: Color = DS.Ink.shade.opacity(0.6)
    var center = UnitPoint(x: 0.5, y: 0.6)
    var count = 54

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * center.x, y: size.height * center.y)
            let reach = hypot(size.width, size.height)
            for i in 0..<count {
                let a = Double(i) / Double(count) * 2 * .pi
                let spread = 0.022
                var wedge = Path()
                wedge.move(to: CGPoint(x: c.x + cos(a) * 60, y: c.y + sin(a) * 60))
                wedge.addLine(to: CGPoint(x: c.x + cos(a - spread) * reach, y: c.y + sin(a - spread) * reach))
                wedge.addLine(to: CGPoint(x: c.x + cos(a + spread) * reach, y: c.y + sin(a + spread) * reach))
                wedge.closeSubpath()
                context.fill(wedge, with: .color(color))
            }
        }
        .mask(RadialGradient(colors: [.clear, .black, .black.opacity(0)], center: center, startRadius: 30, endRadius: 260))
        .accessibilityHidden(true)
    }
}

// MARK: - Charge-up hold

/// A button you hold to fire: a ring charges around it while you press,
/// and the action runs when it's full. For actions too broad for a tap
/// (mark everything read). VoiceOver gets the action straight away.
struct ChargeHoldButton: View {
    let symbol: String
    let label: String
    var duration: Double = 0.8
    let action: () -> Void

    @State private var charge: CGFloat = 0
    @State private var fired = false
    @Environment(\.feedback) private var feedback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: symbol)
            .font(DS.Typography.brandFixed(18, weight: .bold))
            .foregroundStyle(fired ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
            .frame(width: 44, height: 44)
            .background(Circle().fill(fired ? DS.Colors.brand : DS.Colors.surfaceRaised))
            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .overlay(
                Circle().trim(from: 0, to: charge)
                    .stroke(DS.Ink.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(-4)
            )
            .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3))
            .scaleEffect(charge > 0 && !reduceMotion ? 1 + charge * 0.12 : 1)
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: duration) {
                fire()
            } onPressingChanged: { pressing in
                if pressing {
                    feedback?.play(.charge(0.5))
                    withAnimation(.linear(duration: duration)) { charge = 1 }
                } else if !fired {
                    withAnimation(.easeOut(duration: 0.2)) { charge = 0 }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityHint("Touch and hold")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { fire() }
    }

    private func fire() {
        feedback?.play(.stamp)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { fired = true }
        action()
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.easeOut(duration: 0.3)) { fired = false; charge = 0 }
        }
    }
}

// MARK: - Shake once

/// A side-to-side shake, the manga "jolt" for something that just landed.
private struct ShakeEffect: GeometryEffect {
    var progress: CGFloat
    var travel: CGFloat = 9
    var shakes: CGFloat = 3

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        // Fades as it goes, so it settles rather than stops.
        let x = travel * (1 - progress) * sin(progress * .pi * shakes * 2)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

private struct ShakeOnce: ViewModifier {
    let isArriving: Bool
    /// False while something covers the view (a sheet closing over it);
    /// the shake waits until it can be seen.
    let canPlay: Bool
    let onDone: () -> Void
    @State private var progress: CGFloat = 1
    @State private var playing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feedback) private var feedback

    func body(content: Content) -> some View {
        content
            .modifier(ShakeEffect(progress: progress))
            .onAppear { playIfReady() }
            .onChange(of: isArriving) { _, _ in playIfReady() }
            .onChange(of: canPlay) { _, _ in playIfReady() }
    }

    private func playIfReady() {
        guard isArriving, canPlay, !playing else { return }
        playing = true
        Task { @MainActor in
            // Let the sheet's dismissal finish first.
            try? await Task.sleep(for: .milliseconds(450))
            feedback?.play(.drop)
            guard !reduceMotion else { playing = false; onDone(); return }
            progress = 0
            withAnimation(.linear(duration: 0.55)) { progress = 1 } completion: {
                playing = false
                onDone()
            }
        }
    }
}

extension View {
    /// Shakes once when `isArriving` turns true (or the view appears with
    /// it true), then calls `onDone` so the caller can spend it.
    func shakeOnce(_ isArriving: Bool, canPlay: Bool = true, onDone: @escaping () -> Void) -> some View {
        modifier(ShakeOnce(isArriving: isArriving, canPlay: canPlay, onDone: onDone))
    }
}

// MARK: - Lists and forms

extension View {
    /// A system List or Form in the manga look: a cream page behind the
    /// white rows (so each group reads as a paper card) and Fredoka text.
    /// No `.tint`: the accent colour already is the app's tint, and
    /// re-setting it here turned the paw bar's highlight system blue.
    func inkList() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(DS.Colors.background.ignoresSafeArea())
            .font(DS.Typography.body)
            .listRowSpacing(4)
    }
}

extension View {
    /// A List row drawn as its own ink card: no system row background or
    /// separator, a little room between cards. Swipe actions and context
    /// menus keep working.
    func inkRow(lift: InkLift = .soft) -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkPanel(radius: 18, lift: lift)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 18))
    }
}

/// A List row that pushes `value` when tapped, drawn as an ink card with
/// its own chevron (the system disclosure indicator would sit outside the
/// card).
struct InkLinkRow<Value: Hashable, Content: View>: View {
    let value: Value
    var lift: InkLift = .soft
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            NavigationLink(value: value) { EmptyView() }.opacity(0)
            HStack(spacing: 10) {
                content()
                Image(systemName: "chevron.forward")
                    .font(DS.Typography.brandFixed(13, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .inkRow(lift: lift)
    }
}

/// `InkLinkRow` for a ScrollView, where there is no List row to tap: the
/// whole card is the link. (InkLinkRow's hidden link only works in Lists.)
struct InkLinkCard<Value: Hashable, Content: View>: View {
    let value: Value
    var lift: InkLift = .soft
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationLink(value: value) {
            HStack(spacing: 10) {
                content()
                Image(systemName: "chevron.forward")
                    .font(DS.Typography.brandFixed(13, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkPanel(radius: 18, lift: lift)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(DSPressStyle(scale: 0.98))
    }
}

/// The ink edge behind one row of a system Form section.
private struct InkFormRowBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(DS.Ink.paper)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.shade).offset(x: 3, y: 4))
            // Each row is clipped to its cell, so keep the ink edge and the
            // drop inside it: a hair in on the left, the drop's width on the
            // right and its height below.
            .padding(.leading, 1.5)
            .padding(.trailing, 4.5)
            .padding(.top, 2)
            .padding(.bottom, 5.5)
    }
}

extension View {
    /// Every row of this Form section on its own small ink card, without
    /// system separators. Apply to a `Section`.
    func inkFormRows() -> some View {
        self
            .listRowBackground(InkFormRowBackground())
            .listRowSeparator(.hidden)
    }
}
