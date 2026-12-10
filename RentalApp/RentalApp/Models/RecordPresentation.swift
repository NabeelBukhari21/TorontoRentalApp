//
//  RecordPresentation.swift
//  RentalApp (Purrperty)
//
//  Models — How records read on screen, shared by every repository (the
//  demo backend and Supabase alike), so the same request or document
//  looks the same whichever one loaded it.
//

import Foundation

enum RecordPresentation {

    /// Triaged reads as New: the AI sorting it doesn't move it along the
    /// app's workflow (New → In progress → Scheduled → Done), and the
    /// request's own page says New, so the lists do too.
    static func statusLabel(_ status: Domain.MaintenanceRequest.Status) -> String {
        switch status {
        case .new, .triaged: "New"
        case .scheduled: "Scheduled"
        case .inProgress: "In progress"
        case .awaitingParts: "Awaiting parts"
        case .completed: "Resolved"
        case .cancelled: "Cancelled"
        case .unknown: "Unknown"
        }
    }

    static func statusKind(
        _ status: Domain.MaintenanceRequest.Status,
        priority: Domain.MaintenanceRequest.Priority
    ) -> DSStatusKind {
        if status == .completed { return .success }
        if priority.isCritical { return .danger }
        switch status {
        case .inProgress, .awaitingParts: return .warning
        case .scheduled: return .info
        default: return .neutral
        }
    }

    static func icon(for category: Domain.Document.Category) -> String {
        switch category {
        case .lease: DS.Icons.lease
        case .insurance: "shield.fill"
        case .financial: DS.Icons.payment
        case .inspection: "checklist"
        case .identification: "person.text.rectangle.fill"
        case .photo: DS.Icons.camera
        case .invoice: "doc.text.fill"
        default: DS.Icons.documents
        }
    }

    static func byteLabel(_ bytes: Int) -> String {
        bytes > 1_000_000
            ? String(format: "%.1f MB", Double(bytes) / 1_000_000)
            : "\(bytes / 1_000) KB"
    }

    static func monthDay(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Today, 2:00 PM", "Tomorrow, 9:30 AM", "Thu, 4:00 PM", else "Dec 18":
    /// the shape Home's day plan reads back.
    static func dueLabel(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "Today, \(time)" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow, \(time)" }
        let days = calendar.dateComponents([.day], from: now, to: date).day ?? 0
        if days < 7 { return "\(date.formatted(.dateTime.weekday(.abbreviated))), \(time)" }
        return monthDay(date)
    }

    static func monthYear(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).year())
    }
}
