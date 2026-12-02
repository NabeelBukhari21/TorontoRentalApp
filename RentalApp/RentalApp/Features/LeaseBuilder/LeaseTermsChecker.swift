//
//  LeaseTermsChecker.swift
//  RentalApp (Purrperty)
//
//  Lease Builder — Reads the additional terms a landlord adds to Ontario's
//  Standard Lease and flags the ones the law makes void, before anyone
//  signs. A void term isn't just unenforceable: putting it in front of a
//  tenant misleads them about their rights, and the Landlord and Tenant
//  Board sees it when there's a dispute.
//
//  Matching is plain keyword rules, not AI: the same text always gets the
//  same answer, it works offline, and every flag cites the section. It's a
//  helper, not legal advice, and says so in the UI.
//
//  Sources: Residential Tenancies Act, 2006 (RTA), S.O. 2006, c. 17, and
//  the Standard Lease's own Part B ("General Information").
//

import Foundation

struct LeaseTermIssue: Identifiable, Hashable, Sendable {

    enum Severity: Int, Sendable, Comparable {
        /// Void under the RTA: remove it.
        case void = 2
        /// Allowed only in a narrow form: check the wording.
        case check = 1

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let severity: Severity
    let title: String
    /// What the law says, in plain words.
    let explanation: String
    /// e.g. "RTA s. 14".
    let citation: String
    /// The words that triggered it, as typed.
    let matched: String
}

enum LeaseTermsChecker {

    private struct Rule {
        let id: String
        let severity: LeaseTermIssue.Severity
        let title: String
        let explanation: String
        let citation: String
        /// Any of these (regular expressions, case-insensitive) triggers it.
        let patterns: [String]
        /// …unless one of these is also in the same sentence.
        var unless: [String] = []
    }

