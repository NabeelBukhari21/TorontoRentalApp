//
//  ApplicationViews.swift
//  RentalApp (Purrperty)
//
//  Applications — Every application for one listing or all of them, and
//  one application's review: each answer next to what the home needs, each
//  person's own part, their files, and the decision. Purrperty never
//  scores, ranks or recommends; the landlord decides on the same terms for
//  everyone, and a decline always has a lawful reason the applicant sees.
//

import SwiftUI
import QuickLook

// MARK: - List

struct ApplicationsView: View {

    @State private var viewModel: ApplicationsViewModel

    init(listingID: String?, container: AppContainer) {
        _viewModel = State(initialValue: ApplicationsViewModel(listingID: listingID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded:
                content
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Applications")
        .navigationSubtitle(viewModel.listing?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                if viewModel.toReview.isEmpty && viewModel.fillingIn.isEmpty && viewModel.decided.isEmpty {
                    DSEmptyState(icon: "doc.text.magnifyingglass", title: "No applications yet",
                                 message: "People apply from the listing page, or you invite them from an inquiry. Each adult fills in their own part.",
                                 mood: .documentsEmpty)
                }
                section("To review", viewModel.toReview)
                section("Filling in", viewModel.fillingIn)
                section("Decided", viewModel.decided)
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [ApplicationDetail]) -> some View {
        if !items.isEmpty {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Ink.line)
            ForEach(items) { detail in
                NavigationLink(value: AppRoute.application(applicationID: detail.id.description)) {
                    ApplicationCard(detail: detail, listing: viewModel.listing(for: detail),
                                    showsListing: viewModel.listingID == nil)
                }
                .buttonStyle(DSPressStyle(scale: 0.98))
            }
        }
    }
}

private struct ApplicationCard: View {
    let detail: ApplicationDetail
    let listing: Domain.Listing?
    let showsListing: Bool

    private var application: Domain.Application { detail.application }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(names)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .lineLimit(1)
                Spacer(minLength: 0)
                InkChip(text: application.status.title, style: chipStyle)
            }
            Text(facts)
                .font(DS.Typography.brand(.subheadline, weight: .medium))
                .foregroundStyle(DS.Colors.textPrimary)
            if application.status == .inProgress, !detail.waitingFor.isEmpty {
                Label("Waiting for \(detail.waitingFor.map(\.name).formatted(.list(type: .and)))", systemImage: "hourglass")
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            if showsListing, let listing {
                Text(listing.title)
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 18, lift: application.status == .submitted ? .hot : .soft)
        .accessibilityElement(children: .combine)
    }

    private var names: String {
        let others = detail.people.count - 1
        let first = detail.primary?.name ?? "Applicant"
        return others > 0 ? "\(first) + \(others)" : first
    }

    private var facts: String {
        var parts: [String] = []
        if let count = application.occupants { parts.append(count == 1 ? "1 person" : "\(count) people") }
        if let moveIn = application.moveInOn { parts.append("moving \(moveIn.formatted(.dateTime.month(.abbreviated).day()))") }
        let when = application.submittedAt ?? application.createdAt
        parts.append((application.submittedAt == nil ? "started " : "sent ") + when.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }

    private var chipStyle: InkChip.Style {
        switch application.status {
        case .submitted: .hot
        case .approved: .mint
        case .inProgress: .gold
        default: .plain
        }
    }
}

// MARK: - One application

struct ApplicationDetailView: View {

    @State private var viewModel: ApplicationDetailViewModel
    @State private var isDeclining = false
    @State private var isConfirmingApprove = false
    @State private var isConfirmingOthers = false
    @State private var isConfirmingDelete = false
    @State private var isAddingTenant = false
    @State private var leaseTenant: LeaseTenant?
    @State private var screeningFor: Domain.ApplicationPerson?
    private let container: AppContainer

    /// Identifies the tenant whose lease opens next.
    private struct LeaseTenant: Identifiable { let id: String }

    init(applicationID: String, container: AppContainer) {
        self.container = container
        _viewModel = State(initialValue: ApplicationDetailViewModel(applicationID: applicationID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 5).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let detail):
                form(detail)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Application")
        .navigationSubtitle(viewModel.listing?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .quickLookPreview($viewModel.previewURL)
        .sheet(item: $viewModel.shared) { ShareLinkSheet(link: $0) }
        .sheet(isPresented: $isDeclining) {
            NavigationStack { DeclineApplicationView(viewModel: viewModel) }
        }
        .sheet(item: $screeningFor) { person in
            NavigationStack { ScreeningRequestView(person: person, viewModel: viewModel) }
        }
        // While a check is under way, look for news every few seconds.
        .task(id: viewModel.hasOpenScreening) {
            while viewModel.hasOpenScreening && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                await viewModel.loadScreenings()
            }
        }
        .sheet(isPresented: $isAddingTenant) {
            CreateTenantView(container: container, prefill: viewModel.tenantPrefill, doneTitle: "Write the lease") { id in
                leaseTenant = LeaseTenant(id: id)
            }
            .presentationDetents([.large])
        }
        .sheet(item: $leaseTenant) { tenant in
            LeaseBuilderView(tenantID: tenant.id, coTenantNames: viewModel.coTenantNames, container: container)
        }
        .confirmationDialog("Approve this application?", isPresented: $isConfirmingApprove, titleVisibility: .visible) {
            Button("Approve") { Task { _ = await viewModel.approve() } }
        } message: {
            Text("They'll see it's approved on their link. Next, you add them as a tenant and write the lease.")
        }
        .confirmationDialog("Let the others know?", isPresented: $isConfirmingOthers, titleVisibility: .visible) {
            Button("Decline \(viewModel.others.count) other\(viewModel.others.count == 1 ? "" : "s")") {
                Task { await viewModel.declineOthers() }
            }
        } message: {
            Text("Each sees \u{201C}\(Domain.Application.DeclineReason.choseAnotherApplicant.applicantText)\u{201D} on their link.")
        }
        .confirmationDialog("Delete their files?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete files", role: .destructive) { Task { await viewModel.deleteFiles() } }
        } message: {
            Text("Pay stubs and letters are deleted for good. The answers on the application stay, as the record of your decision.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    // MARK: Form

    private func form(_ detail: ApplicationDetail) -> some View {
        let application = detail.application
        return Form {
            Section { header(detail).listRowBackground(Color.clear) }

            decisionSection(detail)

            if let review = viewModel.review {
                Section {
                    ForEach(review.lines) { FitLineRow(line: $0) }
                } header: {
                    Text("Next to what you need")
                } footer: {
                    Text("Everyone answers the same questions. Purrperty puts answers next to what you said the home needs; it never scores or ranks people. Decide on the same terms for everyone.")
                }
                .inkFormRows()
            }

            if !application.answers.isEmpty {
                Section("Your questions") {
                    ForEach(application.answers, id: \.question) { answer in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(answer.question).font(DS.Typography.brand(.caption, weight: .semibold))
                                .foregroundStyle(DS.Colors.textSecondary)
                            Text(answer.answer).font(DS.Typography.brand(.body, weight: .medium))
                        }
                    }
                }
                .inkFormRows()
            }

            ForEach(detail.people) { person in
                PersonSection(person: person, documents: detail.documents(for: person),
                              canResend: application.status == .inProgress && !person.isDone,
                              open: { document in Task { await viewModel.open(document) } },
                              resend: { Task { await viewModel.resendLink(to: person) } },
                              viewModel: viewModel)
                ScreeningSection(person: person, viewModel: viewModel) { screeningFor = person }
            }

            Section {
                TextField("Only you see this", text: $viewModel.staffNote, axis: .vertical)
                    .lineLimit(2...6)
                    .onSubmit { Task { await viewModel.saveNote() } }
            } header: {
                Text("Your notes")
            } footer: {
                Text("Kept with the application, never shown to the applicant. Stick to facts you'd be happy to explain.")
            }
            .inkFormRows()
            .onDisappear { Task { await viewModel.saveNote() } }

            if application.status != .inProgress && application.status != .submitted && !detail.documents.isEmpty {
                Section {
                    Button("Delete their files", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                } footer: {
                    Text("Done deciding? Ontario privacy law asks that personal information be kept only as long as it's needed.")
                }
                .inkFormRows()
            }
        }
        .inkList()
    }

    private func header(_ detail: ApplicationDetail) -> some View {
        HStack(spacing: DS.Spacing.md) {
            PurrMascot(mood: mood(detail.application.status), size: 64)
            VStack(alignment: .leading, spacing: 4) {
                InkChip(text: detail.application.status.title, style: detail.application.status == .approved ? .mint : .plain)
                Text(detail.people.map(\.name).formatted(.list(type: .and)))
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                Text(subtitle(detail))
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
    }

    private func subtitle(_ detail: ApplicationDetail) -> String {
        let application = detail.application
        switch application.status {
        case .inProgress:
            return detail.waitingFor.isEmpty ? "Filling in" : "Waiting for \(detail.waitingFor.map(\.name).formatted(.list(type: .and)))"
        case .submitted:
            return "Sent \(application.submittedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")"
        case .approved, .declined:
            return "\(application.status.title) \(application.decidedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")"
        default:
            return application.status.title
        }
    }

    private func mood(_ status: Domain.Application.Status) -> PurrMood {
        switch status {
        case .submitted: .applicationReview
        case .approved: .celebrate
        case .inProgress: .waitlisted
        default: .documentsEmpty
        }
    }

    // MARK: Decision

    @ViewBuilder
    private func decisionSection(_ detail: ApplicationDetail) -> some View {
        let application = detail.application
        switch application.status {
        case .submitted:
            Section {
                DSButton(title: "Approve", icon: "checkmark.seal.fill", isFullWidth: true, isLoading: viewModel.isWorking) {
                    isConfirmingApprove = true
                }
                DSButton(title: "Decline", variant: .secondary, isFullWidth: true) { isDeclining = true }
            } footer: {
                Text("Everyone has sent their part. The applicant sees your decision on their link.")
            }
            .listRowBackground(Color.clear)
        case .inProgress:
            Section {
                DSButton(title: "Decline", variant: .secondary, isFullWidth: true) { isDeclining = true }
            } footer: {
                Text("You can decide once everyone on it has sent their part. Decline now only if, say, the home is gone.")
            }
            .listRowBackground(Color.clear)
        case .approved:
            Section {
                DSButton(title: "Add them as a tenant", icon: "person.badge.plus", isFullWidth: true) { isAddingTenant = true }
                if !viewModel.others.isEmpty {
                    DSButton(title: "Let the other \(viewModel.others.count) know", variant: .secondary, isFullWidth: true,
                             isLoading: viewModel.isWorking) { isConfirmingOthers = true }
                }
                DSButton(title: "Undo the approval", variant: .ghost, isFullWidth: true) { Task { _ = await viewModel.reopen() } }
            } footer: {
                Text("Next: add them as a tenant, then write the Ontario Standard Lease and send it to sign.")
            }
            .listRowBackground(Color.clear)
        case .declined:
            Section {
                LabeledContent("Reason", value: application.declineReason?.title ?? "Other")
                Text("They see: \u{201C}\(application.declineReason?.applicantText ?? "")\u{201D}")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                if let note = application.declineNote {
                    LabeledContent("Your record", value: note)
                }
                Button("Undo the decline", systemImage: "arrow.uturn.backward") { Task { _ = await viewModel.reopen() } }
                    .disabled(detail.waitingFor.count > 0)
            } header: {
                Text("Declined")
            }
            .inkFormRows()
        default:
            EmptyView()
        }
    }
}

// MARK: - One person's part

private struct PersonSection: View {
    let person: Domain.ApplicationPerson
    let documents: [Domain.ApplicationDocument]
    let canResend: Bool
    let open: (Domain.ApplicationDocument) -> Void
    let resend: () -> Void
    let viewModel: ApplicationDetailViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if let email = person.email, let url = URL(string: "mailto:\(email)") {
                Button { openURL(url) } label: { Label(email, systemImage: "envelope.fill") }
            }
            if let phone = person.phone, let url = URL(string: "tel:\(phone.filter { "+0123456789".contains($0) })") {
                Button { openURL(url) } label: { Label(phone, systemImage: "phone.fill") }
            }
            if !person.isDone {
                Label("Hasn't sent their part yet", systemImage: "hourglass")
                    .foregroundStyle(DS.Colors.textSecondary)
                if canResend {
                    Button("Send their link again", systemImage: "link") { resend() }
                }
            }
            ForEach(Array(person.employment.enumerated()), id: \.offset) { _, job in
                detailRow("Work", [job.title, job.employer].compactMap { $0 }.joined(separator: ", "),
                          [job.since.map { "Since \($0)" }, job.contact.map { "Confirm with \($0)" }])
            }
            if let income = person.monthlyIncome {
                detailRow("Income", "\(income.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) a month before tax",
                          [person.incomeNote])
            }
            ForEach(Array(person.rentalHistory.enumerated()), id: \.offset) { _, home in
                detailRow("Lived at", home.address ?? "",
                          [[home.from, home.to].compactMap { $0 }.joined(separator: " – ").nilIfEmpty,
                           home.rent.map { "Rent \($0)" },
                           [home.landlord, home.landlordContact].compactMap { $0 }.joined(separator: ", ").nilIfEmpty])
            }
            ForEach(Array(person.references.enumerated()), id: \.offset) { _, reference in
                detailRow("Reference", [reference.name, reference.relationship].compactMap { $0 }.joined(separator: ", "),
                          [reference.contact])
            }
            ForEach(documents) { document in
                VStack(alignment: .leading, spacing: 6) {
                    Button { open(document) } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(document.fileName).font(DS.Typography.brand(.subheadline, weight: .semibold))
                                Text(document.kind.title).font(DS.Typography.brand(.caption, weight: .medium))
                                    .foregroundStyle(DS.Colors.textSecondary)
                            }
                        } icon: { Image(systemName: "doc.text.fill") }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Colors.brandInk)
                    DocumentCheckRow(document: document, isChecking: viewModel.checkingDocuments.contains(document.id)) {
                        viewModel.check(document)
                    }
                }
            }
            if let consent = person.consentAt {
                Text("Agreed to share this on \(consent.formatted(date: .abbreviated, time: .shortened)).")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        } header: {
            Text("\(person.name) · \(person.role.title)")
        }
        .inkFormRows()
    }

