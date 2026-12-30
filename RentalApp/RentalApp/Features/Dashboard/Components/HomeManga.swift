//
//  HomeManga.swift
//  RentalApp (Purrperty)
//
//  Dashboard — Home drawn as a manga: the month's rent as a hero card, the
//  day as a four-panel strip from your own numbers, quick actions as ink
//  panels, and Toronto as a framed map panel you open to explore.
//

import MapKit
import SwiftUI

// MARK: - Rent card

/// The month's rent: collected, how many paid, an HP bar of the share in,
/// and a "Paid in full" seal once every rent is in.
struct HomeRentCard: View {
    let model: HomeModel
    let onOpen: () -> Void

    private var roll: RentRoll { model.roll }
    private var paidCount: Int { roll.rows.count { $0.amountPaid >= $0.amountDue } }
    private var isAllIn: Bool { !roll.rows.isEmpty && paidCount == roll.rows.count }

    var body: some View {
        Button(action: onOpen) {
            InkBannerCard(title: "Rent · \(roll.month.formatted(.dateTime.month(.wide)))") {
                Text("\(paidCount) / \(roll.rows.count) in")
            } content: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Collected")
                                .font(DS.Typography.brand(.footnote, weight: .semibold))
                                .foregroundStyle(DS.Colors.textSecondary)
                            PowerCounter(amount: roll.collected, format: model.dollars)
                        }
                        Spacer(minLength: 0)
                        if isAllIn { PaidSeal() }
                    }
                    HPGauge(value: roll.collectionRate)
                        .padding(.trailing, 4)
                    Text(model.rentLine)
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .buttonStyle(SquishStyle(scale: 0.98))
        .accessibilityHint("Opens Rent")
    }
}

/// A red double-ringed hanko seal: "Paid in full".
struct PaidSeal: View {
    var size: CGFloat = 80
    /// Off screen (ImageRenderer) the accent colour isn't the app's, so a
    /// render passes the asset colour in.
    var ink: Color = DS.Colors.brand

    var body: some View {
        ZStack {
            Circle().strokeBorder(ink, lineWidth: size * 0.045)
            Circle().strokeBorder(ink, lineWidth: size * 0.03).padding(size * 0.09)
            VStack(spacing: -2) {
                Text("PAID").font(DS.Typography.brandFixed(size * 0.25, weight: .bold))
                Text("IN FULL").font(DS.Typography.brandFixed(size * 0.14, weight: .bold)).kerning(1)
            }
            .foregroundStyle(ink)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-12))
        .accessibilityElement()
        .accessibilityLabel("Paid in full")
    }
}

// MARK: - Daily strip

/// The day as a four-panel manga page, from your own numbers: rent, the
/// worst repairs, who owes, and where Purr would start.
struct HomeStrip: View {
    let model: HomeModel
    @Environment(AppRouter.self) private var router

