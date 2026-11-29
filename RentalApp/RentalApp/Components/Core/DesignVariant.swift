//
//  DesignVariant.swift
//  RentalApp (Purrperty)
//
//  Components — Which design of a screen is showing, while several are
//  being compared. Test builds show a small switcher on the screen's edge;
//  release builds always show the current design until one is picked.
//

import SwiftUI

enum DesignVariant: String, CaseIterable, Identifiable {
    case now = "Now"
    case one = "1"
    case two = "2"
    case three = "3"

    var id: String { rawValue }

    /// The last one picked for a screen, in test builds.
    static func saved(_ key: String) -> DesignVariant {
        #if DEBUG
        UserDefaults.standard.string(forKey: key).flatMap(DesignVariant.init(rawValue:)) ?? .one
        #else
        .now
        #endif
    }
}

#if DEBUG
/// Test builds: flip between a screen's designs.
struct DesignVariantSwitcher: View {
    @Binding var variant: DesignVariant
    /// Where the pick is kept, so the screen opens on it next time.
    let key: String
    @Environment(\.feedback) private var feedback

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DesignVariant.allCases) { option in
                Button {
                    feedback?.play(.tap)
                    withAnimation(DS.Motion.bouncy) { variant = option }
                    UserDefaults.standard.set(option.rawValue, forKey: key)
                } label: {
                    Text(option.rawValue)
                        .font(DS.Typography.brand(.caption, weight: .bold))
                        .foregroundStyle(variant == option ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
                        .frame(minWidth: 34, minHeight: 30)
                        .background(Capsule().fill(variant == option ? DS.Colors.brand : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(SquishStyle(scale: 0.9))
                .accessibilityLabel("Design \(option.rawValue)")
            }
        }
        .padding(3)
        .dsGlass(.regular.interactive(), in: .capsule)
    }
}
#endif
