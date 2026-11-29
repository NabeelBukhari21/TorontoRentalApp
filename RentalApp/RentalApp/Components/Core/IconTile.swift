//
//  IconTile.swift
//  RentalApp (Purrperty)
//
//  Components/Core — The app's icon: a solid white glyph on a glossy
//  tile of one accent, lit from above. Every coloured icon (filters,
//  quick actions, pins, kinds of result, settings rows, onboarding props)
//  uses it, so they read as one set.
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

/// A white glyph on a glossy accent tile.
struct IconTile: View {
    let symbol: String
    let accent: DSAccent
    var size: CGFloat = 64
    /// A circle instead of the rounded square, for small inline badges.
    var isRound = false
    /// The soft coloured shadow under the tile. Off where tiles sit
    /// tight in a row or on a map, where the shadow would muddy.
    var lifts = true

    var body: some View {
        let shape = isRound
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))

        shape
            .fill(accent.tileGradient)
            // Gloss across the top, like light on glass.
            .overlay {
                shape.fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.32), location: 0),
                            .init(color: .white.opacity(0.06), location: 0.5),
                            .init(color: .clear, location: 0.5)],
                    startPoint: .top, endPoint: .bottom))
            }
            // A bright rim on top, fading out below.
            .overlay {
                // Stroked on the edge and clipped, so only the inner half shows.
                shape.stroke(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                    lineWidth: max(1.5, size * 0.044))
                    .clipShape(shape)
            }
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.white)
                    .shadow(color: accent.tileColors[1].opacity(0.6), radius: max(0.5, size * 0.02), y: size * 0.015)
            }
            .frame(width: size, height: size)
            .shadow(color: lifts ? accent.tileColors[1].opacity(0.28) : .clear, radius: size * 0.1, y: size * 0.07)
            .accessibilityHidden(true)
    }
}

#Preview("Icon tiles") {
    VStack(spacing: 20) {
        ForEach([64.0, 44, 28], id: \.self) { size in
            HStack(spacing: 14) {
                IconTile(symbol: "door.left.hand.open", accent: .sky, size: size)
                IconTile(symbol: "flame.fill", accent: .cherry, size: size)
                IconTile(symbol: "calendar.badge.clock", accent: .gold, size: size)
                IconTile(symbol: "dollarsign", accent: .blush, size: size)
                IconTile(symbol: "checkmark", accent: .mint, size: size, isRound: size < 30)
            }
        }
    }
    .padding()
}
