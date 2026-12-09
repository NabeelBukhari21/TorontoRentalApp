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

    static func statusLabel(_ status: Domain.MaintenanceRequest.Status) -> String {
        switch status {
        case .new: "New"
        case .triaged: "Triaged"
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
        case .scheduled, .triaged: return .info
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

    static func monthYear(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).year())
    }
}
