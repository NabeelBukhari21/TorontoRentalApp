//
//  VendorJobDetailView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — One job: what's wrong, where, how to get in, what's
//  been said, and the next step. The main action changes with the job:
//  Accept → Book Visit → Mark Done.
//

import SwiftUI

struct VendorJobDetailView: View {

    let jobID: String
    let viewModel: VendorPortalViewModel

    @State private var sheet: Sheet?
    @State private var isDeclining = false
    @State private var isAddingNote = false
    @State private var declineReason = ""
    @State private var noteText = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts
    @Environment(\.container) private var container
    @State private var quotes: RepairQuotesViewModel?

    private enum Sheet: String, Identifiable {
        case schedule, complete
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if let job = viewModel.job(id: jobID) {
                content(job)
            } else {
                // Declined: it's no longer this vendor's job.
                ContentUnavailableView {
                    PurrLabel("Job Returned", mood: .goodbye)
                } description: {
                    Text("This job is no longer assigned to you.")
                }
            }
        }
        .navigationTitle("Job")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if quotes == nil { quotes = RepairQuotesViewModel(requestID: jobID, container: container) }
            await quotes?.load()
        }
        // The job's own actions sit at the bottom; the tab bar would crowd them.
        .toolbar(.hidden, for: .tabBar)
    }

    private func content(_ job: MaintenanceTicket) -> some View {
        List {
            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(job.title)
                            .font(.title3.bold())
                        if !job.description.isEmpty {
                            Text(job.description)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PurrMascot(mood: job.status == .inProgress ? .builder : job.purrMood, size: 80)
                }
                .padding(.vertical, 4)
            }
            .inkFormRows()

            Section("Details") {
                LabeledContent("Status") {
                    StatusLabel(job.status.vendorTitle, role: job.status.role)
                }
                LabeledContent("Priority", value: job.priority.title)
                LabeledContent("Trade", value: job.category.rawValue)
                LabeledContent("Sent", value: job.createdAgo)
                if job.photoCount > 0 {
                    LabeledContent("Photos", value: "\(job.photoCount)")
                }
            }
            .inkFormRows()

            if let quotes, job.status != .done {
                VendorQuoteSection(viewModel: quotes)
            }

            if let video = job.videoURL {
                Section("Video") {
                    RequestVideoView(url: video)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                .inkFormRows()
            }

            locationSection(job)
            .inkFormRows()

            if RepairVisitTrackingRows.applies(to: job) {
                Section("Visit") {
                    RepairVisitTrackingRows(ticket: job, tracker: viewModel.visitTracker)
                }
            }

            if !job.comments.isEmpty {
                Section("Updates") {
                    ForEach(job.comments) { comment in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(comment.isManager ? "Property manager" : comment.author)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(comment.time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(comment.text)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if let error = viewModel.errorMessage {
                Section {
                    Label(error, symbol: .caution)
                        .foregroundStyle(.red)
                }
            }
        }
        .inkList()
        .listStyle(.insetGrouped)
        .toolbar {
            if job.status != .done {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: AppSymbol.more.rawValue) {
                        Button("Add Note", systemImage: "text.bubble") { isAddingNote = true }
                        if job.status == .scheduled {
                            Button("Rebook Visit", systemImage: AppSymbol.calendar.rawValue) { sheet = .schedule }
                        }
                        Button("Decline Job", systemImage: "xmark.circle", role: .destructive) { isDeclining = true }
                    }
                }
            }
        }
        .primaryActionBar { actions(job) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .schedule:
                ScheduleVisitView(job: job, viewModel: viewModel)
            case .complete:
                CompleteJobView(job: job, viewModel: viewModel)
            }
        }
        .alert("Decline this job?", isPresented: $isDeclining) {
            TextField("Reason (optional)", text: $declineReason)
            Button("Decline", role: .destructive) { decline(job) }
            Button("Cancel", role: .cancel) { declineReason = "" }
        } message: {
            Text("It goes back to the property manager to send to someone else.")
        }
        .alert("Add a Note", isPresented: $isAddingNote) {
            TextField("Note", text: $noteText)
            Button("Add") { addNote(to: job) }
            Button("Cancel", role: .cancel) { noteText = "" }
        } message: {
            Text("The property manager and the tenant can see notes.")
        }
    }

    // MARK: Location

    private func locationSection(_ job: MaintenanceTicket) -> some View {
        Section {
            LabeledContent("Unit", value: job.unitName)
            LabeledContent("Property", value: job.propertyName)
            if let address = job.propertyAddress,
               let url = MapsLink.directions(to: address) {
                Link(destination: url) {
                    Label(address, systemImage: AppSymbol.address.rawValue)
                }
            }
            if let visit = job.scheduledVisit, job.status == .scheduled {
                LabeledContent("Visit") {
                    Text(visit.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()))
                }
            }
            LabeledContent("Entry", value: entryText(job))
        } header: {
            Text("Where")
        } footer: {
            if job.status != .done, job.access?.permissionToEnter != true {
                Text("The tenant hasn't agreed to entry, so they need 24 hours' written notice, and the visit has to be between 8 a.m. and 8 p.m. The property manager sends the notice when you book.")
            }
        }
    }

    private func entryText(_ job: MaintenanceTicket) -> String {
        guard let access = job.access else { return "Notice needed" }
        return access.permissionToEnter ? "Tenant allows entry · \(access.window.rawValue)" : "Notice needed"
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ job: MaintenanceTicket) -> some View {
        switch job.status {
        case .new:
            PrimaryActionButton(title: "Accept Job", isLoading: viewModel.isWorking) { accept(job) }
            Button("Decline", role: .destructive) { isDeclining = true }
                .frame(minHeight: 44)
        case .inProgress:
            PrimaryActionButton(title: "Book Visit") { sheet = .schedule }
            Button("Mark Done") { sheet = .complete }
                .frame(minHeight: 44)
        case .scheduled:
            PrimaryActionButton(title: "Mark Done") { sheet = .complete }
        case .done:
            EmptyView()
        }
    }

    private func accept(_ job: MaintenanceTicket) {
        Task {
            if await viewModel.accept(job) {
                toasts.success("Job accepted", mood: .vendorAssigned)
            }
        }
    }

    private func decline(_ job: MaintenanceTicket) {
        let reason = declineReason
        declineReason = ""
        Task {
            if await viewModel.decline(job, reason: reason) {
                toasts.success("Job sent back", mood: .goodbye)
                dismiss()
            }
        }
    }

    private func addNote(to job: MaintenanceTicket) {
        let text = noteText
        noteText = ""
        Task { _ = await viewModel.addNote(text, to: job) }
    }
}

