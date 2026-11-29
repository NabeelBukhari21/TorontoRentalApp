//
//  HomeGlass.swift
//  RentalApp (Purrperty)
//
//  Dashboard — What the map homes share: the map with a pin on every
//  property, and the glass cards that sit over it.
//

import MapKit
import SwiftUI

// MARK: - Map

struct HomeMap: View {
    let model: HomeModel
    @Binding var selection: String?
    /// Room taken by what sits over the map, so the city fits between.
    var insets = EdgeInsets()
    /// A tap that reached the map through something laid over it: the
    /// nearest pin to it, if any, is picked.
    var tapThrough: CGPoint? = nil
    /// The whole screen's height, safe areas included.
    var screenHeight: CGFloat = 874
    /// What each pin reports, when a lens is on; homes it has nothing
    /// on fade back.
    var lens: HomeLens? = nil
    /// The homes the overview fits; all of them when empty.
    var focus: [String] = []
    /// Which pin design, while they're being compared.
    var pinStyle: DesignVariant = .now

    @State private var camera: MapCameraPosition = .camera(MapCamera(centerCoordinate: .init(latitude: 43.67, longitude: -79.39), distance: 30_000, heading: 0, pitch: 40))
    @State private var hasFit = false
    /// Zoomed out over the city: small pins, so neighbours don't pile up.
    @State private var isFar = true
    /// What the map shows, and where it is on screen: enough to find a
    /// pin under a finger. (MapReader's converter has nothing for 3D
    /// imagery.)
    @State private var shown: MKMapRect?
    @State private var frame: CGRect = .zero
    @Environment(\.feedback) private var feedback

    static let accents: [DSAccent] = [.cherry, .gold, .mint, .sky, .blush]

    private struct Pin: Identifiable {
        let property: Property
        let place: CLLocationCoordinate2D
        let accent: DSAccent
        var id: String { property.id }
    }

