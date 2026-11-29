//
//  DSTypography.swift
//  RentalApp
//
//  Design System — Type scale: Fredoka throughout, each size tied to a
//  system text style so Dynamic Type scales everything.
//

import SwiftUI

extension DS {

    enum Typography {

        // MARK: Brand

        /// Fredoka, the app's one face (bundled in `Resources/Fonts`, OFL),
        /// scaled with Dynamic Type relative to `style`. Every style below
        /// is Fredoka too, so every screen reads as the same book.
        static func brand(_ size: CGFloat, weight: Font.Weight = .bold, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
            Font.custom("Fredoka", size: size, relativeTo: style).weight(weight)
        }

        /// Fredoka at a system text style's size: body copy on the
        /// onboarding screens, which are in the brand face throughout.
        static func brand(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
            let size: CGFloat = switch style {
            case .largeTitle: 34
            case .title: 28
            case .title2: 22
            case .title3: 20
            case .headline: 17
            case .callout: 16
            case .subheadline: 15
            case .footnote: 13
            case .caption: 12
            case .caption2: 11
            default: 17
            }
            return brand(size, weight: weight, relativeTo: style)
        }

        /// Fixed-size Fredoka, for art that is laid out to the point (the
        /// launch animation), where scaling would break the composition.
        static func brandFixed(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
            Font.custom("Fredoka", fixedSize: size).weight(weight)
        }

        // MARK: Display

        /// Hero numbers and splash moments.
        static let display = brand(.largeTitle, weight: .bold)

        /// Screen titles.
        static let title1 = brand(.title, weight: .bold)

        /// Section titles.
        static let title2 = brand(.title2, weight: .bold)

        /// Card titles.
        static let title3 = brand(.title3, weight: .semibold)

        // MARK: Body

        /// Emphasized row / list titles.
        static let headline = brand(.headline, weight: .semibold)

        /// Default reading text.
        static let body = brand(.body, weight: .regular)

        /// Slightly smaller supporting text.
        static let callout = brand(.callout, weight: .regular)

        /// Secondary labels.
        static let subheadline = brand(.subheadline, weight: .medium)

        // MARK: Small

        /// Metadata and timestamps.
        static let footnote = brand(.footnote, weight: .regular)

        /// Badges, chips, and fine print.
        static let caption = brand(.caption, weight: .medium)

        /// Tiny all-caps labels (use with `.textCase(.uppercase)` + tracking).
        static let overline = brand(.caption2, weight: .semibold)

        // MARK: Numeric

        /// Large stat values — monospaced digits so counters don't jitter.
        static let statValue = brand(.title, weight: .bold).monospacedDigit()

        /// Compact stat values inside cards.
        static let statValueSmall = brand(.title3, weight: .bold).monospacedDigit()
    }
}

// MARK: - Convenience Text Styles

extension View {

    /// Tiny uppercase section label, e.g. "PORTFOLIO".
    func dsOverline() -> some View {
        self
            .font(DS.Typography.overline)
            .textCase(.uppercase)
            .kerning(1.1)
            .foregroundStyle(DS.Colors.textTertiary)
    }
}
