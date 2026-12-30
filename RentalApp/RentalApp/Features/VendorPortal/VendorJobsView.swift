//
//  VendorJobsView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — Jobs as a quest board: Purr on stage with what's next,
//  a level that climbs with every job finished, then the jobs by step
//  (new, to book, booked, done), each saying what to do about it.
//

import SwiftUI

struct VendorJobsView: View {

    let viewModel: VendorPortalViewModel
    @State private var step: VendorJobStep = .new
    @State private var hasPicked = false

    var body: some View {
        MangaTabPage(title: "Jobs", eyebrow: viewModel.account?.company, mood: mood, mark: mark, game: .tools,
                     isRoomy: true, onRefresh: { await viewModel.load() }) {
            if viewModel.newJobs.isEmpty {
                SayBubble { Text(quietLine) }
            } else {
                ShoutBubble { Text("\(viewModel.newJobs.count) new \(viewModel.newJobs.count == 1 ? "job" : "jobs") waiting for you!") }
            }
        } content: {
            if viewModel.jobs.isEmpty {
                Text("Jobs sent to you land here.")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(maxWidth: .infinity)
            } else {
                VendorLevelCard(done: viewModel.doneJobs.count)
                SakugaTabs(values: VendorJobStep.allCases, title: { "\($0.title) \(viewModel.jobs(at: $0).count)" }, selection: pick)
                    .padding(.top, 14).padding(.trailing, 5)
                board
            }
        }
        .onChange(of: viewModel.jobs.map(\.id), initial: true) { _, _ in openOnWork() }
        .animation(DS.Motion.smooth, value: step)
    }

    /// Opens on the first step with something to do, until you pick one.
    private func openOnWork() {
        guard !hasPicked else { return }
        step = VendorJobStep.allCases.first { !viewModel.jobs(at: $0).isEmpty } ?? .new
    }

    private var pick: Binding<VendorJobStep> {
        Binding(get: { step }, set: { step = $0; hasPicked = true })
    }

    // MARK: Purr

    private var mood: PurrMood { viewModel.newJobs.isEmpty ? .builder : .vendorAssigned }

    private var mark: EmotionMark? {
        if !viewModel.newJobs.isEmpty { return .exclaim }
        return viewModel.acceptedJobs.isEmpty && viewModel.bookedJobs.isEmpty ? .sleepy : nil
    }

    /// What Purr says when nothing new has come in: what's left to do.
    private var quietLine: String {
        let toBook = viewModel.acceptedJobs.count, booked = viewModel.bookedJobs.count
        if toBook > 0 { return "\(toBook) \(toBook == 1 ? "job needs" : "jobs need") a visit booked." }
        if booked > 0 { return "\(booked) \(booked == 1 ? "visit" : "visits") booked. Tools ready?" }
        return "No new jobs. Enjoy the quiet."
    }

    // MARK: Board

    @ViewBuilder private var board: some View {
        let jobs = viewModel.jobs(at: step)
        if jobs.isEmpty {
            HStack(spacing: 12) {
                IconTile(symbol: step.symbol, accent: step.accent, size: 42, lifts: false)
                Text(step.emptyLine)
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .inkPanel(radius: 20)
        }
        VStack(spacing: 16) {
            ForEach(jobs) { job in
                NavigationLink(value: job.id) { VendorJobCard(job: job, step: step) }
                    .buttonStyle(SquishStyle(scale: 0.97))
            }
        }
    }
}

// MARK: - Steps

/// Where a job is, as the contractor works through it.
enum VendorJobStep: Int, CaseIterable {
    case new, toBook, booked, done

    init(_ status: TicketStatus) {
        self = switch status {
        case .new: .new
        case .inProgress: .toBook
        case .scheduled: .booked
        case .done: .done
        }
    }

    var title: String {
        switch self {
        case .new: "New"
        case .toBook: "Book"
        case .booked: "Visits"
        case .done: "Done"
        }
    }

    var symbol: String {
        switch self {
        case .new: "sparkles"
        case .toBook: "calendar.badge.plus"
        case .booked: "calendar"
        case .done: "checkmark"
        }
    }

    var accent: DSAccent {
        switch self {
        case .new: .cherry
        case .toBook: .gold
        case .booked: .sky
        case .done: .mint
        }
    }

    /// The next move, on the job's card.
    var nextMove: String? {
        switch self {
        case .new: "Take a look"
        case .toBook: "Book the visit"
        case .booked: "See the visit"
        case .done: nil
        }
    }

    var emptyLine: String {
        switch self {
        case .new: "No new jobs right now."
        case .toBook: "Nothing left to book."
        case .booked: "No visits booked."
        case .done: "Finished jobs collect here."
        }
    }
}

extension VendorPortalViewModel {
    func jobs(at step: VendorJobStep) -> [MaintenanceTicket] {
        switch step {
        case .new: newJobs
        case .toBook: acceptedJobs
        case .booked: bookedJobs
        case .done: doneJobs
        }
    }
}

// MARK: - Level

/// A level up for every five jobs finished, counted from the jobs
/// themselves.
struct VendorLevelCard: View {
    let done: Int

    private static let jobsPerLevel = 5
    private var level: Int { done / Self.jobsPerLevel + 1 }
    private var into: Int { done % Self.jobsPerLevel }

    var body: some View {
        InkBannerCard(title: "Level \(level)") {
            Text("\(done) done")
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                HPGauge(value: Double(into) / Double(Self.jobsPerLevel), ticks: false)
                    .padding(.trailing, 4)
                Text("\(Self.jobsPerLevel - into) more \(Self.jobsPerLevel - into == 1 ? "job" : "jobs") to level \(level + 1)")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Card

struct VendorJobCard: View {
    let job: MaintenanceTicket
    let step: VendorJobStep

    private var isHot: Bool { step != .done && (job.priority == .urgent || step == .new) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: job.category.icon, accent: step == .done ? .mint : job.priority.accent, size: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title)
                        .font(DS.Typography.brand(.headline, weight: .bold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("\(job.unitName) · \(job.propertyName)")
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                if step != .done, job.priority <= .high {
                    InkChip(text: job.priority.title, symbol: job.priority.icon, style: job.priority == .urgent ? .hot : .gold)
                }
                if let visit = job.scheduledVisit, step == .booked {
                    InkChip(text: visit.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour()), symbol: "calendar")
                } else {
                    InkChip(text: job.createdAgo, symbol: "clock")
                }
                Spacer(minLength: 0)
                if let move = step.nextMove {
                    HStack(spacing: 4) {
                        Text(move)
                        Image(systemName: "arrow.right")
                    }
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Colors.brandInk)
                }
            }
        }
        .padding(16)
        .inkPanel(radius: 20, lift: isHot ? .hot : .soft)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