    private static let rules: [Rule] = [
        Rule(id: "no-pets", severity: .void, title: "\u{201C}No pets\u{201D}",
             explanation: "A term that bans pets is void. A landlord can only act on a pet through the Board, for real damage, allergies or danger. (Condos with their own pet rules are the exception.)",
             citation: "RTA s. 14",
             patterns: [#"\bno\s+(pets?|animals?|dogs?|cats?)\b"#, #"\b(pets?|animals?|dogs?|cats?)\s+(are\s+)?(not\s+(allowed|permitted)|prohibited|forbidden|banned)\b"#,
                        #"\bnot\s+(allowed|permitted)\s+to\s+(have|keep)\s+(a\s+)?(pets?|animals?|dogs?|cats?)\b"#]),
        Rule(id: "damage-deposit", severity: .void, title: "Damage or security deposit",
             explanation: "A landlord may only take a rent deposit (up to one month's rent or one period, used for the last month) and a refundable key deposit. Damage, security, pet or cleaning deposits aren't allowed.",
             citation: "RTA ss. 105–106, 134",
             patterns: [#"\b(damage|security|pet|cleaning|move[-\s]?out)\s+deposit\b"#, #"\bdeposit\b.{0,40}\b(damage|damages|cleaning|repairs?)\b"#],
             unless: [#"\bkey\s+deposit\b"#]),
        Rule(id: "late-fee", severity: .void, title: "Late fees or penalties",
             explanation: "Ontario landlords can't charge late fees or penalties for late rent. The only allowed extra charge is for a bounced payment: the bank's fee plus up to $20.",
             citation: "RTA s. 134; O. Reg. 516/06 s. 17",
             patterns: [#"\blate\s+(fee|fees|charge|charges|penalty|penalties|payment\s+fee)\b"#, #"\b(penalty|fine|interest)\b.{0,40}\blate\b"#, #"\blate\b.{0,40}\b(penalty|fine|interest)\b"#]),
        Rule(id: "post-dated-cheques", severity: .void, title: "Required post-dated cheques or automatic payments",
             explanation: "A landlord can't require post-dated cheques or automatic withdrawals. The tenant may choose them, but the lease can't make them a condition.",
             citation: "RTA s. 108",
             patterns: [#"\bpost[-\s]?dated\s+cheques?\b"#, #"\b(must|shall|required|requires|agree\s+to)\b.{0,60}\b(automatic|pre[-\s]?authori[sz]ed)\s+(debit|withdrawal|payment)s?\b"#],
             unless: [#"\b(may|optional|choose|choice|if\s+the\s+tenant\s+wishes)\b"#]),
        Rule(id: "entry-without-notice", severity: .void, title: "Entry without notice",
             explanation: "Except in emergencies or by invitation, the landlord must give 24 hours' written notice and enter between 8 a.m. and 8 p.m. A term allowing entry any time is void.",
             citation: "RTA ss. 26–27",
             patterns: [#"\benter\b.{0,50}\b(any\s*time|at\s+any\s+time|without\s+(prior\s+)?notice|without\s+warning)\b"#, #"\b(any\s*time|without\s+notice)\b.{0,40}\benter\b"#]),
        Rule(id: "tenant-pays-repairs", severity: .void, title: "Tenant pays for all repairs",
             explanation: "The landlord must keep the unit in good repair, even if the tenant knew about a problem. A tenant only pays for damage they or their guests cause, wilfully or by negligence.",
             citation: "RTA ss. 20, 34",
             patterns: [#"\btenant\b.{0,40}\b(responsible|pay|liable)\b.{0,30}\b(all|any)\s+(repairs?|maintenance)\b"#, #"\b(all|any)\s+(repairs?|maintenance)\b.{0,40}\b(tenant'?s?\s+(expense|cost|responsibility))\b"#],
             unless: [#"\b(damage|damaged)\s+(caused|done)\s+by\b"#, #"\bnegligen"#]),
        Rule(id: "no-guests", severity: .void, title: "Limits on guests",
             explanation: "A landlord can't stop a tenant having guests, charge for them, or limit overnight stays. (Guests who move in can matter for occupancy limits, which is a different thing.)",
             citation: "RTA s. 10",
             patterns: [#"\bno\s+(overnight\s+)?guests?\b"#, #"\bguests?\b.{0,40}\b(not\s+(allowed|permitted)|prohibited|limited\s+to|maximum|max\.?)\b"#, #"\b(fee|charge)\b.{0,30}\bguests?\b"#]),
        Rule(id: "automatic-end", severity: .void, title: "Tenancy ends automatically",
             explanation: "When a fixed term ends the tenancy carries on month to month. The tenant doesn't have to leave, and a term saying the tenancy simply ends, or that they must sign a new lease, is void.",
             citation: "RTA ss. 37, 38",
             patterns: [#"\b(tenancy|lease)\b.{0,30}\b(automatically\s+)?(ends?|terminates?|expires?)\b.{0,40}\b(must|shall)\s+(vacate|move\s+out|leave)\b"#,
                        #"\b(must|shall)\s+(vacate|move\s+out|leave)\b.{0,40}\b(end|expiry|expiration)\s+of\s+the\s+(lease|term)\b"#,
                        #"\b(end|expiry|expiration)\s+of\s+the\s+(lease|term)\b.{0,40}\b(must|shall)\s+(vacate|move\s+out|leave)\b"#]),
        Rule(id: "rent-increase", severity: .void, title: "Rent increases outside the rules",
             explanation: "Rent can go up only once every 12 months, with 90 days' written notice (Form N1), and for most units only by the provincial guideline. A term setting other increases is void.",
             citation: "RTA ss. 116, 119, 120",
             patterns: [#"\brent\b.{0,40}\b(increase|increases|go\s+up|rise)\b.{0,40}\b(every|each)\s+(month|6\s+months|six\s+months|quarter)\b"#,
                        #"\brent\b.{0,40}\bincrease\b.{0,40}\b(at\s+any\s+time|without\s+notice|at\s+the\s+landlord'?s\s+discretion)\b"#]),
        Rule(id: "nsf-fee", severity: .check, title: "Bounced-payment (NSF) charge",
             explanation: "Allowed only as the bank's actual charge plus up to $20 administration. Check the amount.",
             citation: "O. Reg. 516/06 s. 17",
             patterns: [#"\b(nsf|n\.s\.f\.|bounced|returned|dishonou?red)\b"#]),
        Rule(id: "key-deposit", severity: .check, title: "Key deposit",
             explanation: "Allowed if it's refundable and no more than the cost of replacing the keys, fobs or cards.",
             citation: "RTA s. 134; O. Reg. 516/06 s. 17",
             patterns: [#"\b(key|fob|card|remote)\s+deposit\b"#]),
        Rule(id: "waive-rights", severity: .void, title: "Giving up rights under the Act",
             explanation: "A tenant can't sign away rights the Residential Tenancies Act gives them. The Act applies despite any agreement to the contrary.",
             citation: "RTA s. 3",
             patterns: [#"\b(waives?|gives?\s+up|forfeits?|surrenders?)\b.{0,40}\b(rights?|protections?)\b"#]),
        Rule(id: "no-smoking-cannabis", severity: .check, title: "Smoking rules",
             explanation: "Smoking and cannabis rules are allowed, and belong in section 10 of the lease. A term that bans smoking is fine; one that allows eviction for any single breach isn't how the process works.",
             citation: "Standard Lease s. 10",
             patterns: [#"\b(evict|eviction|terminate)\b.{0,60}\b(smok|cannabis|vap)"#, #"\b(smok|cannabis|vap)\w*\b.{0,60}\b(evict|eviction|terminate)\b"#]),
    ]

    /// Every issue in the terms, worst first. Each rule fires once, on its
    /// first match.
    static func check(_ terms: String) -> [LeaseTermIssue] {
        let sentences = terms
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet(charactersIn: ".;\n!?"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var issues: [LeaseTermIssue] = []
        for rule in rules {
            for sentence in sentences {
                guard let range = firstMatch(of: rule.patterns, in: sentence) else { continue }
                if rule.unless.contains(where: { sentence.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) {
                    continue
                }
                issues.append(LeaseTermIssue(
                    id: rule.id, severity: rule.severity, title: rule.title,
                    explanation: rule.explanation, citation: rule.citation,
                    matched: String(sentence[range])
                ))
                break
            }
        }
        return issues.sorted { $0.severity > $1.severity }
    }

    private static func firstMatch(of patterns: [String], in text: String) -> Range<String.Index>? {
        for pattern in patterns {
            if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) { return range }
        }
        return nil
    }
}
