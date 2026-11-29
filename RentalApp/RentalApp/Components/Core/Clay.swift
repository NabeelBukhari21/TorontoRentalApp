//
//  Clay.swift
//  RentalApp (Purrperty)
//
//  Components/Core — Soft moulded surfaces: the clay fill. (Its press
//  style is in `ButtonMotion`; icons are `IconTile`.)
//

import SwiftUI

// MARK: - Clay

extension ShapeStyle where Self == AnyShapeStyle {
    /// A soft moulded surface: lit from the top left, shaded below.
    static func clay(_ color: Color, shade: Color, size: CGFloat) -> AnyShapeStyle {
        AnyShapeStyle(
            color
                .shadow(.inner(color: .white.opacity(0.6), radius: size * 0.05, x: size * 0.03, y: size * 0.05))
                .shadow(.inner(color: shade.opacity(0.45), radius: size * 0.08, x: -size * 0.03, y: -size * 0.07))
        )
    }
}
