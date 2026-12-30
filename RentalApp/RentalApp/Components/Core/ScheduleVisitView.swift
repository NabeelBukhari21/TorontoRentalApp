//
//  ScheduleVisitView.swift
//  RentalApp (Purrperty)
//
//  Components — Booking a repair visit, shared by the vendor portal and
//  the staff request screen.
//

import SwiftUI
import Observation

/// Whoever can book a visit on a job. Observable, so the sheet follows
/// the work in progress and any error.
@MainActor
protocol VisitScheduling: AnyObject, Observable {
    var isWorking: Bool { get }
    var errorMessage: String? { get }
    /// Books the visit; returns whether it worked. On failure
    /// `errorMessage` says why.
    func schedule(_ job: MaintenanceTicket, at date: Date, note: String) async -> Bool
}

/// Book or rebook the visit. Checks Ontario's entry rules: without the
/// tenant's agreement (and outside an emergency) the visit needs 24 hours'
/// notice and has to fall between 8 a.m. and 8 p.m.
///
/// Used by the vendor booking their own visit and by staff scheduling one
/// from the request.
struct ScheduleVisitView: View {

    let job: MaintenanceTicket
    let viewModel: any VisitScheduling

    /// Fixed when it opens: booking changes the job under the sheet, and
    /// the title shouldn't flip as it closes.
    @State private var isRebooking: Bool
    @State private var date: Date
    @State private var note = ""
    /// Declared by whoever books it. Only a real emergency (a flood, no
    /// heat in winter, a gas smell) allows entry without notice; an urgent
    /// job still needs the tenant's agreement or 24 hours' notice.
    @State private var isEmergency = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts

    init(job: MaintenanceTicket, viewModel: any VisitScheduling) {
        self.job = job
        self.viewModel = viewModel
        _isRebooking = State(initialValue: job.scheduledVisit != nil)
        _date = State(initialValue: job.scheduledVisit ?? Self.suggestedStart(for: job))
    }

    private var tenantConsented: Bool { job.access?.permissionToEnter == true }

    private var problem: String? {
        OntarioTenancyRules.entryProblem(at: date, tenantConsented: tenantConsented, isEmergency: isEmergency)
    }

    private var calendar: Calendar { .current }

    /// The next two weeks.
    private var days: [Date] {
        let today = calendar.startOfDay(for: .now)
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// Times you can start, on the hour.
    private static let hours = Array(8...19)

    private func moment(_ hour: Int, on day: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }

    /// Not past, and allowed by the entry rules.
    private func isOpen(_ moment: Date) -> Bool {
        moment > .now && OntarioTenancyRules.entryProblem(at: moment, tenantConsented: tenantConsented, isEmergency: isEmergency) == nil
    }

    private func pick(_ day: Date) {
        let hour = calendar.component(.hour, from: date)
        // Keep the time if it works that day, else the first that does.
        let kept = moment(hour, on: day)
        date = isOpen(kept) ? kept : Self.hours.map { moment($0, on: day) }.first(where: isOpen) ?? kept
    }

    var body: some View {
        PurrSheet(title: isRebooking ? "Change the visit" : "Book a visit", mood: .scheduledVisit,
                  line: "\(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())), \(date.formatted(.dateTime.hour().minute())). Good?",
                  actionTitle: isRebooking ? "Save Visit" : "Book It",
                  canSubmit: problem == nil, isWorking: viewModel.isWorking, action: book) {
            VStack(alignment: .leading, spacing: 10) {
                heading("Which day?")
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(days, id: \.self) { day in
                            InkPick(title: day.formatted(.dateTime.day()), detail: day.formatted(.dateTime.weekday(.abbreviated)),
                                    isOn: calendar.isDate(day, inSameDayAs: date)) { pick(day) }
                                .frame(width: 62)
                                .disabled(!Self.hours.contains { isOpen(moment($0, on: day)) })
                                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        }
                    }
                    .padding(.trailing, 4)
                    .padding(.bottom, 5)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }

            VStack(alignment: .leading, spacing: 10) {
                heading("What time?")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                    ForEach(Self.hours, id: \.self) { hour in
                        let slot = moment(hour, on: date)
                        InkPick(title: slot.formatted(.dateTime.hour()), isOn: slot == date) { date = slot }
                            .disabled(!isOpen(slot))
                    }
                }
                DatePicker("Another time", selection: $date, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .padding(.top, 6)
                InkHelp(text: problem ?? rule, isProblem: problem != nil)
            }

            if !tenantConsented, job.priority == .urgent {
                InkField(label: "Is it an emergency?", help: isEmergency ? nil : "Only for the likes of a flood or no heat.") {
                    Toggle("Enter without notice", isOn: $isEmergency)
                }
            }

            InkField(label: "Note for the tenant") {
                TextField("Note for the tenant", text: $note, prompt: Text("Optional. Please clear under the sink."), axis: .vertical)
                    .lineLimit(1...4)
            }
            if let error = viewModel.errorMessage { InkHelp(text: error, isProblem: true) }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.brand(.headline, weight: .bold))
            .foregroundStyle(DS.Colors.textPrimary)
    }

    /// Why this time is fine.
    private var rule: String {
        if isEmergency { return "In an emergency, entry needs no notice. Use it only for real emergencies, such as a flood or no heat." }
        if tenantConsented { return "The tenant has agreed to entry\(job.access.map { " (\($0.window.rawValue.lowercased()))" } ?? "")." }
        return "The property manager gives the tenant written notice for this time."
    }

    private func book() {
        Task {
            if await viewModel.schedule(job, at: date, note: note) {
                toasts.success("Visit booked for \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))", mood: .scheduledVisit)
                dismiss()
            }
        }
    }

    /// The next 9 a.m. that satisfies the notice rule or, when the tenant
    /// has agreed to entry, the next hour on the clock during the day.
    private static func suggestedStart(for job: MaintenanceTicket) -> Date {
        let calendar = Calendar.current
        if job.access?.permissionToEnter == true {
            let nextHour = calendar.date(byAdding: .hour, value: 1, to: .now) ?? .now
            let onTheHour = calendar.date(bySetting: .minute, value: 0, of: nextHour) ?? nextHour
            let hour = calendar.component(.hour, from: onTheHour)
            if OntarioTenancyRules.entryWindow.contains(hour) { return onTheHour }
            // Evening or night: the next morning at nine.
            let day = hour < OntarioTenancyRules.entryWindow.lowerBound
                ? calendar.startOfDay(for: onTheHour)
                : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: onTheHour)) ?? onTheHour
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? onTheHour
        }
        let earliest = Date.now.addingTimeInterval(TimeInterval(OntarioTenancyRules.entryNoticeHours * 3600))
        var day = calendar.startOfDay(for: earliest)
        for _ in 0..<3 {
            if let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), nine >= earliest {
                return nine
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }
        return earliest
    }
}