    var body: some View {
        // Read here: changes inside the map's content aren't observed.
        let pins = model.properties.enumerated().compactMap { i, property in
            model.places[property.id].map { Pin(property: property, place: $0, accent: Self.accents[i % Self.accents.count]) }
        }
        Map(position: $camera, interactionModes: [.pan, .zoom, .rotate, .pitch]) {
            // Over the whole city, only the biggest few get a word, so
            // neighbours' labels don't pile up; closer in, all of them do.
            let worded = lens.map { Set(model.ranked($0).prefix(isFar ? 4 : .max).map(\.id)) } ?? []
            ForEach(pins) { pin in
                let badge = worded.contains(pin.id) || selection == pin.id ? lens.flatMap { model.badge($0, for: pin.property) } : nil
                let isNoted = lens.map { model.badge($0, for: pin.property) != nil } ?? false
                Annotation(pin.property.name, coordinate: pin.place, anchor: .bottom) {
                    HomePin(property: pin.property, accent: pin.accent, isSelected: selection == pin.id,
                            isSmall: isFar && selection != pin.id && badge == nil && !isNoted,
                            badge: badge, isDimmed: lens != nil && !isNoted, style: pinStyle) {
                        feedback?.play(.select(0))
                        withAnimation(DS.Motion.smooth) { selection = selection == pin.id ? nil : pin.id }
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControls { }
        .onMapCameraChange(frequency: .onEnd) { context in
            let far = context.camera.distance > 9000
            if far != isFar { withAnimation(DS.Motion.bouncy) { isFar = far } }
            shown = context.rect
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onChange(of: tapThrough) { _, point in
            guard let point else { return }
            let nearest = pins.compactMap { pin in
                // The pin stands on its place; its middle is a little above.
                screenPoint(pin.place).map { (pin.id, hypot($0.x - point.x, $0.y - (isFar ? 20 : 32) - point.y)) }
            }
            .min { $0.1 < $1.1 }
            if let nearest, nearest.1 < 44 {
                feedback?.play(.select(0))
                withAnimation(DS.Motion.smooth) { selection = nearest.0 }
            } else if selection != nil {
                withAnimation(DS.Motion.smooth) { selection = nil }
            }
        }
        .task(id: pins.count) {
            guard pins.count > 0, !hasFit else { return }
            hasFit = true
            fitAll(animated: false)
        }
        .onChange(of: selection) { _, id in
            if let id, let place = model.places[id] {
                withAnimation(.easeInOut(duration: 1.3)) {
                    // Aim a little south, so the home sits above the cards.
                    // From the screen's middle to the clear part's, at this
                    // height and tilt about 0.0000147° a point (measured).
                    let clearMiddle = (insets.top + screenHeight - insets.bottom) / 2
                    let shift = Double(screenHeight / 2 - clearMiddle) * 0.0000147
                    camera = .camera(MapCamera(centerCoordinate: .init(latitude: place.latitude - shift, longitude: place.longitude), distance: 1100, heading: 0, pitch: 60))
                }
            } else {
                fitAll(animated: true)
            }
        }
        .onChange(of: focus) { _, _ in
            if selection == nil { fitAll(animated: true) }
        }
    }

    /// Where a place is on screen, looking straight down; the overview is.
    private func screenPoint(_ place: CLLocationCoordinate2D) -> CGPoint? {
        guard let shown, shown.width > 0, frame.width > 0 else { return nil }
        let p = MKMapPoint(place)
        // The map fills its frame, cropping the longer side of the rect.
        let scale = max(frame.width / shown.width, frame.height / shown.height)
        return CGPoint(x: frame.midX + (p.x - shown.midX) * scale, y: frame.midY + (p.y - shown.midY) * scale)
    }

    /// Every property in view, with room for the cards over the map.
    private func fitAll(animated: Bool) {
        let focused = focus.compactMap { model.places[$0] }
        let places = focused.isEmpty ? Array(model.places.values) : focused
        guard !places.isEmpty else { return }
        let lats = places.map(\.latitude), lons = places.map(\.longitude)
        let latSpan = max(0.02, lats.max()! - lats.min()!), lonSpan = max(0.02, lons.max()! - lons.min()!)
        // The homes go in the part of the screen the cards leave clear:
        // the region is as many times taller as the screen is than that gap.
        let screen = Double(screenHeight)
        let clear = max(0.18, 1 - Double(insets.top + insets.bottom) / screen)
        let height = latSpan * 1.35 / clear
        let middle = (lats.min()! + lats.max()!) / 2
        // From the screen's middle down to the gap's middle, in degrees.
        let shift = height * Double(insets.bottom - insets.top) / screen / 2
        // Likewise across, for a rail down one side.
        let side = frame.width > 0 ? Double(insets.leading - insets.trailing) / Double(frame.width) : 0
        let width = lonSpan * 1.3 / max(0.4, 1 - abs(side))
        let region = MKCoordinateRegion(
            center: .init(latitude: middle - shift, longitude: (lons.min()! + lons.max()!) / 2 - width * side / 2),
            span: .init(latitudeDelta: height, longitudeDelta: width)
        )
        withAnimation(animated ? .easeInOut(duration: 1.2) : nil) { camera = .region(region) }
    }
}

/// A home on a ring that shows how full it is, with its open repairs.
struct HomePin: View {
    let property: Property
    let accent: DSAccent
    let isSelected: Bool
    var isSmall = false
    /// What a lens says about this home.
    var badge: HomePinBadge? = nil
    var isDimmed = false
    /// Which pin design, while they're being compared (`.now` in release).
    var style: DesignVariant = .now
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                if let badge, !isSmall {
                    HStack(spacing: 4) {
                        Image(systemName: badge.symbol).font(.system(size: 11, weight: .heavy)).foregroundStyle(badge.accent.fill)
                        Text(badge.text).font(DS.Typography.brandFixed(13)).foregroundStyle(DS.Colors.textPrimary)
                    }
                    .padding(.horizontal, 9).frame(height: 26)
                    .background(Capsule().fill(DS.Colors.surfaceRaised))
                    .overlay(Capsule().strokeBorder(badge.accent.fill, lineWidth: 2))
                    .fixedSize()
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                }
                pin
            }
            .opacity(isDimmed ? 0.45 : 1)
            .saturation(isDimmed ? 0.2 : 1)
            .animation(DS.Motion.bouncy, value: badge)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var label: String {
        var parts = ["\(property.name), \(property.occupiedCount) of \(property.unitCount) rented"]
        if let badge { parts.append(badge.text) }
        return parts.joined(separator: ". ")
    }

    @ViewBuilder private var pin: some View {
        Group {
            switch style {
            case .now: ringPin
            case .one: dropPin
            case .two: tagPin
            case .three: puckPin
            }
        }
        .scaleEffect(isSelected ? 1.3 : isSmall ? 0.6 : 1, anchor: .bottom)
        .frame(width: isSmall && style != .two ? 34 : nil, height: isSmall ? 40 : nil, alignment: .bottom)
        .animation(DS.Motion.bouncy, value: isSelected)
    }

    /// Open urgent repairs, as a count on the pin's shoulder.
    @ViewBuilder private var urgentBadge: some View {
        if property.urgentRequests > 0 {
            Text(property.urgentRequests, format: .number).font(DS.Typography.brandFixed(12)).foregroundStyle(DS.Colors.textOnBrand)
                .frame(minWidth: 20, minHeight: 20).background(Circle().fill(DS.Colors.brand)).overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .offset(x: 4, y: -4)
        }
    }

    // MARK: Now: ring

    private var ringPin: some View {
        VStack(spacing: -4) {
            ZStack {
                Circle().fill(DS.Colors.surfaceRaised)
                Circle().trim(from: 0, to: property.occupancyRate)
                    .stroke(accent.fill, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(3.5)
                IconTile(symbol: property.kind.icon, accent: accent, size: 32, lifts: false)
            }
            .frame(width: 50, height: 50)
            .overlay(alignment: .topTrailing) { urgentBadge }
            Image(systemName: "triangle.fill").font(.system(size: 12)).rotationEffect(.degrees(180)).foregroundStyle(DS.Colors.surfaceRaised)
        }
        .shadow(color: .black.opacity(0.4), radius: 7, y: 5)
        .frame(width: 54, height: 64, alignment: .bottom)
    }

    // MARK: 1: Drop

    /// A glossy teardrop in the home's colour, a white rim, and how full
    /// it is as a ring round the glyph.
    private var dropPin: some View {
        let drop = PinDrop()
        return ZStack(alignment: .top) {
            drop.fill(accent.tileGradient)
            drop.fill(LinearGradient(stops: [.init(color: .white.opacity(0.35), location: 0), .init(color: .clear, location: 0.45)],
                                     startPoint: .top, endPoint: .bottom))
            drop.stroke(.white, lineWidth: 2.5)
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: 3)
                Circle().trim(from: 0, to: property.occupancyRate)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: property.kind.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            .padding(.top, 7)
        }
        .frame(width: 46, height: 58)
        .overlay(alignment: .topTrailing) { urgentBadge }
        .shadow(color: accent.tileColors[1].opacity(0.5), radius: 6, y: 4)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    // MARK: 2: Tag

    /// A white label: the home's icon and how full it is, with any urgent
    /// repairs; picked, it gives the home's name too.
    private var tagPin: some View {
        VStack(spacing: -1) {
            HStack(spacing: 6) {
                IconTile(symbol: property.kind.icon, accent: accent, size: 26, isRound: true, lifts: false)
                if !isSmall {
                    VStack(alignment: .leading, spacing: -2) {
                        if isSelected {
                            Text(property.name).font(DS.Typography.brandFixed(11, weight: .semibold))
                                .foregroundStyle(DS.Colors.textSecondary).lineLimit(1)
                        }
                        Text("\(Int((property.occupancyRate * 100).rounded()))%")
                            .font(DS.Typography.brandFixed(14))
                            .foregroundStyle(DS.Colors.textPrimary)
                    }
                    if property.urgentRequests > 0 {
                        Label("\(property.urgentRequests)", systemImage: "flame.fill")
                            .labelStyle(.titleAndIcon)
                            .font(DS.Typography.brandFixed(11))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).frame(height: 20)
                            .background(DS.Colors.dangerFill, in: Capsule())
                    }
                }
            }
            .padding(.leading, 4).padding(.trailing, isSmall ? 4 : 10)
            .frame(height: 34)
            .background(DS.Colors.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(accent.fill.opacity(isSelected ? 1 : 0), lineWidth: 2))
            // Too far out for the words: urgent repairs still show.
            .overlay(alignment: .topTrailing) { if isSmall { urgentBadge } }
            PinPointer().fill(DS.Colors.surfaceRaised).frame(width: 14, height: 8)
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
    }

    // MARK: 3: Puck

    /// A glossy orb ringed white by how full the home is, standing on a
    /// stem over its shadow on the ground.
    private var puckPin: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(.white.opacity(0.35))
                Circle().trim(from: 0, to: property.occupancyRate)
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(2)
                IconTile(symbol: property.kind.icon, accent: accent, size: 34, isRound: true, lifts: false)
            }
            .frame(width: 46, height: 46)
            .overlay(alignment: .topTrailing) { urgentBadge }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 4)
            Capsule().fill(LinearGradient(colors: [.white, .white.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                .frame(width: 3, height: 12)
            Ellipse().fill(.black.opacity(0.45)).frame(width: 16, height: 6).blur(radius: 1.5)
                .overlay(Ellipse().fill(accent.fill).frame(width: 6, height: 3))
                .offset(y: -2)
        }
        .frame(width: 50, height: 64, alignment: .bottom)
    }
}

/// A map pin's teardrop: round on top, a point at the bottom.
struct PinDrop: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + r)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)
        let reach = tip.y - center.y
        // Where the sides leave the circle, at a tangent to the tip.
        let spread = acos(min(1, r / reach))
        let start = Double.pi / 2 - spread
        let end = Double.pi / 2 + spread - 2 * .pi
        var path = Path()
        path.move(to: tip)
        let steps = 48
        for i in 0...steps {
            let angle = start + (end - start) * Double(i) / Double(steps)
            path.addLine(to: CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)))
        }
        path.closeSubpath()
        return path
    }
}

