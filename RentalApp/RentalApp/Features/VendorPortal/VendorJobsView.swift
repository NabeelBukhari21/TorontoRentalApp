//
//  VendorJobsView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — Jobs, in the order a contractor works through them:
//  new jobs to accept, booked visits by date, accepted jobs still to book,
//  then finished work.
//

import SwiftUI

struct VendorJobsView: View {

    let viewModel: VendorPortalViewModel

    var body: some View {
        List {
            PurrStageSection(mood: viewModel.newJobs.isEmpty ? .builder : .vendorAssigned,
                             mark: viewModel.newJobs.isEmpty ? nil : .exclaim) {
                if viewModel.newJobs.isEmpty {
                    SayBubble { Text(quietLine) }
                } else {
                    ShoutBubble { Text("\(viewModel.newJobs.count) new \(viewModel.newJobs.count == 1 ? "job" : "jobs") waiting for you!") }
                }
            }
            Group {
                section("New", footer: "Accept a job to take it on, or decline it to send it back.", jobs: viewModel.newJobs)
                section("Booked", footer: nil, jobs: viewModel.bookedJobs)
                section("To Book", footer: "Accepted, with no visit booked yet.", jobs: viewModel.acceptedJobs)
                section("Done", footer: nil, jobs: viewModel.doneJobs)
            }
            .inkFormRows()
        }
        .inkList()
        .listStyle(.insetGrouped)
        .overlay {
            if viewModel.jobs.isEmpty {
                ContentUnavailableView {
                    PurrLabel("No Jobs", mood: .cloudRide)
                } description: {
                    Text("Jobs sent to you will appear here.")
                }
            }
        }
        .navigationTitle("Jobs")
        .navigationSubtitle(viewModel.account?.company ?? "")
        .refreshable { await viewModel.load() }
    }

    /// What Purr says when nothing new has come in: what's left to do.
    private var quietLine: String {
        let toBook = viewModel.acceptedJobs.count, booked = viewModel.bookedJobs.count
        if toBook > 0 { return "\(toBook) \(toBook == 1 ? "job needs" : "jobs need") a visit booked." }
        if booked > 0 { return "\(booked) \(booked == 1 ? "visit" : "visits") booked." }
        return "No new jobs. Enjoy the quiet."
    }

    @ViewBuilder
    private func section(_ title: String, footer: String?, jobs: [MaintenanceTicket]) -> some View {
        if !jobs.isEmpty {
            Section {
                ForEach(jobs) { job in
                    NavigationLink {
                        VendorJobDetailView(jobID: job.id, viewModel: viewModel)
                    } label: {
                        VendorJobRow(job: job)
                    }
                }
            } header: {
                Text("\(title) · \(jobs.count)")
            } footer: {
                if let footer { Text(footer) }
            }
        }
    }
}

// MARK: - Row

struct VendorJobRow: View {

    let job: MaintenanceTicket

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(job.title)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if job.priority <= .high, job.status != .done {
                    StatusLabel(job.priority.title, role: job.priority == .urgent ? .critical : .caution)
                }
            }
            Text("\(job.unitName) · \(job.propertyName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let visit = job.scheduledVisit, job.status == .scheduled {
                Label(visit.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()), systemImage: AppSymbol.calendar.rawValue)
                    .font(.subheadline)
                    .foregroundStyle(.tint)
            } else {
                Text("\(job.category.rawValue) · \(job.createdAgo)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
