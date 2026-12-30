//
//  VendorJobDetailView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — One job, as a mission: Purr says what's next, a track
//  shows how far along it is, then what's wrong, where and how to get in.
//  The main action changes with the job: Accept → Book Visit → Mark Done.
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
        let step = VendorJobStep(job.status)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PurrPlayStage(mood: job.status == .inProgress ? .builder : job.purrMood,
                              mark: job.status == .new ? .exclaim : job.status == .done ? .sparkles : nil,
                              game: .tools, purrSize: 190) {
                    SayBubble { Text(guidance(job)) }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(job.title)
                        .font(DS.Typography.brand(.title2, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        InkChip(text: job.priority.title, symbol: job.priority.icon,
                                style: job.priority == .urgent && job.status != .done ? .hot : .plain)
                        InkChip(text: job.category.rawValue, symbol: job.category.icon)
                        InkChip(text: job.createdAgo, symbol: "clock")
                    }
                    if !job.description.isEmpty {
                        Text(job.description)
                            .font(DS.Typography.brand(.body))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if job.photoCount > 0 {
                        InkChip(text: "\(job.photoCount) \(job.photoCount == 1 ? "photo" : "photos") sent", symbol: "camera.fill")
                    }
                }

                VendorStepTrack(step: step)

                if let error = viewModel.errorMessage {
                    InkHelp(text: error, isProblem: true)
                }

                if job.status == .scheduled, let visit = job.scheduledVisit { visitCard(job, at: visit) }
                whereCard(job)
                if let video = job.videoURL {
                    card("Video") { RequestVideoView(url: video) }
                }
                if let quotes, job.status != .done { VendorQuoteCard(viewModel: quotes) }
                if !job.comments.isEmpty { updates(job) }
                if job.status != .done { moreActions(job) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(DS.Colors.background)
        .primaryActionBar { actions(job) }
        .animation(DS.Motion.smooth, value: job.status)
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

    /// Purr says the one thing to do next.
    private func guidance(_ job: MaintenanceTicket) -> String {
        switch job.status {
        case .new: "A new job! Want it?"
        case .inProgress: "It's yours. When can you go?"
        case .scheduled:
            job.scheduledVisit.map { Calendar.current.isDateInToday($0) ? "Visit's today. Tools ready?" : "Visit booked. See you \($0.formatted(.dateTime.weekday(.wide)))!" }
                ?? "Visit booked."
        case .done: "All fixed. Nice work!"
        }
    }

    // MARK: Cards

    private func card<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        InkBannerCard(title: title, lift: .soft, content: content)
    }

    private func visitCard(_ job: MaintenanceTicket, at visit: Date) -> some View {
        InkBannerCard(title: "Your visit") {
            Text(visit.formatted(.dateTime.hour().minute()))
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(visit.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(DS.Typography.brand(.title3, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                    Spacer(minLength: 8)
                    Button("Change") { sheet = .schedule }
                        .font(DS.Typography.brand(.subheadline, weight: .bold))
                        .foregroundStyle(DS.Colors.brandInk)
                        .frame(minHeight: 44)
                }
                if RepairVisitTrackingRows.applies(to: job) {
                    RepairVisitTrackingRows(ticket: job, tracker: viewModel.visitTracker)
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                }
            }
        }
    }

    private func whereCard(_ job: MaintenanceTicket) -> some View {
        card("Where") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.unitName)
                        .font(DS.Typography.brand(.title3, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                    Text(job.propertyName)
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                if let address = job.propertyAddress, let url = MapsLink.directions(to: address) {
                    Link(destination: url) {
                        HStack(spacing: 10) {
                            Image(systemName: "map.fill")
                            Text(address).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                        }
                        .font(DS.Typography.brand(.subheadline, weight: .bold))
                        .foregroundStyle(DS.Colors.brandInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 46)
                        .inkPanel(radius: 14, lift: .soft, line: 2.5, drop: CGSize(width: 2, height: 3))
                    }
                    .buttonStyle(SquishStyle(scale: 0.97))
                    .accessibilityLabel("Directions to \(address)")
                }
                if job.status != .done { entry(job) }
            }
        }
    }

    /// Whether he can just go in, and what the rules ask if not.
    private func entry(_ job: MaintenanceTicket) -> some View {
        let allowed = job.access?.permissionToEnter == true
        return HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: allowed ? "key.fill" : "bell.fill", accent: allowed ? .mint : .gold, size: 38, lifts: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(allowed ? "The tenant allows entry" : "The tenant needs notice")
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(allowed ? job.access?.window.rawValue ?? "" : "24 hours in writing, for 8 a.m. to 8 p.m. The property manager sends it when you book.")
                    .font(DS.Typography.brand(.footnote))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func updates(_ job: MaintenanceTicket) -> some View {
        card("Updates") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(job.comments) { comment in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(comment.isManager ? "Property manager" : comment.author)
                                .font(DS.Typography.brand(.subheadline, weight: .bold))
                            Spacer()
                            Text(comment.time)
                                .font(DS.Typography.brand(.caption))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        Text(comment.text).font(DS.Typography.brand(.subheadline))
                    }
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// The rarer things, in plain sight at the end instead of in a menu.
    /// A new job's Decline is already by Accept.
    private func moreActions(_ job: MaintenanceTicket) -> some View {
        HStack(spacing: 12) {
            InkPick(title: "Add a note") { isAddingNote = true }
            if job.status != .new { InkPick(title: "Hand it back") { isDeclining = true } }
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ job: MaintenanceTicket) -> some View {
        switch job.status {
        case .new:
            PrimaryActionButton(title: "Accept Job", isLoading: viewModel.isWorking) { accept(job) }
            Button("Decline", role: .destructive) { isDeclining = true }
                .font(DS.Typography.brand(.headline, weight: .semibold))
                .frame(minHeight: 44)
        case .inProgress:
            PrimaryActionButton(title: "Book Visit") { sheet = .schedule }
            Button("Already done? Mark it done") { sheet = .complete }
                .font(DS.Typography.brand(.headline, weight: .semibold))
                .foregroundStyle(DS.Colors.brandInk)
                .frame(minHeight: 44)
        case .scheduled:
            PrimaryActionButton(title: "Mark Done") { sheet = .complete }
        case .done:
            PrimaryActionButton(title: "Back to Jobs") { dismiss() }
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

    /// Ready-made starts, so a note doesn't have to be typed in a stairwell.
    private static let phrases = ["Replaced a part", "Fixed the leak", "Tested, works", "Cleaned up", "Needs a follow-up"]

    var body: some View {
        PurrSheet(title: "Mark done", mood: .resolved, line: "Job done! Tell them what you fixed.",
                  actionTitle: "Mark Done", canSubmit: canSubmit, isWorking: viewModel.isWorking, action: complete) {
            InkField(label: "What did you do?", help: "The property manager and the tenant see this.") {
                TextField("What did you do?", text: $notes, prompt: Text("Replaced the cartridge and tested for leaks"), axis: .vertical)
                    .lineLimit(3...8)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Self.phrases, id: \.self) { phrase in
                        InkPick(title: phrase) { add(phrase) }.fixedSize()
                    }
                }
                .padding(.trailing, 4)
                .padding(.bottom, 5)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()

            InkField(label: "Final cost", help: "Optional, tax included. It goes into the property manager's expenses.") {
                InkAmount(amount: $finalCost)
            }
            if let error = viewModel.errorMessage { InkHelp(text: error, isProblem: true) }
        }
    }

    private func add(_ phrase: String) {
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.localizedCaseInsensitiveContains(phrase) else { return }
        notes = text.isEmpty ? "\(phrase)." : "\(text)\(text.hasSuffix(".") ? "" : ".") \(phrase)."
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

// MARK: - Track

/// How far along a job is: four stops, a paw on the one it's at.
struct VendorStepTrack: View {
    let step: VendorJobStep
    private static let names = ["Accept", "Book", "Visit", "Done"]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(VendorJobStep.allCases, id: \.self) { stop in
                let isPast = stop.rawValue < step.rawValue || step == .done
                let isHere = stop == step && step != .done
                VStack(spacing: 6) {
                    ZStack {
                        Circle().fill(isPast ? DS.Colors.accentMint : isHere ? DS.Colors.brand : DS.Colors.surfaceRaised)
                        Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5)
                        Image(systemName: isPast ? "checkmark" : "pawprint.fill")
                            .font(DS.Typography.brandFixed(14, weight: .bold))
                            .foregroundStyle(isPast ? Color(hex: 0x2B1712) : isHere ? DS.Colors.textOnBrand : DS.Ink.tone)
                    }
                    .frame(width: 38, height: 38)
                    .scaleEffect(isHere ? 1.15 : 1)
                    Text(Self.names[stop.rawValue])
                        .font(DS.Typography.brand(.caption, weight: isHere ? .bold : .medium))
                        .foregroundStyle(isHere ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                // The line to the next stop, behind both.
                .background(alignment: .top) {
                    if stop != .done {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(isPast ? DS.Colors.accentMint : DS.Ink.tone)
                                .frame(width: proxy.size.width - 38, height: 5)
                                .offset(x: proxy.size.width / 2 + 19, y: 16.5)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 14)
        .inkPanel(radius: 18)
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue + 1) of 4: \(Self.names[step.rawValue])")
    }
}
