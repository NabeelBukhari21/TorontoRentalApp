//
//  PortfolioShortcuts.swift
//  RentalApp (Purrperty)
//
//  Properties — A row of shortcuts to the places that run the portfolio
//  (tenants, listings, money, insurance, vendors), which used to live only
//  in the page's ••• menu.
//

import SwiftUI

struct PortfolioShortcuts: View {

    @Environment(AppRouter.self) private var router

    private struct Shortcut: Identifiable {
        let title: String
        let symbol: String
        let accent: DSAccent
        let route: AppRoute
        var id: String { title }
    }

    private let shortcuts: [Shortcut] = [
        .init(title: "Tenants", symbol: AppSymbol.tenants.rawValue, accent: .sky, route: .tenants),
        .init(title: "Listings", symbol: "megaphone.fill", accent: .cherry, route: .listings),
        .init(title: "Money", symbol: "chart.bar.doc.horizontal.fill", accent: .gold, route: .accounting),
        .init(title: "Insurance", symbol: "checkmark.shield.fill", accent: .mint, route: .insurance),
        .init(title: "Vendors", symbol: "wrench.and.screwdriver.fill", accent: .blush, route: .vendors),
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(shortcuts) { shortcut in
                    Button { router.push(shortcut.route) } label: {
                        VStack(spacing: 6) {
                            IconTile(symbol: shortcut.symbol, accent: shortcut.accent, size: 40, lifts: false)
                            Text(shortcut.title)
                                .font(DS.Typography.brandFixed(12, weight: .semibold))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(width: 76, height: 84)
                        .inkPanel(radius: 16, lift: .soft, line: 2.5, drop: CGSize(width: 3, height: 4))
                    }
                    .buttonStyle(SquishStyle(scale: 0.94))
                    .accessibilityLabel(shortcut.title)
                }
            }
            .padding(.vertical, 6)
            .padding(.trailing, 8)
        }
        .scrollClipDisabled()
    }
}
