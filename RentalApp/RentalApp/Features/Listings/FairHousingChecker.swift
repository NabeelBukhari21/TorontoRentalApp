//
//  FairHousingChecker.swift
//  RentalApp (Purrperty)
//
//  Listings — Reads a listing's words for discrimination under Ontario's
//  Human Rights Code before it's published. Landlords can't refuse or
//  discourage people because of race, ancestry, place of origin, colour,
//  ethnic origin, citizenship, creed, sex, sexual orientation, gender
//  identity or expression, age, marital or family status, disability, or
//  receipt of public assistance (Code s. 2). An ad that signals a
//  preference ("perfect for a professional couple") is itself a problem.
//
//  The same rules check AI-written and typed text. Plain keyword rules:
//  the same words always get the same answer, offline. A helper, not legal
//  advice, and the UI says so.
//
//  Shared-housing exception (Code s. 21): a landlord renting a room in a
//  home where they or their family live, sharing a kitchen or bathroom,
//  may restrict by sex. The checker can't know that, so those flags are
//  "check", not "remove".
//

import Foundation

struct FairHousingIssue: Identifiable, Hashable, Sendable {
    enum Severity: Int, Sendable, Comparable {
        case check = 1
        case remove = 2
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let severity: Severity
    let ground: String
    let explanation: String
    /// A way to say it instead.
    let suggestion: String
    let matched: String
}

enum FairHousingChecker {

    private struct Rule {
        let id: String
        let severity: FairHousingIssue.Severity
        let ground: String
        let explanation: String
        let suggestion: String
        let patterns: [String]
    }

