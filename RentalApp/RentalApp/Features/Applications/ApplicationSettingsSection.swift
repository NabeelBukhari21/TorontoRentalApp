//
//  ApplicationSettingsSection.swift
//  RentalApp (Purrperty)
//
//  Applications — In the listing editor: whether the listing page offers
//  "Apply", how many references to ask for, and up to five of the
//  landlord's own questions. A question touching a protected ground under
//  the Human Rights Code is flagged and isn't saved.
//

import SwiftUI

struct ApplicationSettingsSection: View {

    @Binding var listing: Domain.Listing
    let edited: () -> Void
    @State private var draft = ""

    private var problem: ApplicationQuestionChecker.Problem? {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : ApplicationQuestionChecker.problem(text)
    }

    var body: some View {
        Section {
            Toggle("Take applications on the listing page", isOn: Binding(
                get: { listing.takesApplications },
                set: { listing.acceptsApplications = $0; edited() }))
            Stepper(listing.referencesWanted == 0 ? "References: not asked" : "References: \(listing.referencesWanted)",
                    value: Binding(get: { listing.referencesWanted },
                                   set: { listing.wantsReferences = $0; edited() }),
                    in: 0...3)
            ForEach(listing.questions) { question in
                Text(question.text)
                    .font(DS.Typography.brand(.body, weight: .medium))
                    .swipeActions {
                        Button("Remove", role: .destructive) { remove(question) }
                    }
                    .contextMenu {
                        Button("Remove", systemImage: "trash", role: .destructive) { remove(question) }
                    }
            }
            if listing.questions.count < ApplicationQuestionChecker.maxQuestions {
                HStack {
                    TextField("Add a question, e.g. Do you need parking?", text: $draft, axis: .vertical)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || problem != nil
                                  || draft.count > ApplicationQuestionChecker.maxLength)
                }
                if let problem {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(problem.ground, systemImage: "exclamationmark.octagon.fill")
                            .font(DS.Typography.brand(.subheadline, weight: .bold))
                            .foregroundStyle(DS.Colors.danger)
                        Text(problem.explanation)
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Applications")
        } footer: {
            Text("Every applicant answers the same form: household, move-in, pets, smoking, work and total income (never where it comes from), past homes and references. Your own questions are added to it.")
        }
        .inkFormRows()
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, problem == nil, text.count <= ApplicationQuestionChecker.maxLength,
              listing.questions.count < ApplicationQuestionChecker.maxQuestions else { return }
        listing.applicationQuestions = listing.questions + [.init(id: "q" + UUID().uuidString.prefix(8).lowercased(), text: text)]
        draft = ""
        edited()
    }

    private func remove(_ question: Domain.ApplicationQuestion) {
        listing.applicationQuestions = listing.questions.filter { $0.id != question.id }
        edited()
    }
}
