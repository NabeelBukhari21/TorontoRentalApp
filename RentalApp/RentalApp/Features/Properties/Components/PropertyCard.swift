//
//  PropertyCard.swift
//  RentalApp (Purrperty)
//
//  Properties — Property card with a gradient "photo" hero
//  (procedural skyline placeholder), occupancy status, and stats.
//  Also home to the shared hero image + map preview placeholders.
//

import SwiftUI

// MARK: - Hero "Photo" Placeholder

/// Procedural property image: layered gradient + window grid + glow.
/// Swaps for real photos later (`AsyncImage` drops straight in).
struct PropertyHeroImage: View {

    let property: Property
    var height: CGFloat = 148
    /// The type chip in the corner. Off where the hero carries its own
    /// title block, which the chip would sit under.
    var showsKind = true

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PropertyPalettes.gradient(property.paletteIndex)

            // Window grid texture.
            Canvas { context, size in
                let cell: CGFloat = 16
                let inset: CGFloat = 4
                var y: CGFloat = 6
                var row = 0
                while y < size.height {
                    var x: CGFloat = 8
                    var column = 0
                    while x < size.width {
                        // Deterministic sparse "lit windows" — champagne gold.
                        let lit = (row * 7 + column * 13) % 9 == 0
                        let rect = CGRect(x: x, y: y, width: cell - inset, height: cell - inset)
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 2),
                            with: .color(
                                lit
                                    ? DS.Colors.onFixedColor.opacity(0.85)
                                    : DS.Colors.onFixedColor.opacity(0.22)
                            )
                        )
                        x += cell
                        column += 1
                    }
                    y += cell
                    row += 1
                }
            }

            // Depth vignette.
            LinearGradient(
                colors: [.clear, DS.Colors.mediaBackground.opacity(0.25)],
                startPoint: .center,
                endPoint: .bottom
            )

            if showsKind {
                PropertyKindChip(kind: property.kind)
                    .padding(DS.Spacing.md)
            }
        }
        .frame(height: height)
        .clipped()
    }
}

// MARK: - Kind Chip

struct PropertyKindChip: View {

    let kind: PropertyKind

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: kind.icon)
                .font(DS.Typography.brandFixed(10, weight: .bold))
            Text(kind.rawValue)
                .font(DS.Typography.brandFixed(11, weight: .semibold))
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .padding(.horizontal, DS.Spacing.sm + 2)
        .padding(.vertical, DS.Spacing.xs + 1)
        .background(DS.Colors.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Colors.outline, lineWidth: 1))
    }
}

// MARK: - Occupancy Badge

struct PropertyOccupancyBadge: View {

    let property: Property

    var body: some View {
        DSBadge(
            text: property.isFull
                ? "Fully occupied"
                : "\(property.vacantCount) vacant",
            kind: property.isFull ? .success : .warning,
            icon: property.isFull ? "checkmark.circle.fill" : "door.left.hand.open"
        )
    }
}

// MARK: - Building picture

/// A home drawn the manga way: its building, outlined in ink, on a
/// dotted sky. The shape follows the kind: a tower, a low-rise, a house
/// or a storefront.
struct BuildingPicture: View {
    let kind: PropertyKind
    var size: CGFloat = 104

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
        ZStack {
            Color(light: Color(hex: 0xEAF6FF), dark: Color(hex: 0x1D2A33))
            Screentone(color: Color(light: Color(hex: 0xB9DEF6), dark: Color(hex: 0x2C4352)), spacing: 7, dot: 1.4)
            Canvas { context, canvas in
                let k = canvas.width / 96
                draw(&context, k: k)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(DS.Ink.line, lineWidth: 3))
        .background(shape.fill(DS.Ink.line).offset(x: 3, y: 4))
        .accessibilityHidden(true)
    }

