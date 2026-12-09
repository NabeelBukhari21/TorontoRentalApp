//
//  PurrpertyShared.swift
//  RentalApp (Purrperty)
//
//  Shared — Compiled into BOTH the app and the PurrpertyWidgets extension
//  (Target Membership: RentalApp + PurrpertyWidgetsExtension).
//
//  • `PortfolioSnapshot` — what the widgets show. The app writes it to
//    the shared App Group container; the widget only reads.
//  • `RepairVisitAttributes` — the Live Activity for a booked repair
//    visit. ActivityKit matches activities by this type, so the app and
//    the extension must compile the same definition.
//  • `ShowingAttributes` — the Live Activity for today's viewing.
//  • `PropertyTime` — Toronto time, for times that belong to a home
//    (viewings) rather than to the phone.
//
//  Keep this file free of app types: the extension can't see them.
//

import Foundation
import ActivityKit

// MARK: - App Group

enum PurrpertyAppGroup {
    static let identifier = "group.Seneca.Syed.RentalApp"

    /// Nil only if the App Group capability is missing from a target.
    static var defaults: UserDefaults? { UserDefaults(suiteName: identifier) }
}

// MARK: - Property Time

/// Every home Purrperty manages is in Toronto, and Ontario's rules (such as
/// the 8 a.m. to 8 p.m. showing window) are in Toronto time. A landlord
/// travelling with their phone should still see and pick a viewing at
/// "6:00 PM" meaning 6 p.m. at the home.
enum PropertyTime {
    static let zone = TimeZone(identifier: "America/Toronto") ?? .current

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = .current
        return calendar
    }

    /// True when the phone's clock reads differently from Toronto's right
    /// now, so screens can say "Toronto time".
    static var differsFromDevice: Bool {
        zone.secondsFromGMT() != TimeZone.current.secondsFromGMT()
    }

    /// `base` in Toronto time, e.g. `PropertyTime.style(.dateTime.weekday())`.
    static func style(_ base: Date.FormatStyle) -> Date.FormatStyle {
        var style = base
        style.timeZone = zone
        return style
    }

    /// "6:00 PM"
    static func time(_ date: Date) -> String {
        date.formatted(style(.dateTime.hour().minute()))
    }

    /// "6:00 PM – 6:30 PM"
    static func range(_ start: Date, _ end: Date) -> String {
        "\(time(start)) – \(time(end))"
    }
}

// MARK: - Portfolio Snapshot

/// The numbers the widgets show. Aggregates only — no tenant names — since
/// widgets appear on the Lock Screen.
struct PortfolioSnapshot: Codable, Equatable, Sendable {

    struct Visit: Codable, Equatable, Sendable, Identifiable {
        let id: String
        let title: String
        let place: String
        let date: Date
    }

    var updatedAt: Date
    var month: Date
    var rentCollected: Int
    var rentExpected: Int
    var tenantsOwing: Int
    var amountOwing: Int
    var openRequests: Int
    var urgentRequests: Int
    var unassignedRequests: Int
    /// Soonest first, at most three.
    var upcomingVisits: [Visit]
    /// The to-do counts. Optional, so older saved snapshots still load.
    var toDo: ToDo? = nil

    struct ToDo: Codable, Equatable, Sendable {
        var newLeads: Int
        var viewingsToday: Int
        var signaturesOut: Int
        var applicationsToReview: Int
        /// Missing, ended, to check, or ending within 30 days.
        var insuranceNeedingAttention: Int

        var total: Int { newLeads + viewingsToday + signaturesOut + applicationsToReview + insuranceNeedingAttention }
    }

    var collectionRate: Double {
        rentExpected == 0 ? 0 : Double(rentCollected) / Double(rentExpected)
    }

    // MARK: Storage

    private static let key = "purrperty.widget.snapshot.v1"

    static func load() -> PortfolioSnapshot? {
        guard let data = PurrpertyAppGroup.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PortfolioSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        PurrpertyAppGroup.defaults?.set(data, forKey: Self.key)
    }

    /// Removes it, so a signed-out phone's widgets show nothing private.
    static func clear() {
        PurrpertyAppGroup.defaults?.removeObject(forKey: key)
    }

    /// For the widget gallery and placeholders.
    static let sample = PortfolioSnapshot(
        updatedAt: .now,
        month: .now,
        rentCollected: 41_250,
        rentExpected: 48_600,
        tenantsOwing: 3,
        amountOwing: 7_350,
        openRequests: 12,
        urgentRequests: 2,
        unassignedRequests: 4,
        upcomingVisits: [
            Visit(id: "a", title: "Kitchen sink leaking", place: "Unit 204 · Glenholme Row",
                  date: .now.addingTimeInterval(3 * 3600)),
            Visit(id: "b", title: "No heat in bedroom", place: "Unit 12 · Beacon Place",
                  date: .now.addingTimeInterval(26 * 3600))
        ],
        toDo: ToDo(newLeads: 3, viewingsToday: 2, signaturesOut: 1, applicationsToReview: 2, insuranceNeedingAttention: 4)
    )
}

// MARK: - Repair Visit Live Activity

/// A booked repair visit, on the Lock Screen and in the Dynamic Island
/// until the job is done.
struct RepairVisitAttributes: ActivityAttributes {

    struct ContentState: Codable, Hashable, Sendable {
        enum Stage: String, Codable, Hashable, Sendable {
            case booked
            case done
        }

        var stage: Stage
        var visitTime: Date
    }

    let requestID: String
    let title: String
    /// "Unit 204 · Glenholme Row"
    let place: String
    /// Who's coming, e.g. "Beacon Electrical".
    let vendor: String?
}

// MARK: - Showing Live Activity

/// A viewing of a listing, on the Lock Screen and in the Dynamic Island
/// from a few hours before until it ends. Counts only, no visitor names:
/// it shows on the Lock Screen.
struct ShowingAttributes: ActivityAttributes {

    struct ContentState: Codable, Hashable, Sendable {
        var startsAt: Date
        var endsAt: Date
        /// Seats taken.
        var booked: Int
        /// People checked in so far.
        var arrived: Int
    }

    let slotID: String
    /// The listing, e.g. "1-bedroom in Harbourfront".
    let title: String
    /// "One-on-one" or "Group viewing".
    let kind: String
}
