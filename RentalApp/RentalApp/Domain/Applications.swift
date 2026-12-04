//
//  Applications.swift
//  RentalApp (Purrperty)
//
//  Domain — Rental applications: the household's answers, each adult's
//  own part (work, income, past homes, references, consent) and their
//  files. Tables: supabase/migrations/20261208000100_applications.sql.
//
//  Only lawful questions are ever asked: nothing on the Human Rights
//  Code's protected grounds, never where income comes from, no SIN.
//

import Foundation

extension Domain {

    // MARK: - Application

    struct Application: Record, OrganizationScoped, SoftDeletable {

        typealias Subject = Application
        static let tableName = "applications"

        let id: Identifier<Application>
        let organizationID: Identifier<Organization>
        let listingID: Identifier<Listing>
        var leadID: Identifier<Lead>?
        var status: Status
        var moveInOn: Date?
        var occupants: Int?
        var hasPets: Bool?
        var petsDetail: String?
        var smokes: Bool?
        var answers: [Answer]
        var submittedAt: Date?
        var decidedAt: Date?
        var decidedBy: String?
        var declineReason: DeclineReason?
        var declineNote: String?
        var staffNote: String?
        let createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?

        /// One of the landlord's own questions, kept with its wording.
        struct Answer: Codable, Hashable, Sendable {
            var question: String
            var answer: String
        }

        enum Status: String, FallbackDecodable, CaseIterable {
            case inProgress = "in_progress"
            case submitted, approved, declined, withdrawn, unknown

            var title: String {
                switch self {
                case .inProgress: "Filling in"
                case .submitted: "To review"
                case .approved: "Approved"
                case .declined: "Declined"
                case .withdrawn: "Withdrawn"
                case .unknown: "Unknown"
                }
            }
            var isDecided: Bool { self == .approved || self == .declined }
        }

        /// Lawful reasons only. Each is shown to the applicant in plain words.
        enum DeclineReason: String, FallbackDecodable, CaseIterable, Identifiable {
            case choseAnotherApplicant = "chose_another_applicant"
            case unitNoLongerAvailable = "unit_no_longer_available"
            case moveInDate = "move_in_date"
            case occupancyLimit = "occupancy_limit"
            case smoking
            case incomplete
            case couldNotVerify = "could_not_verify"
            case references
            case rentalHistory = "rental_history"
            case screeningResult = "screening_result"
            case unknown

            var id: String { rawValue }

            /// What the landlord picks from. Screening arrives in step 10.
            static let pickable: [DeclineReason] = [
                .choseAnotherApplicant, .unitNoLongerAvailable, .moveInDate, .occupancyLimit,
                .smoking, .incomplete, .couldNotVerify, .references, .rentalHistory
            ]

            var title: String {
                switch self {
                case .choseAnotherApplicant: "Chose another applicant"
                case .unitNoLongerAvailable: "Home no longer available"
                case .moveInDate: "Move-in dates don't line up"
                case .occupancyLimit: "Over the unit's occupancy limit"
                case .smoking: "No-smoking home"
                case .incomplete: "Application incomplete"
                case .couldNotVerify: "Couldn't confirm the information"
                case .references: "References"
                case .rentalHistory: "Rental history"
                case .screeningResult: "Screening report"
                case .unknown: "Other"
                }
            }

            /// What the applicant reads on their link.
            var applicantText: String {
                switch self {
                case .choseAnotherApplicant: "The landlord chose another applicant for this home."
                case .unitNoLongerAvailable: "This home is no longer available."
                case .moveInDate: "The move-in dates didn't line up with when the home is free."
                case .occupancyLimit: "The household is larger than the unit's occupancy limit under fire and building codes."
                case .smoking: "This home is no-smoking."
                case .incomplete: "Some required parts of the application were missing."
                case .couldNotVerify: "The landlord couldn't confirm some of the information on the application."
                case .references: "The landlord couldn't get the references they needed."
                case .rentalHistory: "The landlord decided not to go ahead after checking rental history."
                case .screeningResult: "The landlord decided not to go ahead after a screening report you agreed to. You can ask the screening company for a copy and to correct anything wrong in it."
                case .unknown: "The landlord decided not to go ahead with this application."
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, status, occupants, smokes, answers
            case organizationID = "organization_id"
            case listingID = "listing_id"
            case leadID = "lead_id"
            case moveInOn = "move_in_on"
            case hasPets = "has_pets"
            case petsDetail = "pets_detail"
            case submittedAt = "submitted_at"
            case decidedAt = "decided_at"
            case decidedBy = "decided_by"
            case declineReason = "decline_reason"
            case declineNote = "decline_note"
            case staffNote = "staff_note"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case deletedAt = "deleted_at"
        }
    }

    // MARK: - Person

    /// One adult on an application, with their own part and consent.
    struct ApplicationPerson: Record, OrganizationScoped {

        typealias Subject = ApplicationPerson
        static let tableName = "application_people"

        let id: Identifier<ApplicationPerson>
        let organizationID: Identifier<Organization>
        let applicationID: Identifier<Application>
        var role: Role
        var name: String
        var email: String?
        var phone: String?
        var employment: [Job]
        /// Total before tax. Never where it comes from.
        var monthlyIncome: Decimal?
        var incomeNote: String?
        var rentalHistory: [PastHome]
        var references: [Reference]
        var consentAt: Date?
        var submittedAt: Date?
        let createdAt: Date
        var updatedAt: Date

        enum Role: String, FallbackDecodable, CaseIterable {
            case primary
            case coApplicant = "co_applicant"
            case guarantor, unknown