// MARK: - Complete Job

struct CompleteJobView: View {

    let job: MaintenanceTicket
    let viewModel: VendorPortalViewModel

    @State private var notes = ""
    @State private var finalCost: Decimal?
    @Environment(\.container) private var container
    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts

    private var canSubmit: Bool {
        !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What was done", text: $notes, prompt: Text("For example, \"Replaced the cartridge and tested for leaks.\""), axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("Work Done")
                } footer: {
                    Text("The property manager and the tenant see this.")
                }
                .inkFormRows()

                Section {
                    TextField("Final cost", value: $finalCost, format: .currency(code: "CAD")).keyboardType(.decimalPad)
                } header: {
                    Text("Invoice")
                } footer: {
                    Text("Optional. What you're charging for this job, tax included. It goes into the property manager's expenses.")
                }
                .inkFormRows()

                if let error = viewModel.errorMessage {
                    Section {
                        Label(error, symbol: .caution).foregroundStyle(.red)
                    }
                }
            }
            .inkList()
            .navigationTitle("Mark Done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: AppSymbol.close.rawValue) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isWorking {
                        ProgressView()
                    } else {
                        Button("Done", systemImage: AppSymbol.done.rawValue) { complete() }
                            .disabled(!canSubmit)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func complete() {
        Task {
            if let finalCost, finalCost > 0 {
                do { try await container.lifecycle.vendorWork.submitInvoice(requestID: job.id, amount: finalCost) }
                catch { viewModel.errorMessage = (error as? AppError)?.errorDescription ?? "The final cost didn't save."; return }
            }
            if await viewModel.complete(job, notes: notes) {
                toasts.success("Job marked done", mood: .resolved)
                dismiss()
            }
        }
    }
}

// MARK: - Status Wording

extension TicketStatus {

    /// How a contractor would put it.
    var vendorTitle: String {
        switch self {
        case .new: "Waiting for you"
        case .inProgress: "Accepted"
        case .scheduled: "Visit booked"
        case .done: "Done"
        }
    }
}