    private var rate: Double { model.roll.collectionRate }
    private var isAllIn: Bool { !model.roll.rows.isEmpty && model.roll.outstanding == 0 }
    private var worst: Property? { model.urgentHomes.first }
    private var owing: Int { model.roll.owingCount }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TODAY'S STRIP")
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .kerning(1)
                .foregroundStyle(DS.Colors.textSecondary)
            GeometryReader { proxy in
                page(proxy.size)
            }
            .frame(height: 330)
            .accessibilityElement(children: .combine)
        }
    }

    private func page(_ size: CGSize) -> some View {
        let w = size.width, h = size.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x / 354 * w, y: y / 330 * h) }
        let p1 = StripPanel(points: [at(0, 0), at(354, 0), at(354, 92), at(0, 118)])
        let p2 = StripPanel(points: [at(0, 128), at(190, 124), at(160, 234), at(0, 238)])
        let p3 = StripPanel(points: [at(200, 124), at(354, 102), at(354, 234), at(170, 234)])
        let p4 = StripPanel(points: [at(0, 248), at(354, 244), at(354, 330), at(0, 330)])

        return ZStack(alignment: .topLeading) {
            // Shadows, then panels.
            ForEach(Array([p1, p2, p3, p4].enumerated()), id: \.offset) { _, p in
                p.fill(DS.Ink.shade).offset(x: 5, y: 6)
            }
            p1.fill(DS.Ink.paper)
            p2.fill(DS.Colors.surfaceRaised)
            FocusLines(color: DS.Ink.line.opacity(0.28), center: UnitPoint(x: 80 / 354, y: 180 / 330), count: 40)
                .clipShape(p2)
            Screentone().clipShape(p3)
            p4.fill(DS.Colors.brand)
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(Color.white.opacity(0.55))
                    .frame(width: [70, 58, 82, 44][i] / 354 * w, height: 2.5)
                    .position(x: CGFloat([55, 41, 69, 38][i]) / 354 * w, y: CGFloat([268, 284, 300, 316][i]) / 330 * h)
            }
            ForEach(Array([p1, p2, p3, p4].enumerated()), id: \.offset) { _, p in
                p.stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }

            // Panel 1: rent.
            NarrationBox(text: Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .scaleEffect(0.85, anchor: .topLeading)
            Text(model.roll.rows.isEmpty ? "No rent\ndue yet." : isAllIn ? "Rent's\nall in!" : "\(Int((rate * 100).rounded()))% of\nrent in.")
                .font(DS.Typography.brandFixed(28, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineSpacing(-4)
                .position(x: 0.22 * w, y: 0.19 * h)
            if isAllIn {
                SFXText(text: "YAY!", size: 22, tilt: -10).position(x: 0.5 * w, y: 0.09 * h)
            }
            if model.properties.isEmpty {
                // Purr has the big stage to himself above.
                SFXText(text: "SOON!", size: 40, tilt: -10).position(x: 0.74 * w, y: 0.16 * h)
            } else {
                PurrMascot(mood: isAllIn ? .celebrate : .rentDue, size: 140, isInteractive: false)
                    .position(x: 0.83 * w, y: 0.05 * h)
                    .allowsHitTesting(false)
            }

            // Panel 2: the worst repairs.
            ZStack {
                ShoutShape(spikes: 12).fill(worst == nil ? DS.Colors.accentMint : DS.Colors.brand)
                ShoutShape(spikes: 12).stroke(DS.Ink.line, lineWidth: 3)
                if let worst {
                    SFXText(text: "\(worst.urgentRequests)", size: 34, fill: .white, tilt: 0)
                } else {
                    Image(systemName: "checkmark").font(.system(size: 30, weight: .black)).foregroundStyle(DS.Ink.line)
                }
            }
            .frame(width: 0.23 * w, height: 0.24 * h)
            .position(x: 80 / 354 * w, y: 172 / 330 * h)
            Text(worst.map { "urgent at \($0.name)" } ?? "nothing urgent")
                .font(DS.Typography.brandFixed(12, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(DS.Colors.surfaceRaised)
                .overlay(Rectangle().strokeBorder(DS.Ink.line, lineWidth: 2))
                .frame(maxWidth: 150 / 354 * w)
                .position(x: 78 / 354 * w, y: 220 / 330 * h)

            // Panel 3: who owes.
            VStack(alignment: .leading, spacing: 2) {
                Text(owing == 0 ? "Nobody owes" : "\(owing) still owe")
                    .font(DS.Typography.brandFixed(13, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(DS.Colors.surfaceRaised))
                    .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 2))
                Text(owing == 0 ? "a thing!" : model.dollars(model.roll.outstanding + model.roll.arrears))
                    .font(DS.Typography.brandFixed(24, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            .position(x: 245 / 354 * w, y: 168 / 330 * h)
            if owing > 0 {
                EmotionMarkView(mark: .sweat, size: 22).position(x: 335 / 354 * w, y: 150 / 330 * h)
            }

            // Panel 4: where to start.
            Button(action: start) {
                HStack(spacing: 10) {
                    Text(startLine)
                        .font(DS.Typography.brandFixed(19, weight: .bold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if worst != nil || owing > 0 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 18, weight: .black))
                            .foregroundStyle(DS.Ink.line)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(DS.Ink.paper))
                            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 3))
                    }
                }
                .padding(.leading, 0.34 * w)
                .padding(.trailing, 14)
                .frame(width: w, height: 0.25 * h)
                .contentShape(p4)
            }
            .buttonStyle(SquishStyle(scale: 0.97))
            .position(x: w / 2, y: 289 / 330 * h)
        }
        .frame(width: w, height: h)
    }

    private var startLine: String {
        if let worst { return "I'd start with \(worst.name)" }
        if owing > 0 { return "I'd chase the rent first" }
        return "Nothing to chase. Enjoy it!"
    }

    private func start() {
        if let worst { router.push(.propertyDetail(propertyID: worst.id)) }
        else if owing > 0 { router.push(.rentCollection) }
    }
}

/// A comic panel: any four-cornered shape.
struct StripPanel: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

// MARK: - Map panel

/// Toronto, framed: a pin per home, red where something needs you. Open
/// it to explore the city full screen.
struct HomeMapPanel: View {
    let model: HomeModel
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(initialPosition: .region(MKCoordinateRegion(center: .init(latitude: 43.68, longitude: -79.39), latitudinalMeters: 26000, longitudinalMeters: 26000)),
                interactionModes: []) {
                ForEach(model.properties) { property in
                    if let place = model.places[property.id] {
                        Annotation(property.name, coordinate: place) {
                            PinDrop()
                                .fill(property.urgentRequests > 0 ? DS.Colors.brand : property.isFull ? DS.Ink.gold : DS.Ink.paper)
                                .overlay(PinDrop().stroke(DS.Ink.line, lineWidth: 2.5))
                                .frame(width: 20, height: 26)
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2.5))
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your Toronto")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                    Text("\(model.properties.count) homes · red pins need you")
                        .font(DS.Typography.brand(.footnote))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                Button(action: onOpen) {
                    Label("Open map", systemImage: "map.fill")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(DS.Colors.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 3))
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.line).offset(x: 3, y: 4))
                }
                .buttonStyle(SquishStyle(scale: 0.94))
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .inkPanel(radius: 20)
    }
}
