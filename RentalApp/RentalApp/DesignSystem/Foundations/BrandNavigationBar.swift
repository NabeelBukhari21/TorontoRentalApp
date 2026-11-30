//
//  BrandNavigationBar.swift
//  RentalApp (Purrperty)
//
//  Design System — The navigation bar as the top of a manga panel: solid
//  paper once content scrolls under it, Fredoka titles in ink, and
//  a thin ink rule along its bottom edge. Set once, app-wide.
//

import SwiftUI
import UIKit

enum BrandNavigationBar {
    static func install() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(DS.Ink.paper)
        appearance.shadowColor = UIColor(DS.Ink.line).withAlphaComponent(0.85)
        let ink = UIColor(DS.Ink.line)
        appearance.largeTitleTextAttributes = [.font: fredoka(size: 34, weight: .bold, style: .largeTitle), .foregroundColor: ink]
        appearance.titleTextAttributes = [.font: fredoka(size: 17, weight: .semibold, style: .headline), .foregroundColor: ink]

        // At the top of a page the bar stays clear, so large titles,
        // subtitles and search fields draw as usual; once content scrolls
        // under it, it turns to solid paper.
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.largeTitleTextAttributes = appearance.largeTitleTextAttributes
        edge.titleTextAttributes = appearance.titleTextAttributes

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = appearance
        bar.compactAppearance = appearance
        bar.scrollEdgeAppearance = edge
        bar.compactScrollEdgeAppearance = edge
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