    private static let rules: [Rule] = [
        Rule(id: "family", severity: .remove, ground: "Family status",
             explanation: "You can't turn away or discourage families with children.",
             suggestion: "Describe the home (\u{201C}quiet building\u{201D}, \u{201C}2nd floor\u{201D}) instead of who should live there.",
             patterns: [#"\b(no|not\s+suitable\s+for|unsuitable\s+for)\s+(kids|children|babies|families|family)\b"#,
                        #"\badults?\s+only\b"#, #"\b(child|kid)[-\s]?free\b"#]),
        Rule(id: "age", severity: .remove, ground: "Age",
             explanation: "Age preferences are discrimination (adults 18 and older are protected; 16–17-year-olds living apart from parents can rent).",
             suggestion: "Leave age out.",
             patterns: [#"\b(mature|older|senior|young)\s+(tenants?|persons?|people|couple|professionals?|adults?)\s+(only|preferred)\b"#,
                        #"\b(mature|young)\s+(tenant|person|couple|professional)s?\b"#,
                        #"\b(ages?\s+)?\d{2}\s*(-|to)\s*\d{2}\s*(years|yrs)?\s*(old\s+)?only\b"#, #"\b(over|under)\s+\d{2}\s+only\b"#]),
        Rule(id: "assistance", severity: .remove, ground: "Receipt of public assistance",
             explanation: "Refusing people on ODSP, Ontario Works or other assistance is discrimination.",
             suggestion: "State the rent; screen everyone the same way.",
             patterns: [#"\bno\s+(odsp|ow|ontario\s+works|welfare|social\s+assistance|subsid(y|ies|ized))\b"#,
                        #"\b(odsp|ontario\s+works|welfare|social\s+assistance)\b.{0,20}\b(not\s+(accepted|considered)|need\s+not\s+apply)\b"#]),
        Rule(id: "professional", severity: .remove, ground: "Several grounds (family, age, assistance)",
             explanation: "\u{201C}Professionals only\u{201D} or \u{201C}perfect for a single professional\u{201D} signals you don't want families, students, retirees or people on assistance.",
             suggestion: "\u{201C}Close to the subway, 20 minutes to downtown\u{201D} says what the home offers without choosing who.",
             patterns: [#"\b(working\s+)?professionals?\s+(only|preferred)\b"#, #"\b(ideal|perfect|suits?|suitable|great)\s+for\s+(an?\s+)?(single\s+|young\s+)?(working\s+)?(professional|couple|single\s+(person|professional))s?\b"#,
                        #"\bmust\s+be\s+(employed|working)\b"#]),
        Rule(id: "students", severity: .check, ground: "Age, family status",
             explanation: "\u{201C}No students\u{201D} isn't a protected ground on its own, but it often works as an age filter, which is.",
             suggestion: "Screen everyone the same way.",
             patterns: [#"\bno\s+students?\b"#, #"\bstudents?\s+(need\s+not\s+apply|not\s+accepted)\b"#]),
        Rule(id: "sex", severity: .check, ground: "Sex, gender identity",
             explanation: "Allowed only for a room in a home where you or your family live and share a kitchen or bathroom (Code s. 21). Otherwise remove it.",
             suggestion: "If it's shared housing with you, say so: \u{201C}room in my home, shared kitchen\u{201D}.",
             patterns: [#"\b(female|male|women|men|woman|man|girls?|guys?|ladies)\s+only\b"#, #"\bonly\s+(female|male|women|men)\b"#]),
        Rule(id: "origin", severity: .remove, ground: "Race, origin, citizenship, language",
             explanation: "Preferences about origin, citizenship, immigration status or language are discrimination.",
             suggestion: "Leave it out.",
             patterns: [#"\b(no|not)\s+(immigrants?|newcomers?|international\s+students?|foreigners?|refugees?)\b"#,
                        #"\b(canadians?|citizens?|english\s+speakers?|caucasians?|whites?)\s+only\b"#,
                        #"\bmust\s+(speak|be\s+(a\s+)?(canadian|citizen))\b"#]),
        Rule(id: "creed", severity: .remove, ground: "Creed",
             explanation: "Religious preferences in a rental ad are discrimination.",
             suggestion: "Leave it out.",
             patterns: [#"\b(christian|muslim|jewish|hindu|sikh|catholic)s?\s+(only|preferred|home|household)\b"#]),
        Rule(id: "disability", severity: .remove, ground: "Disability",
             explanation: "Turning away people with disabilities, or with service animals, is discrimination; landlords must accommodate.",
             suggestion: "Describe access plainly instead: \u{201C}3rd floor walk-up, no elevator\u{201D}.",
             patterns: [#"\b(no|not\s+suitable\s+for)\s+(disabled|wheelchairs?|handicapped)\b"#, #"\bno\s+service\s+(animals?|dogs?)\b"#,
                        #"\bmust\s+be\s+(able[-\s]bodied|in\s+good\s+health)\b"#]),
        Rule(id: "orientation", severity: .remove, ground: "Sexual orientation, marital status",
             explanation: "Preferences about orientation or marital status are discrimination.",
             suggestion: "Leave it out.",
             patterns: [#"\b(married|straight)\s+couples?\s+(only|preferred)\b"#, #"\bno\s+(gay|lgbt\w*|same[-\s]sex)\b"#]),
        Rule(id: "income", severity: .check, ground: "Receipt of public assistance (indirectly)",
             explanation: "A rent-to-income rule used on its own can screen out people on assistance. Ontario allows income information only together with credit checks, rental history and references (O. Reg. 290/98).",
             suggestion: "\u{201C}We'll ask for references and a credit check\u{201D}.",
             patterns: [#"\b(income|earn|salary)\b.{0,30}\b(\d(\.\d)?\s*(x|times))\b"#, #"\b(\d(\.\d)?\s*(x|times))\s+(the\s+)?(monthly\s+)?rent\b"#]),
    ]

    static func check(_ text: String) -> [FairHousingIssue] {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        var issues: [FairHousingIssue] = []
        for rule in rules {
            for pattern in rule.patterns {
                if let range = normalized.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                    issues.append(FairHousingIssue(id: rule.id, severity: rule.severity, ground: rule.ground,
                                                   explanation: rule.explanation, suggestion: rule.suggestion,
                                                   matched: String(normalized[range])))
                    break
                }
            }
        }
        return issues.sorted { $0.severity > $1.severity }
    }
}