/// The little point under a label pin.
struct PinPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.midX + 2, y: rect.minY + 2))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.midX - 2, y: rect.minY + 2))
        path.closeSubpath()
        return path
    }
}

/// A word on a pin: what a lens found at that home.
struct HomePinBadge: Equatable {
    let text: String
    let symbol: String
    let accent: DSAccent
}

// MARK: - Glass

extension View {
    /// A card of the app's glass: frosted, a warm tint, a bright rim.
    func homeGlass(radius: CGFloat = 28, tint: Double = 0.72) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Frosted material, not Liquid Glass: glass turns itself dark over
        // dark parts of the satellite map, and the cards must stay light.
        return dsFrost(in: shape, tint: tint)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// The paw with Purr explaining the toe you picked.
struct PawPanel: View {
    let model: HomeModel
    @Binding var picked: PawToe
    var pawSize: CGFloat = 250
    var compact = false
    @Environment(AppRouter.self) private var router

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 4))
        layout {
            PawGauge(model: model, picked: $picked, size: pawSize)
            HStack(alignment: .center, spacing: 10) {
                PurrMascot(mood: model.mood(picked), size: compact ? 74 : 96, isInteractive: false).padding(-6)
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.detail(picked))
                        .font(DS.Typography.brand(compact ? .subheadline : .headline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                    Button("Open \(picked.name.lowercased())", systemImage: "chevron.forward") { go() }
                        .labelStyle(.titleOnly)
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.brandInk)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(compact ? 12 : 16)
        .homeGlass()
    }

    private func go() { picked.open(with: router) }
}

extension PawToe {
    /// Where this toe's number lives.
    @MainActor func open(with router: AppRouter) {
        switch self {
        case .rent, .streak: router.push(.rentCollection)
        case .homes: router.select(.properties)
        case .repairs: router.select(.maintenance)
        case .tasks: router.push(.notifications)
        }
    }
}
