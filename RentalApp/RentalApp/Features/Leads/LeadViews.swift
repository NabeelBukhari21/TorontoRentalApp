//
//  LeadViews.swift
//  RentalApp (Purrperty)
//
//  Leads — One inbox for everyone who asked about a listing: from the
//  listing page, a listing phone number, or added by hand. Each lead shows
//  their pre-screen answers next to what the listing needs: facts side by
//  side, never a score. Reply by email, text or call.
//

import SwiftUI
import Observation

// MARK: - View model

@MainActor
@Observable
final class LeadsInboxViewModel {

    let listingID: String?
    private(set) var state: LoadState<[Domain.Lead]> = .idle
    private(set) var listings: [Domain.Listing] = []
    var filter: Filter = .open
    var errorMessage: String?

    enum Filter: String, CaseIterable, Identifiable {
        case open = "Open", all = "All"
        var id: String { rawValue }
    }

    private let repository: LeadRepositoryProtocol
    private let listingRepository: ListingRepositoryProtocol
    private let applications: ApplicationRepositoryProtocol

    init(listingID: String?, container: AppContainer) {
        self.listingID = listingID
        self.repository = container.lifecycle.leads
        self.listingRepository = container.lifecycle.listings
        self.applications = container.lifecycle.applications
    }

    /// Starts their application, pre-filled from their answers, and
    /// returns the link to send them.
    func invite(_ lead: Domain.Lead) async -> SharedLink? {
        do {
            return try await applications.invite(leadID: lead.id.description).link
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "The invitation didn't go through."
            return nil
        }
    }

    var shown: [Domain.Lead] {
        let all = state.value ?? []
        return filter == .all ? all : all.filter { ![.notAFit, .closed].contains($0.status) }
    }

    var newCount: Int { (state.value ?? []).filter { $0.status == .new }.count }

    func listing(for lead: Domain.Lead) -> Domain.Listing? {
        listings.first { $0.id == lead.listingID }
    }

