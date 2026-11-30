//
//  DSButton.swift
//  RentalApp
//
//  Design System — Buttons.
//  Five variants, three sizes, loading state, press-scale feedback.
//

import SwiftUI

struct DSButton: View {

    // MARK: Variant

    enum Variant {
        /// Brand gradient fill with glow. One per screen.
        case primary
        /// Tinted surface fill. Standard secondary action.
        case secondary
        /// Text-only. Low emphasis.
        case ghost
        /// Red fill for destructive actions.
        case destructive
        /// White surface with a hairline. For use over ambient, coloured or
        /// photo backgrounds. (Was `.glass` in the previous theme.)
        case soft
    }

    // MARK: Size

    enum Size {
        case small, medium, large

        var font: Font {
            switch self {
            case .small: DS.Typography.caption
            case .medium: DS.Typography.subheadline
            case .large: DS.Typography.headline
            }
        }

        var verticalPadding: CGFloat {
            switch self {
            case .small: DS.Spacing.sm
            case .medium: DS.Spacing.md
            case .large: DS.Spacing.lg
            }
        }

        var horizontalPadding: CGFloat {
            switch self {
            case .small: DS.Spacing.md
            case .medium: DS.Spacing.lg
            case .large: DS.Spacing.xl
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .small: DS.Radius.sm
            case .medium: DS.Radius.md
            case .large: DS.Radius.lg
            }
        }
    }

    // MARK: Properties

    let title: String
    var icon: String? = nil
    var variant: Variant = .primary
    var size: Size = .medium
    var isFullWidth: Bool = false
    var isLoading: Bool = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    // MARK: Body

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.sm) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(foregroundColor)
                } else if let icon {
                    Image(systemName: icon)
                        .font(size.font.weight(.semibold))
                }

                Text(title)
                    .font(size.font.weight(.semibold))
            }
            .frame(maxWidth: isFullWidth ? .infinity : nil)
            .padding(.vertical, size.verticalPadding)
            .padding(.horizontal, size.horizontalPadding)
            .foregroundStyle(foregroundColor)
            .background(background)
            .clipShape(shape)
            // The manga look: an ink edge and a hard offset shadow; none for ghost.
            .overlay { if variant != .ghost { shape.strokeBorder(DS.Ink.line, lineWidth: 2.5) } }
            .background { if variant != .ghost { shape.fill(lift).offset(x: 2, y: 3) } }
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(DSPressStyle())
        .disabled(isLoading)
        .sakugaTap(variant == .primary && isEnabled && !isLoading)
    }

    // MARK: Styling

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
    }

    /// The hard shadow: ink under the filled buttons, soft pink under the rest.
    private var lift: Color {
        switch variant {
        case .primary, .destructive: DS.Ink.line
        default: DS.Ink.shade
        }
    }

    private var foregroundColor: Color {
        switch variant {
        // White on cherry 5.25 (light), 4.75 (dark).
        case .primary, .destructive: DS.Colors.textOnBrand
        // `brandInk`, not `brand`: red text on paper needs the ink shade to
        // pass AA.
        case .secondary: DS.Colors.brandInk
        case .soft: DS.Colors.brandInk
        case .ghost: DS.Colors.textSecondary
        }
    }

    @ViewBuilder
    private var background: some View {
        switch variant {
        case .primary:
            DS.Colors.brand
        case .secondary:
            DS.Ink.paper
        case .ghost:
            Color.clear
        case .destructive:
            DS.Colors.dangerFill
        case .soft:
            DS.Colors.surfaceRaised
        }
    }
}

// MARK: - Icon-Only Button

/// A compact circular icon button (toolbar actions, card actions).
struct DSIconButton: View {

    let icon: String
    var variant: DSButton.Variant = .soft
    var diameter: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: diameter * 0.4, weight: .bold))
                .foregroundStyle(variant == .primary ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
                .frame(width: diameter, height: diameter)
                .background(iconBackground)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3))
        }
        .buttonStyle(DSPressStyle(scale: 0.9))
    }

    @ViewBuilder
    private var iconBackground: some View {
        switch variant {
        case .primary:
            DS.Colors.brand
        default:
            DS.Ink.paper
        }
    }
}

// MARK: - Previews

#Preview("Buttons") {
    ZStack {
        DSAmbientBackground()

        VStack(spacing: DS.Spacing.lg) {
            DSButton(title: "Add Property", icon: DS.Icons.add, variant: .primary, size: .large, isFullWidth: true) {}
            DSButton(title: "View Report", variant: .secondary) {}
            DSButton(title: "Skip for now", variant: .ghost) {}
            DSButton(title: "Delete Lease", variant: .destructive) {}
            DSButton(title: "Ask AI", icon: DS.Icons.ai, variant: .soft) {}
            DSButton(title: "Saving…", variant: .primary, isLoading: true) {}

            HStack(spacing: DS.Spacing.md) {
                DSIconButton(icon: DS.Icons.search) {}
                DSIconButton(icon: DS.Icons.filter) {}
                DSIconButton(icon: DS.Icons.add, variant: .primary) {}
            }
        }
        .padding(DS.Spacing.xxl)
    }
}
