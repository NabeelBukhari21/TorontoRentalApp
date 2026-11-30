//
//  BrandNavigationBar.swift
//  RentalApp (Purrperty)
//
//  Design System — Navigation titles in Fredoka, the brand face, so a
//  pushed screen's "Rent" or "Settings" matches the manga pages. Only the
//  title fonts change; the bar's own (glass) appearance is left alone.
//

import UIKit

enum BrandNavigationBar {
    static func install() {
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: fredoka(size: 34, weight: .bold, style: .largeTitle)]
        bar.titleTextAttributes = [.font: fredoka(size: 17, weight: .semibold, style: .headline)]
    }

    /// Fredoka at a weight, scaled with Dynamic Type; the system font if
    /// it isn't available.
    private static func fredoka(size: CGFloat, weight: UIFont.Weight, style: UIFont.TextStyle) -> UIFont {
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Fredoka",
            .traits: [UIFontDescriptor.TraitKey.weight: weight],
        ])
        let font = UIFont(descriptor: descriptor, size: size)
        let base = font.familyName == "Fredoka" ? font : .systemFont(ofSize: size, weight: weight)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }
}
