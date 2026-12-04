//
//  ScreeningViews.swift
//  RentalApp (Purrperty)
//
//  Applications — Screening for one person: asking for it, following it,
//  and the results next to their part of the application. Facts only:
//  Purrperty never turns a report into "approved".
//

import SwiftUI

// MARK: - In the application

struct ScreeningSection: View {
    let person: Domain.ApplicationPerson
    let viewModel: ApplicationDetailViewModel
    let ask: () -> Void

    private var requests: [Domain.ScreeningRequest] { viewModel.screenings(for: person) }

    var body: some View {
        if !requests.isEmpty || viewModel.canRequestScreening(for: person) {
            Section {
                ForEach(requests) { request in
                    status(request)
                    if request.status == .complete {
                        ForEach(request.results, id: \.check) { FitLineRow(line: Self.line($0)) }
                        Button("Read the report", systemImage: "doc.richtext") {
                            Task { await viewModel.openReport(request) }
                        }
                    }
                    if [.invited, .actionNeeded].contains(request.status) {
                        Button("Cancel this request", systemImage: "xmark.circle", role: .destructive) {
                            Task { await viewModel.cancel(request) }
                        }
                    }
                }
                if viewModel.canRequestScreening(for: person) {
                    Button(requests.isEmpty ? "Ask for screening" : "Ask again", systemImage: "checkmark.shield", action: ask)
                }
            } header: {
                Text("Screening · \(person.name)")
            } footer: {
                Text("Read the report itself before deciding. A missing or thin credit history isn't bad credit: newcomers and students often have none.")
            }
            .inkFormRows()
        }
    }

    private func status(_ request: Domain.ScreeningRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.phrase(request.checks))
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                Spacer()
                InkChip(text: request.status.title, style: request.status == .complete ? .mint : request.status.isOpen ? .gold : .plain)
            }
            Text(detail(request))
                .font(DS.Typography.brand(.caption, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ request: Domain.ScreeningRequest) -> String {
        switch request.status {
        case .invited:
            "\(request.providerName) emailed \(person.name) to consent\(request.payer == .applicant ? " and pay" : ""). Nothing is checked until they agree."
        case .actionNeeded:
            "\(request.providerName) is waiting on \(person.name) for something."
        case .inProgress:
            "\(person.name) agreed. \(request.providerName) is working on it."
        case .complete:
            "From \(request.providerName), \(request.completedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")."
        case .failed:
            request.failure ?? "It didn't go through."
        default:
            "\(request.payer == .applicant ? "They pay" : "You pay") · \(request.providerName)"
        }
    }

    /// "Credit report and tenant records": a sentence, not a title list.
    static func phrase(_ checks: [Domain.ScreeningRequest.Check]) -> String {
        checks.enumerated().map { $0.offset == 0 ? $0.element.title : $0.element.title.lowercased() }
            .formatted(.list(type: .and))
    }

    /// A result as a plain line, with what to keep in mind.
    static func line(_ result: Domain.ScreeningRequest.Result) -> LeadFit.Line {
        switch result.check {
        case .credit:
            .init(id: "credit", question: "Credit", answer: result.score.map { "Score \($0)" } ?? result.outcome.title,
                  mark: .unknown, note: result.summary ?? "Use with income, rental history and references, never on its own.")
        case .criminal:
            .init(id: "criminal", question: "Criminal record", answer: result.outcome.title, mark: .unknown,
                  note: result.outcome == .recordsFound ? "Read what it is: not every record has anything to do with renting a home." : result.summary)
        case .tenantRecords:
            .init(id: "tenant", question: "Tenant records", answer: result.outcome.title, mark: .unknown, note: result.summary)
        case .unknown:
            .init(id: "other", question: "Check", answer: result.outcome.title, mark: .unknown, note: result.summary)
        }
    }
}

// MARK: - Document check

/// The Premium check for an edited pay stub or statement: a flag to look at.
struct DocumentCheckRow: View {
    let document: Domain.ApplicationDocument
    let isChecking: Bool
    let check: () -> Void

    var body: some View {
        let status = document.checkStatus ?? .notChecked
        HStack(spacing: DS.Spacing.sm) {
            if isChecking || status == .checking {
                ProgressView().controlSize(.small)
                Text("Checking for edits…")
            } else if status == .notChecked || status == .unknown {
                Button("Check for edits", systemImage: "wand.and.stars", action: check)
                    .buttonStyle(.borderless)
                    .tint(DS.Colors.brandInk)
                InkChip(text: "Premium", style: .gold)
            } else {
                Image(systemName: status == .looksOK ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(status == .looksOK ? DS.Colors.success : DS.Colors.accentGoldInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                    if let note = document.checkNote {
                        Text(note).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
            }
        }
        .font(DS.Typography.brand(.caption, weight: .semibold))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Asking

struct ScreeningRequestView: View {
    let person: Domain.ApplicationPerson
    let viewModel: ApplicationDetailViewModel
    @State private var checks: Set<Domain.ScreeningRequest.Check> = [.credit]
    @State private var payer: Domain.ScreeningRequest.Payer = .applicant
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                ForEach(Domain.ScreeningRequest.Check.pickable) { check in
                    Toggle(isOn: Binding(get: { checks.contains(check) },
                                         set: { on in if on { checks.insert(check) } else { checks.remove(check) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.title)
                            Text(check.explanation)
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
            } header: {
                Text("Checks for \(person.name)")
            } footer: {
                Text("Ask everyone you're seriously considering for the same checks, so everyone is treated alike.")
            }
            .inkFormRows()

            Section {
                Picker("Who pays", selection: $payer) {
                    ForEach([Domain.ScreeningRequest.Payer.applicant, .landlord]) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Who pays")
            } footer: {
                Text("Certn emails \(person.email ?? "them") a link. They read what's checked, agree (Ontario requires their consent before a credit check)\(payer == .applicant ? ", and pay Certn directly" : ""). Nothing is checked until they do, and Certn gives them their own copy.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Ask for screening")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Ask") {
                    Task {
                        let ordered = Domain.ScreeningRequest.Check.pickable.filter(checks.contains)
                        if await viewModel.requestScreening(for: person, checks: ordered, payer: payer) { dismiss() }
                    }
                }
                .disabled(checks.isEmpty || viewModel.isWorking)
            }
        }
    }
}