    private func draw(_ c: inout GraphicsContext, k: CGFloat) {
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * k, y: y * k, width: w * k, height: h * k) }
        func block(_ rect: CGRect, _ fill: Color, line: CGFloat = 3) {
            c.fill(Path(rect), with: .color(fill))
            c.stroke(Path(rect), with: .color(DS.Ink.line), lineWidth: line * k)
        }
        func poly(_ pts: [CGPoint], _ fill: Color) {
            var p = Path(); p.addLines(pts.map { CGPoint(x: $0.x * k, y: $0.y * k) }); p.closeSubpath()
            c.fill(p, with: .color(fill))
            c.stroke(p, with: .color(DS.Ink.line), style: StrokeStyle(lineWidth: 3 * k, lineJoin: .round))
        }
        func windows(_ rects: [CGRect]) { for w in rects { c.fill(Path(w), with: .color(DS.Ink.line)) } }
        let paper = DS.Ink.paper, cherry = DS.Colors.brand, gold = DS.Ink.gold
        var ground = Path(); ground.move(to: CGPoint(x: 0, y: 84 * k)); ground.addLine(to: CGPoint(x: 96 * k, y: 84 * k))

        switch kind {
        case .condo:
            block(r(30, 12, 36, 72), paper)
            block(r(24, 8, 48, 8), cherry)
            windows([r(36, 22, 7, 7), r(53, 22, 7, 7), r(36, 36, 7, 7), r(53, 36, 7, 7), r(36, 50, 7, 7), r(53, 50, 7, 7)])
            block(r(43, 66, 10, 18), gold, line: 2.5)
            c.fill(Path(ellipseIn: r(7, 61, 18, 18)), with: .color(DS.Colors.accentMint))
            c.stroke(Path(ellipseIn: r(7, 61, 18, 18)), with: .color(DS.Ink.line), lineWidth: 2.5 * k)
        case .multiUnit:
            block(r(10, 34, 76, 50), paper)
            poly([CGPoint(x: 6, y: 34), CGPoint(x: 90, y: 34), CGPoint(x: 82, y: 24), CGPoint(x: 14, y: 24)], cherry)
            windows([r(18, 42, 10, 9), r(34, 42, 10, 9), r(52, 42, 10, 9), r(68, 42, 10, 9), r(18, 58, 10, 9), r(68, 58, 10, 9)])
            block(r(42, 70, 12, 14), gold, line: 2.5)
        case .house:
            block(r(62, 22, 9, 18), paper, line: 2.5)
            poly([CGPoint(x: 16, y: 46), CGPoint(x: 48, y: 18), CGPoint(x: 80, y: 46)], cherry)
            block(r(22, 46, 52, 38), paper)
            windows([r(30, 54, 12, 11)])
            block(r(52, 60, 13, 24), gold, line: 2.5)
        case .commercial:
            block(r(12, 30, 72, 54), paper)
            poly([CGPoint(x: 8, y: 40), CGPoint(x: 88, y: 40), CGPoint(x: 84, y: 30), CGPoint(x: 12, y: 30)], cherry)
            for i in 0..<5 {
                c.fill(Path(r(14 + CGFloat(i) * 14, 40, 7, 6)), with: .color(paper))
            }
            block(r(20, 56, 26, 18), Color(hex: 0xBFE6FF), line: 2.5)
            block(r(54, 56, 14, 28), gold, line: 2.5)
        }
        c.stroke(ground, with: .color(DS.Ink.line), lineWidth: 3 * k)
    }
}

// MARK: - Property Card

/// A home on the list: its drawn building, name and where, then a charge
/// gauge of its units, rented ones filled.
struct PropertyCard: View {

    let property: Property
    let action: () -> Void

