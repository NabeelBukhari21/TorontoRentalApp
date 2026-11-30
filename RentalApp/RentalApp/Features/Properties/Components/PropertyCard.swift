//
//  PropertyCard.swift
//  RentalApp (Purrperty)
//
//  Properties — Property card with a gradient "photo" hero
//  (procedural skyline placeholder), occupancy status, and stats.
//  Also home to the shared hero image + map preview placeholders.
//

import SwiftUI
import MapKit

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

// MARK: - Map

/// The home on a real map: its ink pin on Apple Maps, the address, and a
/// button that opens it in the Maps app. Uses the home's coordinates, or
/// looks the address up when it has none.
struct PropertyMapPreview: View {

    let property: Property
    var height: CGFloat = 170

    @State private var place: CLLocationCoordinate2D?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let place {
                    Map(initialPosition: .camera(MapCamera(centerCoordinate: place, distance: 1400))) {
                        Annotation(property.name, coordinate: place, anchor: .bottom) {
                            PinDrop()
                                .fill(property.urgentRequests > 0 ? DS.Colors.brand : DS.Ink.gold)
                                .overlay(PinDrop().stroke(DS.Ink.line, lineWidth: 2.5))
                                .frame(width: 26, height: 34)
                        }
                        .annotationTitles(.hidden)
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .allowsHitTesting(false)
                } else {
                    Rectangle().fill(DS.Ink.tone.opacity(0.4))
                    ProgressView()
                }
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .accessibilityHidden(true)

            HStack(spacing: 10) {
                Text(property.address)
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button {
                    if let url = MapsLink.place(name: property.name, address: property.address, coordinate: place) { openURL(url) }
                } label: {
                    Label("Open in Maps", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .inkPanel(radius: 14, lift: .ink, fill: DS.Colors.brand, line: 2.5, drop: CGSize(width: 2, height: 3))
                }
                .buttonStyle(SquishStyle(scale: 0.94))
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .inkPanel(radius: 20)
        .task(id: property.id) { await locate() }
    }

    private func locate() async {
        if let latitude = property.latitude, let longitude = property.longitude {
            place = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            return
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = property.address
        request.region = MKCoordinateRegion(center: .init(latitude: 43.7, longitude: -79.4), latitudinalMeters: 80000, longitudinalMeters: 80000)
        place = try? await MKLocalSearch(request: request).start().mapItems.first?.location.coordinate
    }
}

/// Links that open the Maps app.
enum MapsLink {
    /// A place, pinned by its coordinates when known, else searched by address.
    static func place(name: String, address: String, coordinate: CLLocationCoordinate2D?) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        var items = [URLQueryItem(name: "q", value: coordinate == nil ? address : name)]
        if let coordinate {
            items.append(URLQueryItem(name: "ll", value: "\(coordinate.latitude),\(coordinate.longitude)"))
        }
        components?.queryItems = items
        return components?.url
    }

    /// Directions to an address.
    static func directions(to address: String) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "daddr", value: address)]
        return components?.url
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
