//
//  ConditionReportTemplate.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — The rooms and items a report starts with, from the
//  unit's layout. A landlord can add rooms; nothing here is required.
//

import Foundation

enum ConditionReportTemplate {

    private typealias Finding = Domain.Inspection.Finding

    /// Every room every home has, then bedrooms and bathrooms by count.
    static func findings(bedrooms: Int, bathrooms: Int) -> [Domain.Inspection.Finding] {
        var rooms: [(String, [String])] = [
            ("Entry", ["Door and lock", "Walls", "Floor", "Closet", "Lights"]),
            ("Kitchen", ["Counters", "Cabinets", "Sink and taps", "Fridge", "Stove and oven", "Floor", "Walls", "Lights"]),
            ("Living room", ["Walls", "Floor", "Windows and blinds", "Lights and outlets"]),
        ]
        if bedrooms == 0 {
            rooms[2].0 = "Living and sleeping area"
        }
        for number in 0..<max(bedrooms, 0) {
            let name = bedrooms == 1 ? "Bedroom" : "Bedroom \(number + 1)"
            rooms.append((name, ["Walls", "Floor", "Closet", "Windows and blinds", "Lights and outlets"]))
        }
        for number in 0..<max(bathrooms, 1) {
            let name = bathrooms <= 1 ? "Bathroom" : "Bathroom \(number + 1)"
            rooms.append((name, ["Toilet", "Tub or shower", "Sink and taps", "Fan", "Floor", "Walls"]))
        }
        rooms.append(("Safety", ["Smoke alarm tested", "Carbon monoxide alarm tested"]))

        return rooms.flatMap { room, items in
            items.map { item in
                Finding(area: "\(room) · \(item)", room: room, item: item, severity: .ok)
            }
        }
    }

    /// A move-out report starts from the move-in report's rooms and
    /// conditions, so wear noted at move-in isn't quietly reset to "Good".
    /// Notes and photos start empty: they describe the unit now.
    static func findings(continuing baseline: [Domain.Inspection.Finding]) -> [Domain.Inspection.Finding] {
        baseline.map { Finding(area: $0.area, room: $0.room, item: $0.item, severity: $0.severity) }
    }

    /// The conditions a landlord picks from, in plain words.
    static func label(for severity: Domain.Inspection.Finding.Severity) -> String {
        switch severity {
        case .ok: "Good"
        case .minor: "Wear"
        case .major: "Damaged"
        case .hazard: "Unsafe"
        case .unknown: "Not checked"
        }
    }
}
