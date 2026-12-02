//
//  Leads.swift
//  RentalApp (Purrperty)
//
//  Domain — Someone who asked about a listing, with their pre-screen
//  answers. Table: supabase/migrations/20261206000100_leads.sql.
//

import Foundation

extension Domain {

    struct Lead: Record, OrganizationScoped, SoftDeletable {

        typealias Subject = Lead
        static let tableName = "leads"

        let id: Identifier<Lead>
        let organizationID: Identifier<Organization>
        var listingID: Identifier<Listing>?
        var source: Source
        var status: Status
        var name: String
        var email: String?
        var phone: String?
        var message: String?
        var moveInOn: Date?
        var occupants: Int?
        var hasPets: Bool?
        var petsDetail: String?
        var smokes: Bool?
        var incomeRange: IncomeRange?
        var consentAt: Date?
        var statusNote: String?
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        enum Source: String, FallbackDecodable, CaseIterable {
            case listingPage = "listing_page", phone, sms, feed, manual, unknown

            var title: String {
                switch self {
                case .listingPage: "Listing page"
                case .phone: "Phone call"
                case .sms: "Text"
                case .feed: "Rental site"
                case .manual: "Added by you"
                case .unknown: "Unknown"
                }
            }
            var symbol: String {
                switch self {
                case .listingPage: "globe"
                case .phone: "phone.fill"
                case .sms: "message.fill"
                case .feed: "dot.radiowaves.left.and.right"
                case .manual, .unknown: "person.fill.badge.plus"
                }
            }
        }

        enum Status: String, FallbackDecodable, CaseIterable, Identifiable {
            case new, contacted, showing, applied
            case notAFit = "not_a_fit"
            case closed, unknown

            var id: String { rawValue }
            static let pickable: [Status] = [.new, .contacted, .showing, .applied, .notAFit, .closed]
            var title: String {
                switch self {
                case .new: "New"
                case .contacted: "Contacted"
                case .showing: "Showing booked"
                case .applied: "Applied"
                case .notAFit: "Not a fit"
                case .closed: "Closed"
                case .unknown: "Unknown"
                }
            }
        }

        enum IncomeRange: String, FallbackDecodable, CaseIterable {
            case under3k = "under_3k"
            case from3kTo5k = "3k_5k"
            case from5kTo8k = "5k_8k"
            case over8k = "over_8k"
            case preferNot = "prefer_not"
            case unknown

            var title: String {
                switch self {
                case .under3k: "Under $3,000 a month"
                case .from3kTo5k: "$3,000 to $5,000 a month"
                case .from5kTo8k: "$5,000 to $8,000 a month"
                case .over8k: "Over $8,000 a month"
                case .preferNot: "Preferred not to say"
                case .unknown: "Not given"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, source, status, name, email, phone, message, occupants, smokes
            case organizationID = "organization_id"
            case listingID = "listing_id"
            case moveInOn = "move_in_on"
            case hasPets = "has_pets"
            case petsDetail = "pets_detail"
            case incomeRange = "income_range"
            case consentAt = "consent_at"
            case statusNote = "status_note"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }
}

// MARK: - Fit

/// How a lead's answers sit next to what the landlord said the listing
/// needs. Facts side by side, never a score or a ranking.
struct LeadFit: Hashable, Sendable {
    enum Mark: Hashable, Sendable { case fits, differs, unknown }

    struct Line: Hashable, Sendable, Identifiable {
        let id: String
        let question: String
        let answer: String
        let mark: Mark
        let note: String?
    }

    let lines: [Line]

    init(lead: Domain.Lead, listing: Domain.Listing?) {
        var lines: [Line] = []
        let date = { (d: Date) in d.formatted(date: .abbreviated, time: .omitted) }

        if let moveIn = lead.moveInOn {
            let mark: Mark = listing?.needsMoveInBy.map { moveIn <= $0 ? .fits : .differs } ?? .unknown
            lines.append(Line(id: "move", question: "Move-in", answer: date(moveIn), mark: mark,
                              note: listing?.needsMoveInBy.map { "You need someone by \(date($0))" }))
        } else {
            lines.append(Line(id: "move", question: "Move-in", answer: "Not given", mark: .unknown, note: nil))
        }
        if let count = lead.occupants {
            let mark: Mark = listing?.maxOccupants.map { count <= $0 ? .fits : .differs } ?? .unknown
            lines.append(Line(id: "people", question: "People", answer: "\(count)", mark: mark,
                              note: listing?.maxOccupants.map { "Occupancy limit for the unit: \($0)" }))
        }
        if let smokes = lead.smokes {
            let mark: Mark = listing?.allowsSmoking.map { $0 || !smokes ? .fits : .differs } ?? .unknown
            lines.append(Line(id: "smoke", question: "Smoking", answer: smokes ? "Yes" : "No", mark: mark, note: nil))
        }
        if let pets = lead.hasPets {
            lines.append(Line(id: "pets", question: "Pets", answer: pets ? (lead.petsDetail ?? "Yes") : "No", mark: .unknown,
                              note: pets ? "A \u{201C}no pets\u{201D} lease term is void in Ontario (RTA s. 14)." : nil))
        }
        if let income = lead.incomeRange, income != .unknown {
            lines.append(Line(id: "income", question: "Household income", answer: income.title, mark: .unknown,
                              note: "Use with credit, rental history and references, never on its own (O. Reg. 290/98)."))
        }
        self.lines = lines
    }
}
