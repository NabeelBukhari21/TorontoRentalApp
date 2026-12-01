//
//  HomeGuideEditorViewModel.swift
//  RentalApp (Purrperty)
//
//  Home Guide — The landlord's side: write the guide for a building or a
//  unit, and answer what tenants asked that it didn't cover.
//

import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class HomeGuideEditorViewModel {

    let propertyID: String
    let unitID: String?

    private(set) var state: LoadState<HomeGuide> = .idle
    private(set) var questions: [Domain.HomeGuideQuestion] = []
    private(set) var placeName: String = ""
    /// The entry being written; drives the form sheet.
    var draft: HomeGuideEntryDraft?
    var errorMessage: String?

    /// The question being answered by the draft, marked added on save.
    private var answering: Domain.HomeGuideQuestion?

    private let repository: HomeGuideRepositoryProtocol
    private let properties: PropertyRepositoryProtocol

    init(propertyID: String, unitID: String?, repository: HomeGuideRepositoryProtocol, properties: PropertyRepositoryProtocol) {
        self.propertyID = propertyID
        self.unitID = unitID
        self.repository = repository
        self.properties = properties
    }

    var guide: HomeGuide? { state.value }
    var privateCount: Int { guide?.entries.filter(\.isPrivate).count ?? 0 }

    // MARK: Loading

    func load() async {
        if state.value == nil { state = .loading }
        do {
            async let guide = repository.guide(propertyID: propertyID, unitID: unitID)
            async let asked = repository.openQuestions(propertyID: propertyID)
            let (loadedGuide, loadedQuestions) = try await (guide, asked)
            state = .loaded(loadedGuide)
            // A unit's guide shows that unit's questions and the building's.
            questions = loadedQuestions.filter { unitID == nil || $0.unitID == nil || $0.unitID?.description == unitID }
            await loadPlaceName()
        } catch is CancellationError {
        } catch {
            AppLog.sync.failure("Home Guide load failed", error: error)
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    private func loadPlaceName() async {
        guard placeName.isEmpty else { return }
        if let unitID, let unit = try? await properties.unit(id: unitID) {
            placeName = "\(unit.unit.displayName) · \(unit.propertyName)"
        } else if let property = try? await properties.property(id: propertyID) {
            placeName = property.name
        }
    }

    // MARK: Writing

    func newEntry(_ template: HomeGuideTemplate? = nil) {
        answering = nil
        var draft = HomeGuideEntryDraft(propertyID: propertyID, unitID: template?.isPerUnit == true ? unitID : nil)
        if let template {
            draft.section = template.section
            draft.title = template.title
            draft.body = template.body
            draft.isPrivate = template.isPrivate
        }
        self.draft = draft
    }

    func edit(_ entry: Domain.HomeGuideEntry) {
        answering = nil
        draft = HomeGuideEntryDraft(editing: entry)
    }

    /// Opens the form to answer a tenant's question in the guide.
    func answer(_ question: Domain.HomeGuideQuestion) {
        answering = question
        var draft = HomeGuideEntryDraft(propertyID: propertyID, unitID: nil)
        draft.title = question.question.count <= 120 ? question.question : String(question.question.prefix(117)) + "…"
        self.draft = draft
    }

    /// Saves the draft. True when it worked and the form can close.
    func save(_ draft: HomeGuideEntryDraft) async -> Bool {
        do {
            _ = try await repository.save(draft)
            if let question = answering {
                try await repository.setStatus(.addedToGuide, forQuestion: question.id.description)
                answering = nil
            }
            await load()
            return true
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
            return false
        }
    }

    func delete(_ entry: Domain.HomeGuideEntry) async {
        do {
            try await repository.deleteEntry(id: entry.id.description)
            await load()
        } catch {
            errorMessage = "That didn't delete. Try again."
        }
    }

    func dismiss(_ question: Domain.HomeGuideQuestion) async {
        do {
            try await repository.setStatus(.dismissed, forQuestion: question.id.description)
            questions.removeAll { $0.id == question.id }
        } catch {
            errorMessage = "That didn't work. Try again."
        }
    }

    /// Starter entries the guide doesn't have yet.
    var missingTemplates: [HomeGuideTemplate] {
        let titles = Set(guide?.entries.map { $0.title.lowercased() } ?? [])
        let sections = Set(guide?.entries.map(\.section) ?? [])
        return HomeGuideTemplate.all.filter {
            !titles.contains($0.title.lowercased()) && ($0.isPerUnit || !sections.contains($0.section))
        }
        .filter { unitID != nil || !$0.isPerUnit }
    }
}

// MARK: - Templates

/// The basics most guides need. Bodies are written so a landlord edits a
/// word or two, never left with placeholders a tenant would see.
struct HomeGuideTemplate: Identifiable, Hashable {
    let section: Domain.HomeGuideEntry.Section
    let title: String
    let body: String
    var isPrivate = false
    /// Belongs to one unit (Wi-Fi), not the building.
    var isPerUnit = false

    var id: String { title }

    static let all: [HomeGuideTemplate] = [
        .init(section: .emergency, title: "In an emergency",
              body: "Fire, a gas smell or someone hurt: call 911 first. Then call me at "),
        .init(section: .internet, title: "Wi-Fi", body: "Network: \nPassword: ", isPrivate: true, isPerUnit: true),
        .init(section: .garbage, title: "Garbage day",
              body: "Bins go out by 7 am on . The City of Toronto's TOwaste app has your calendar."),
        .init(section: .contacts, title: "Who to call", body: "For repairs, use Report a problem in the app. Urgent: "),
        .init(section: .utilities, title: "Utilities", body: "Included in your rent: . In your name: "),
        .init(section: .rules, title: "Quiet hours", body: "11 pm to 7 am."),
        .init(section: .moveOut, title: "Moving out",
              body: "Give written notice at least 60 days before your last day, ending on the last day of a rental period (Form N9)."),
    ]
}