            var title: String {
                switch self {
                case .primary: "Applicant"
                case .coApplicant: "Co-applicant"
                case .guarantor: "Guarantor"
                case .unknown: "Applicant"
                }
            }
        }

        struct Job: Codable, Hashable, Sendable {
            var employer: String?
            var title: String?
            var since: String?
            var contact: String?
        }

        struct PastHome: Codable, Hashable, Sendable {
            var address: String?
            var from: String?
            var to: String?
            var rent: String?
            var landlord: String?
            var landlordContact: String?

            enum CodingKeys: String, CodingKey {
                case address, from, to, rent, landlord
                case landlordContact = "landlord_contact"
            }
        }

        struct Reference: Codable, Hashable, Sendable {
            var name: String?
            var relationship: String?
            var contact: String?
        }

        var isDone: Bool { submittedAt != nil }

        enum CodingKeys: String, CodingKey {
            case id, role, name, email, phone, employment, references
            case organizationID = "organization_id"
            case applicationID = "application_id"
            case monthlyIncome = "monthly_income"
            case incomeNote = "income_note"
            case rentalHistory = "rental_history"
            case consentAt = "consent_at"
            case submittedAt = "submitted_at"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }

    // MARK: - Document

    /// A file an applicant uploaded. Staff only see ones that finished.
    struct ApplicationDocument: Codable, Identifiable, Hashable, Sendable {

        static let tableName = "application_documents"
        static let bucket = "applications"

        let id: Identifier<ApplicationDocument>
        let organizationID: Identifier<Organization>
        let applicationID: Identifier<Application>
        let personID: Identifier<ApplicationPerson>
        var kind: Kind
        var fileName: String
        var contentType: String
        var sizeBytes: Int
        /// <org>/<application>/<id>.<ext> in the applications bucket.
        var path: String
        var uploadedAt: Date?
        let createdAt: Date
        // The Premium check for edits (step 10). Optional so files saved
        // before still load.
        var checkStatus: CheckStatus?
        var checkNote: String?
        var checkedAt: Date?

        /// A flag for a person to look at, never a decision.
        enum CheckStatus: String, FallbackDecodable {
            case notChecked = "not_checked"
            case checking
            case looksOK = "looks_ok"
            case possibleEdit = "possible_edit"
            case unreadable, unknown

            var title: String {
                switch self {
                case .notChecked, .unknown: "Not checked"
                case .checking: "Checking…"
                case .looksOK: "No signs of editing"
                case .possibleEdit: "Possible editing: look closely"
                case .unreadable: "Couldn't be read"
                }
            }
        }

        enum Kind: String, FallbackDecodable, CaseIterable {
            case proofOfIncome = "proof_of_income"
            case employmentLetter = "employment_letter"
            case referenceLetter = "reference_letter"
            case other, unknown

            var title: String {
                switch self {
                case .proofOfIncome: "Proof of income"
                case .employmentLetter: "Letter from work or school"
                case .referenceLetter: "Reference letter"
                case .other, .unknown: "Document"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, kind, path
            case organizationID = "organization_id"
            case applicationID = "application_id"
            case personID = "person_id"
            case fileName = "file_name"
            case contentType = "content_type"
            case sizeBytes = "size_bytes"
            case uploadedAt = "uploaded_at"
            case createdAt = "created_at"
            case checkStatus = "check_status"
            case checkNote = "check_note"
            case checkedAt = "checked_at"
        }
    }

    // MARK: - The landlord's questions

    /// One of up to five questions a listing asks every applicant.
    struct ApplicationQuestion: Codable, Hashable, Sendable, Identifiable {
        var id: String
        var text: String
    }
}

extension Domain.Listing {
    /// Shows "Apply" on the listing page. On unless the landlord turns it off.
    var takesApplications: Bool { acceptsApplications ?? true }
    var questions: [Domain.ApplicationQuestion] { applicationQuestions ?? [] }
    var referencesWanted: Int { wantsReferences ?? 2 }
}

/// An application with everyone on it and their files, for review.
struct ApplicationDetail: Identifiable, Hashable, Sendable {
    var application: Domain.Application
    var people: [Domain.ApplicationPerson]
    var documents: [Domain.ApplicationDocument]

    var id: Domain.Identifier<Domain.Application> { application.id }
    var primary: Domain.ApplicationPerson? { people.first { $0.role == .primary } ?? people.first }
    var waitingFor: [Domain.ApplicationPerson] { people.filter { !$0.isDone } }
    /// Everyone who'll live there, together.
    var householdIncome: Decimal? {
        let incomes = people.filter { $0.role != .guarantor }.compactMap(\.monthlyIncome)
        return incomes.isEmpty ? nil : incomes.reduce(0, +)
    }
    func documents(for person: Domain.ApplicationPerson) -> [Domain.ApplicationDocument] {
        documents.filter { $0.personID == person.id }
    }
}

extension Domain.ApplicationDocument {
    /// Writes the file where Quick Look can open it (it only opens local
    /// files), named as the applicant named it. Each in its own folder in
    /// temporary storage, so two files with the same name don't collide;
    /// the system clears it.
    func localCopy(of data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "applications/\(id.description)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext: String = switch contentType {
        case "application/pdf": "pdf"
        case "image/png": "png"
        case "image/heic": "heic"
        default: "jpg"
        }
        var name = fileName.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = kind.title }
        if (name as NSString).pathExtension.lowercased() != ext { name += ".\(ext)" }
        let url = folder.appending(path: name)
        try data.write(to: url, options: .completeFileProtection)
        return url
    }
}