    private func detailRow(_ title: String, _ value: String, _ extras: [String?]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(DS.Typography.brand(.caption, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
            Text(value).font(DS.Typography.brand(.body, weight: .medium))
            let more = extras.compactMap { $0 }.filter { !$0.isEmpty }
            if !more.isEmpty {
                Text(more.joined(separator: " · ")).font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Declining

struct DeclineApplicationView: View {
    let viewModel: ApplicationDetailViewModel
    @State private var reason: Domain.Application.DeclineReason = .choseAnotherApplicant
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Picker("Reason", selection: $reason) {
                    ForEach(viewModel.declineReasons) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Why")
            } footer: {
                Text("Only lawful reasons are on this list. A decline can never be about age, family, children, origin, religion, disability, where income comes from, or any other ground in the Human Rights Code.")
            }
            .inkFormRows()

            Section {
                Text("\u{201C}\(reason.applicantText)\u{201D}")
                    .font(DS.Typography.brand(.body, weight: .medium))
            } header: {
                Text("What they'll see")
            }
            .inkFormRows()

            Section {
                TextField("Optional, for your records", text: $note, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Note")
            } footer: {
                Text("Kept with the decision; the applicant doesn't see it.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Decline")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Decline") {
                    Task { if await viewModel.decline(reason, note: note) { dismiss() } }
                }
                .disabled(viewModel.isWorking || note.count > 500)
            }
        }
    }
}

// MARK: - Shared

/// One answer next to what the home needs: a tick, a flag, or nothing.
struct FitLineRow: View {
    let line: LeadFit.Line

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(line.question).font(DS.Typography.brand(.subheadline, weight: .semibold))
                Spacer()
                Text(line.answer).font(DS.Typography.brand(.subheadline, weight: .bold))
                    .multilineTextAlignment(.trailing)
                switch line.mark {
                case .fits: Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Colors.success)
                    .accessibilityLabel("Fits")
                case .differs: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(DS.Colors.accentGoldInk)
                    .accessibilityLabel("Differs")
                case .unknown: EmptyView()
                }
            }
            if let note = line.note {
                Text(note).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
