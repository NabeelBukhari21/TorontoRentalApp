//
//  ApplicationModels.swift
//  RentalApp (Purrperty)
//
//  Applications — The review (each answer next to what the listing needs,
//  the same for everyone, never a score) and the checker for a landlord's
//  own questions. Kept free of views so the rules are easy to read.
//

import Foundation

// MARK: - Review

/// What an application says, next to what the landlord said the home needs.
/// Facts side by side: Purrperty never adds them up, ranks people or says
/// "approve".
struct ApplicationReview: Hashable, Sendable {

    let lines: [LeadFit.Line]

    init(_ detail: ApplicationDetail, listing: Domain.Listing?) {
        let application = detail.application
        let date = { (d: Date) in d.formatted(date: .abbreviated, time: .omitted) }
        var lines: [LeadFit.Line] = []

        if let moveIn = application.moveInOn {
            let mark: LeadFit.Mark = listing?.needsMoveInBy.map { moveIn <= $0 ? .fits : .differs } ?? .unknown
            lines.append(.init(id: "move", question: "Move-in", answer: date(moveIn), mark: mark,
                               note: listing?.needsMoveInBy.map { "You need someone by \(date($0))" }))
        }
        if let count = application.occupants {
            let mark: LeadFit.Mark = listing?.maxOccupants.map { count <= $0 ? .fits : .differs } ?? .unknown
            lines.append(.init(id: "people", question: "People living there", answer: "\(count)", mark: mark,
                               note: listing?.maxOccupants.map { "Occupancy limit for the unit: \($0)" }))
        }
        if let smokes = application.smokes {
            let mark: LeadFit.Mark = listing?.allowsSmoking.map { $0 || !smokes ? .fits : .differs } ?? .unknown
            lines.append(.init(id: "smoke", question: "Smoking", answer: smokes ? "Yes" : "No", mark: mark, note: nil))
        }
        if let pets = application.hasPets {
            lines.append(.init(id: "pets", question: "Pets", answer: pets ? (application.petsDetail ?? "Yes") : "No", mark: .unknown,
                               note: pets ? "A \u{201C}no pets\u{201D} lease term is void in Ontario (RTA s. 14)." : nil))
        }
        if let income = detail.householdIncome {
            lines.append(.init(id: "income", question: "Household income", answer: "\(income.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) a month",
                               mark: .unknown,
                               note: "Use with credit, rental history and references, never on its own (O. Reg. 290/98)."))
        }
        let wanted = listing?.referencesWanted ?? 0
        let given = detail.primary?.references.count ?? 0
        lines.append(.init(id: "refs", question: "References", answer: "\(given)",
                           mark: wanted == 0 ? .unknown : (given >= wanted ? .fits : .differs),
                           note: wanted > 0 ? "You ask for \(wanted)" : nil))
        let homes = detail.people.reduce(0) { $0 + $1.rentalHistory.count }
        lines.append(.init(id: "homes", question: "Past homes listed", answer: "\(homes)", mark: .unknown,
                           note: homes == 0 ? "A first rental is common; references and work matter more then." : nil))
        lines.append(.init(id: "files", question: "Files", answer: "\(detail.documents.count)", mark: .unknown, note: nil))
        self.lines = lines
    }
}

// MARK: - The landlord's own questions

/// Flags a question that asks about a protected ground under the Human
/// Rights Code, or for something a landlord shouldn't collect. A flagged
/// question can't be saved.
enum ApplicationQuestionChecker {

    struct Problem: Hashable, Sendable {
        let ground: String
        let explanation: String
    }

    private struct Rule {
        let ground: String
        let explanation: String
        let patterns: [String]
    }

    private static let rules: [Rule] = [
        Rule(ground: "Age",
             explanation: "Asking someone's age or date of birth is discrimination on age, except to confirm they're old enough to sign a lease.",
             patterns: [#"\b(how\s+old|your\s+age|date\s+of\s+birth|birth\s*date|born\s+in|dob)\b"#]),
        Rule(ground: "Family status",
             explanation: "Questions about children, pregnancy or plans for a family are discrimination on family status.",
             patterns: [#"\b(kids?|child(ren)?|pregnan\w*|baby|babies|family\s+plans?|planning\s+(a\s+)?family)\b"#]),
        Rule(ground: "Marital status",
             explanation: "Whether someone is married, single or divorced isn't a lawful question.",
             patterns: [#"\b(married|marital|spouse|husband|wife|divorced|single\s+parent|relationship\s+status)\b"#]),
        Rule(ground: "Creed",
             explanation: "Questions about religion or beliefs are discrimination on creed.",
             patterns: [#"\b(religio\w*|church|mosque|temple|synagogue|faith|pray\w*)\b"#]),
        Rule(ground: "Race, origin, citizenship",
             explanation: "Asking where someone is from, their background, language or immigration status is discrimination.",
             patterns: [#"\b(where\s+(are\s+)?you\s+(from|born)|nationality|citizenship|citizen|immigra\w*|ethnic\w*|race|accent|first\s+language|country\s+of\s+origin|visa\s+status|permanent\s+resident)\b"#]),
        Rule(ground: "Disability",
             explanation: "Questions about health, disability or medication aren't lawful; landlords must accommodate needs instead.",
             patterns: [#"\b(disabilit\w*|disabled|medical|health|medication|mental|illness|wheelchair)\b"#]),
        Rule(ground: "Sex, orientation, gender identity",
             explanation: "Questions about sex, sexual orientation or gender identity are discrimination.",
             patterns: [#"\b(gender|sexual|orientation|gay|straight|transgender|pronouns?)\b"#]),
        Rule(ground: "Receipt of public assistance",
             explanation: "You can ask for total income, but not where it comes from: refusing someone on assistance is discrimination.",
             patterns: [#"\b(odsp|ontario\s+works|welfare|social\s+assistance|public\s+assistance|government\s+(assistance|benefits?)|disability\s+support|source\s+of\s+income|where\s+(does\s+)?your\s+(income|money)\s+come)\b"#]),
        Rule(ground: "Not needed for renting",
             explanation: "Don't ask for a Social Insurance Number or bank account numbers; a landlord doesn't need them to decide.",
             patterns: [#"\b(sin|social\s+insurance|bank\s+account\s+number|account\s+number|passport\s+number|driver'?s\s+licen[cs]e\s+number)\b"#]),
    ]

    /// The first problem with a question, or nil.
    static func problem(_ question: String) -> Problem? {
        let text = question.replacingOccurrences(of: "\u{2019}", with: "'")
        for rule in rules where rule.patterns.contains(where: { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) {
            return Problem(ground: rule.ground, explanation: rule.explanation)
        }
        // Wording an ad must not use is just as wrong in a question.
        if let issue = FairHousingChecker.check(text).first(where: { $0.severity == .remove }) {
            return Problem(ground: issue.ground, explanation: issue.explanation)
        }
        return nil
    }

    static let maxQuestions = 5
    static let maxLength = 200
}
