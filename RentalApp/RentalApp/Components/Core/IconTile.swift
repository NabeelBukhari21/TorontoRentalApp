//
//  IconTile.swift
//  RentalApp (Purrperty)
//
//  Components/Core — The app's icon, drawn the manga way: a flat tile of
//  one colour, outlined in ink, with a hard ink shadow. Every coloured icon
//  (filters, quick actions, kinds of result, settings rows, onboarding
//  props) uses it, so they read as one set. The gradients below are the
//  map pins'.
//

import SwiftUI

extension DSAccent {
    /// The tile's gradient, light at the top to deep at the bottom. Fixed
    /// in both modes because it carries a white glyph: the middle of each
    /// is 2.9–4.8 against white (3:1 is the bar for graphics), and the
    /// glyph's shadow lifts it further.
    var tileColors: [Color] {
        switch self {
        case .cherry: [Color(hex: 0xEF4A48), Color(hex: 0xB8262A)]
        case .blush:  [Color(hex: 0xF4766E), Color(hex: 0xC23E48)]
        case .gold:   [Color(hex: 0xF7B92F), Color(hex: 0xAD6A00)]
        case .mint:   [Color(hex: 0x22C493), Color(hex: 0x08805F)]
        case .sky:    [Color(hex: 0x4AA6FF), Color(hex: 0x1866CC)]
        }
    }

    var tileGradient: LinearGradient {
        LinearGradient(colors: tileColors, startPoint: .top, endPoint: .bottom)
    }
}

/// A glyph on a flat, ink-outlined tile.
struct IconTile: View {
    let symbol: String
    let accent: DSAccent
    var size: CGFloat = 64
    /// A circle instead of the rounded square, for small inline badges.
    var isRound = false
    /// The hard ink shadow. Off where tiles sit tight in a row.
    var lifts = true
    /// A white tile with an ink glyph: the plain, nothing-wrong state.
    var isPlain = false

    var body: some View {
        let shape = isRound
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
        let line = max(2, size * 0.055)

        shape
            .fill(isPlain ? DS.Colors.surfaceRaised : accent.fill)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(isPlain ? DS.Colors.textPrimary : accent.onFill)
            }
            .overlay(shape.stroke(DS.Ink.line, lineWidth: line).padding(line / 2))
            .frame(width: size, height: size)
            .background {
                if lifts { shape.fill(DS.Ink.line).offset(x: size * 0.05, y: size * 0.07) }
            }
            .accessibilityHidden(true)
    }
}

#Preview("Icon tiles") {
    VStack(spacing: 20) {
        ForEach([64.0, 44, 28], id: \.self) { size in
            HStack(spacing: 14) {
                IconTile(symbol: "door.left.hand.open", accent: .sky, size: size, isPlain: true)
                IconTile(symbol: "flame.fill", accent: .cherry, size: size)
                IconTile(symbol: "calendar.badge.clock", accent: .gold, size: size)
                IconTile(symbol: "dollarsign", accent: .blush, size: size)
                IconTile(symbol: "checkmark", accent: .mint, size: size, isRound: size < 30)
            }
        }
    }
    .padding()
}