    /// Up to ten segments: more units share one each.
    private var segments: (total: Int, filled: Int) {
        guard property.unitCount > 10 else { return (property.unitCount, property.occupiedCount) }
        return (10, Int((property.occupancyRate * 10).rounded()))
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    BuildingPicture(kind: property.kind)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(property.name)
                            .font(DS.Typography.brand(.title3, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("\(property.address) · \(property.neighborhood)")
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Group {
                            if property.urgentRequests > 0 {
                                InkChip(text: "\(property.urgentRequests) urgent", symbol: "flame.fill", style: .hot)
                            } else if property.isFull {
                                InkChip(text: "Full", style: .gold)
                            } else if property.vacantCount > 0 {
                                InkChip(text: "\(property.vacantCount) empty")
                            }
                        }
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
                ChargeGauge(total: segments.total, filled: segments.filled, segmentWidth: property.unitCount <= 3 ? 52 : 24)
                ViewThatFits(in: .horizontal) {
                    stats(labelled: true)
                    stats(labelled: false)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkPanel(radius: 20, lift: property.urgentRequests > 0 ? .hot : .soft)
        }
        .buttonStyle(SquishStyle(scale: 0.97))
    }

    private func stats(labelled: Bool) -> some View {
        HStack(spacing: labelled ? DS.Spacing.lg : DS.Spacing.md) {
            stat(icon: DS.Icons.unit, value: "\(property.unitCount)", label: labelled ? (property.unitCount == 1 ? "unit" : "units") : nil)
            stat(icon: DS.Icons.occupancy, value: "\(Int(property.occupancyRate * 100))%", label: labelled ? "occupied" : nil)
            stat(icon: DS.Icons.payment, value: property.monthlyRevenue.cadThousands, label: "/mo")
        }
    }

    private func stat(icon: String, value: String, label: String?) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: icon)
                .font(DS.Typography.brandFixed(11, weight: .semibold))
                .foregroundStyle(DS.Colors.brand)

            Text(value)
                .font(DS.Typography.caption.monospacedDigit())
                .foregroundStyle(DS.Colors.textPrimary)

            if let label {
                Text(label)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: - Map Preview Placeholder

/// Stylized map card: street grid, glowing pin, "Open in Maps" chip.
/// MapKit slots in here later without layout changes.
struct PropertyMapPreview: View {

    let property: Property
    var height: CGFloat = 150

    @State private var pinDropped = false

    var body: some View {
        ZStack {
            // Map base.
            LinearGradient(
                colors: [DS.Colors.surfaceSecondary, DS.Colors.surface],
                startPoint: .top,
                endPoint: .bottom
            )

            // Street grid.
            Canvas { context, size in
                var path = Path()
                let spacing: CGFloat = 26

                var x: CGFloat = 8
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x + 14, y: size.height))
                    x += spacing
                }
                var y: CGFloat = 4
                while y < size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y + 6))
                    y += spacing
                }

                context.stroke(path, with: .color(DS.Colors.brand.opacity(0.14)), lineWidth: 1)

                // "Main street" accents.
                var main = Path()
                main.move(to: CGPoint(x: 0, y: size.height * 0.62))
                main.addLine(to: CGPoint(x: size.width, y: size.height * 0.55))
                main.move(to: CGPoint(x: size.width * 0.32, y: 0))
                main.addLine(to: CGPoint(x: size.width * 0.38, y: size.height))
                context.stroke(main, with: .color(DS.Colors.brand.opacity(0.3)), lineWidth: 3)
            }

            // Pin with pulse.
            ZStack {
                Circle()
                    .fill(DS.Colors.brand.opacity(0.2))
                    .frame(width: pinDropped ? 54 : 12, height: pinDropped ? 54 : 12)
                    .opacity(pinDropped ? 0 : 1)

                Image(systemName: "mappin.circle.fill")
                    .font(DS.Typography.brandFixed(34, weight: .regular))
                    .foregroundStyle(DS.Colors.textOnBrand, DS.Colors.brand)
                    .dsShadow(DS.Shadows.glow(DS.Colors.brand, intensity: 0.5))
                    .offset(y: pinDropped ? 0 : -26)
                    .scaleEffect(pinDropped ? 1 : 0.6)
            }

            // Footer chip.
            VStack {
                Spacer()
                HStack {
                    Text(property.address)
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)

                    Spacer()

                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                            .font(DS.Typography.brandFixed(12, weight: .semibold))
                        Text("Open in Maps")
                            .font(DS.Typography.brandFixed(11.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.Colors.brand)
                }
                .padding(DS.Spacing.md)
                .background(DS.Colors.surfaceRaised)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .strokeBorder(DS.Colors.outline, lineWidth: 1)
        )
        .onAppear {
            withAnimation(DS.Motion.bouncy.delay(0.3)) {
                pinDropped = true
            }
        }
    }
}

// MARK: - Previews

#Preview("Property Card") {
    ZStack {
        DSAmbientBackground()

        VStack(spacing: DS.Spacing.lg) {
            PropertyCard(property: PropertyMockData.properties[0]) {}
            PropertyMapPreview(property: PropertyMockData.properties[0])
        }
        .padding(DS.Spacing.xl)
    }
}