    func load() async {
        if state.value == nil { state = .loading }
        do {
            listings = try await listingRepository.listings()
            state = .loaded(try await repository.leads(listingID: listingID))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    func setStatus(_ status: Domain.Lead.Status, note: String? = nil, for lead: Domain.Lead) async {
        do {
            let updated = try await repository.setStatus(status, note: note, leadID: lead.id.description)
            if var all = state.value, let index = all.firstIndex(where: { $0.id == updated.id }) {
                all[index] = updated
                state = .loaded(all)
            }
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save."
        }
    }

    func add(name: String, email: String, phone: String) async -> Bool {
        do {
            let lead = try await repository.addLead(name: name, email: email, phone: phone, listingID: listingID)
            state = .loaded([lead] + (state.value ?? []))
            return true
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save."
            return false
        }
    }
}

// MARK: - Inbox

struct LeadsInboxView: View {

    @State private var viewModel: LeadsInboxViewModel
    @State private var open: Domain.Lead?
    @State private var isAdding = false
    @State private var newName = ""
    @State private var newContact = ""

    init(listingID: String?, container: AppContainer) {
        _viewModel = State(initialValue: LeadsInboxViewModel(listingID: listingID, container: container))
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
        .navigationTitle("Inquiries")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isAdding = true } label: { Image(systemName: "person.badge.plus") }
                    .accessibilityLabel("Add someone who asked")
            }
        }
        .sheet(item: $open) { lead in
            NavigationStack { LeadDetailView(lead: lead, listing: viewModel.listing(for: lead), viewModel: viewModel) }
        }
        .alert("Add someone who asked", isPresented: $isAdding) {
            TextField("Name", text: $newName)
            TextField("Email or phone", text: $newContact)
            Button("Add") {
                let contact = newContact.trimmingCharacters(in: .whitespaces)
                Task {
                    _ = await viewModel.add(name: newName, email: contact.contains("@") ? contact : "",
                                            phone: contact.contains("@") ? "" : contact)
                    newName = ""; newContact = ""
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                Picker("Show", selection: $viewModel.filter) {
                    ForEach(LeadsInboxViewModel.Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if viewModel.shown.isEmpty {
                    DSEmptyState(icon: "tray", title: "No inquiries yet",
                                 message: "When people ask about your listing, from its page or its phone number, they show up here.",
                                 mood: .inboxEmpty)
                }
                ForEach(viewModel.shown) { lead in
                    Button { open = lead } label: { LeadCard(lead: lead, listing: viewModel.listing(for: lead)) }
                        .buttonStyle(DSPressStyle(scale: 0.98))
                }
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }
}

private struct LeadCard: View {
    let lead: Domain.Lead
    let listing: Domain.Listing?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: lead.source.symbol)
                    .font(DS.Typography.brandFixed(13, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                Text(lead.name)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                Spacer(minLength: 0)
                InkChip(text: lead.status.title, style: lead.status == .new ? .hot : lead.status == .applied ? .mint : .plain)
            }
            if let message = lead.message {
                Text(message)
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Text([listing?.title, lead.createdAt.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                .font(DS.Typography.brand(.caption, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 18, lift: lead.status == .new ? .hot : .soft)
    }
}

// MARK: - Detail

struct LeadDetailView: View {
    let lead: Domain.Lead
    let listing: Domain.Listing?
    let viewModel: LeadsInboxViewModel

    @State private var status: Domain.Lead.Status
    @State private var note = ""
    @State private var invitation: SharedLink?
    @State private var isInviting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(lead: Domain.Lead, listing: Domain.Listing?, viewModel: LeadsInboxViewModel) {
        self.lead = lead
        self.listing = listing
        self.viewModel = viewModel
        _status = State(initialValue: lead.status)
        _note = State(initialValue: lead.statusNote ?? "")
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lead.name).font(DS.Typography.brand(.title2, weight: .bold))
                    Label("\(lead.source.title) · \(lead.createdAt.formatted(date: .abbreviated, time: .shortened))", systemImage: lead.source.symbol)
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                    if let message = lead.message {
                        Text(message).font(DS.Typography.brand(.body, weight: .medium)).padding(.top, 6)
                    }
                }
                HStack(spacing: DS.Spacing.sm) {
                    if let email = lead.email, let url = URL(string: "mailto:\(email)") {
                        contact("Email", "envelope.fill") { openURL(url) }
                    }
                    if let phone = lead.phone?.filter({ "+0123456789".contains($0) }) {
                        if let url = URL(string: "sms:\(phone)") { contact("Text", "message.fill") { openURL(url) } }
                        if let url = URL(string: "tel:\(phone)") { contact("Call", "phone.fill") { openURL(url) } }
                    }
                }
            }
            .inkFormRows()

            let fit = LeadFit(lead: lead, listing: listing)
            if !fit.lines.isEmpty {
                Section {
                    ForEach(fit.lines) { FitLineRow(line: $0) }
                } header: {
                    Text("Their answers")
                } footer: {
                    Text("Everyone gets the same questions. Purrperty shows answers next to what you said the home needs; it never scores or ranks people. Decide on the same terms for everyone.")
                }
                .inkFormRows()
            }

            if listing?.status == .live || listing?.status == .paused {
                Section {
                    Button(lead.status == .applied ? "Send their application link again" : "Invite to apply",
                           systemImage: "doc.text.fill") {
                        isInviting = true
                        Task {
                            invitation = await viewModel.invite(lead)
                            isInviting = false
                        }
                    }
                    .disabled(isInviting || (lead.email == nil && lead.phone == nil))
                } footer: {
                    Text("Their application opens filled in with what they've told you. Everyone gets the same form.")
                }
                .inkFormRows()
            }

            Section("Where it's at") {
                Picker("Status", selection: $status) {
                    ForEach(Domain.Lead.Status.pickable) { Text($0.title).tag($0) }
                }
                if status == .notAFit {
                    TextField("Why (kept for your records)", text: $note, axis: .vertical)
                }
            }
            .inkFormRows()
        }
        .inkList()
        .sheet(item: $invitation) { ShareLinkSheet(link: $0) }
        .navigationTitle("Inquiry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        await viewModel.setStatus(status, note: status == .notAFit ? note : nil, for: lead)
                        dismiss()
                    }
                }
                .disabled(status == lead.status && note == (lead.statusNote ?? ""))
            }
        }
    }

    private func contact(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(DS.Typography.brand(.subheadline, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(DS.Ink.line)
                .inkPanel(radius: 12, lift: .soft, line: 2, drop: CGSize(width: 2, height: 3))
        }
        .buttonStyle(.plain)
    }
}
