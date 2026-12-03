//
//  ShowingModels.swift
//  RentalApp (Purrperty)
//
//  Showings — The new-times form and the message to the current tenant.
//  Kept free of views so the rules are easy to read and check.
//

import Foundation

// MARK: - New times

/// What the landlord fills in to open viewing times. One block of time
/// becomes one group viewing, one private viewing, or back-to-back
/// private visits ("4 visits of 15 minutes from 6 p.m.").
struct NewShowingForm: Equatable {

    enum Kind: String, CaseIterable, Identifiable {
        case oneOnOne = "One-on-one"
        case backToBack = "Back-to-back"
        case group = "Group"
        var id: String { rawValue }

        var explanation: String {
            switch self {
            case .oneOnOne: "One person or household at a time."
            case .backToBack: "The time is split into short private visits, one booking each."
            case .group: "An open house: several people book the same time."
            }
        }
    }

    var start: Date
    var minutes: Int = 30
    var kind: Kind = .oneOnOne
    /// Each private visit's length when back-to-back.
    var visitMinutes: Int = 15
    /// Seats for a group viewing.
    var capacity: Int = 6
    var visitorNote: String = ""
    var tenancyEnding = false

    static let lengths = [15, 30, 45, 60, 90, 120]
    static let visitLengths = [10, 15, 20, 30]

    init(start: Date = NewShowingForm.nextSensibleStart()) {
        self.start = start
    }

    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    /// The times this form makes.
    func slots(listingID: String) -> [NewShowingSlot] {
        let note = visitorNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let make = { (start: Date, length: Int, capacity: Int) in
            NewShowingSlot(listingID: listingID, startsAt: start, endsAt: start.addingTimeInterval(Double(length) * 60),
                           capacity: capacity, visitorNote: note.isEmpty ? nil : note, tenancyEnding: tenancyEnding)
        }
        switch kind {
        case .oneOnOne:
            return [make(start, minutes, 1)]
        case .group:
            return [make(start, minutes, capacity)]
        case .backToBack:
            let count = max(1, minutes / max(visitMinutes, 1))
            return (0..<count).map { make(start.addingTimeInterval(Double($0 * visitMinutes) * 60), visitMinutes, 1) }
        }
    }

    /// Why these times can't be saved, or nil.
    func problem(occupied: Bool, now: Date = .now) -> String? {
        if start <= now { return "Pick a time in the future." }
        if kind == .backToBack && minutes < visitMinutes * 2 {
            return "Make the time at least two visits long, or choose one-on-one."
        }
        return OntarioTenancyRules.showingProblem(start: start, end: end, occupied: occupied, tenancyEnding: tenancyEnding)
    }

    /// Tomorrow at 6 p.m. at the home, a common viewing time after work.
    static func nextSensibleStart(now: Date = .now, calendar: Calendar = PropertyTime.calendar) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }
}

// MARK: - Message to the current tenant

/// RTA s.26(3)(c): before showing an occupied home, the landlord informs
/// (or makes a reasonable effort to inform) the tenant. Purrperty drafts
/// the message; the landlord reads it, edits it if they like, and sends it
/// through Messages, which keeps the record.
enum ShowingNotice {

    static func text(tenantName: String, slots: [Domain.ShowingSlot]) -> String {
        let first = tenantName.split(separator: " ").first.map(String.init) ?? tenantName
        let lines = blocks(slots).map { "• " + when($0) }
        let plural = slots.count == 1 ? "this time" : "these times"
        return """
        Hi \(first),

        Since your tenancy is ending, we'd like to show your home to people looking to rent it next, at \(plural):

        \(lines.joined(separator: "\n"))

        Showings are only between 8 a.m. and 8 p.m. We'll keep them short and leave everything as we found it. If a time is hard for you, reply here and we'll do our best to move it.

        Thank you!
        """
    }

    /// One stretch of time the tenant should expect people.
    struct Block: Equatable {
        var start: Date
        var end: Date
        var visits: Int
        var groupSize: Int?
    }

    /// Back-to-back private visits read as one stretch ("6:00 – 7:00 PM,
    /// 4 short visits"), not four lines.
    static func blocks(_ slots: [Domain.ShowingSlot]) -> [Block] {
        var out: [Block] = []
        for slot in slots.sorted(by: { $0.startsAt < $1.startsAt }) {
            if !slot.isGroup, let last = out.last, last.groupSize == nil, last.end == slot.startsAt {
                out[out.count - 1].end = slot.endsAt
                out[out.count - 1].visits += 1
            } else {
                out.append(Block(start: slot.startsAt, end: slot.endsAt, visits: 1, groupSize: slot.isGroup ? slot.capacity : nil))
            }
        }
        return out
    }

    /// "Thu, Dec 3, 6:00 PM – 6:30 PM (one person or household)", in
    /// Toronto time: the tenant is at the home.
    static func when(_ block: Block) -> String {
        let day = block.start.formatted(PropertyTime.style(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
        let who = if let size = block.groupSize { "group, up to \(size)" }
            else if block.visits > 1 { "\(block.visits) short visits, one at a time" }
            else { "one person or household" }
        return "\(day), \(PropertyTime.range(block.start, block.end)) (\(who))"
    }
}
