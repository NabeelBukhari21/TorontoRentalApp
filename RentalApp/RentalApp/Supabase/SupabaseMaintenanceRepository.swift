//
//  SupabaseMaintenanceRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Repairs, shared by staff, tenants and vendors (migration
//  20261221000100).
//
//  Reads come from `maintenance_board`, which runs under the caller's RLS:
//  staff see their organization's jobs (within their property limits), a
//  tenant sees their own, a vendor sees the jobs assigned to them, and
//  internal notes never reach tenants or vendors. Every change is one
//  database function that checks who is asking, and leaves a line in the
//  job's timeline. Photos and the video go to the `maintenance-media`
//  bucket under <organization>/<request>/, so everyone on the job sees
//  the same files.
//

import Foundation
import Supabase

@MainActor
final class SupabaseMaintenanceRepository: MaintenanceRepositoryProtocol {

    private let client: SupabaseClient
    private let cache: RepositoryCache
    private static let namespace = "maintenance.live"
    private static let bucket = "maintenance-media"

    init(client: SupabaseClient, cache: RepositoryCache) {
        self.client = client
        self.cache = cache
    }

    // MARK: Rows

    private struct BoardRow: Decodable, Sendable {
        struct Photo: Decodable, Sendable { let path: String }
        struct Comment: Decodable, Sendable {
            let author: String
            let isManager: Bool
            let body: String
            let at: Date
            enum CodingKeys: String, CodingKey { case author, body, at; case isManager = "is_manager" }
        }
        let id: UUID
        let organizationId: UUID
        let unitId: UUID?
        let tenantId: UUID?
        let title: String
        let details: String
        let category: String
        let priority: String
        let status: String
        let photos: [Photo]
        let videoPath: String?
        let scheduledFor: Date?
        let createdAt: Date
        let tenantReplySentAt: Date?
        let accessPermission: Bool?
        let accessWindow: String?
        let summary: String?
        let urgencyScore: Double?
        let categoryConfidence: Double?
        let suggestedActions: [String]
        let suggestedVendorId: UUID?
        let draftTenantReply: String?
        let propertyName: String
        let propertyAddress: String?
        let unitLabel: String?
        let tenantName: String?
        let vendorId: UUID?
        let vendorCompany: String?
        let vendorContact: String?
        let vendorTrades: [String]?
        let vendorRating: Double?
        let vendorJobs: Int?
        let vendorResponseHours: Int?
        let comments: [Comment]
        let resolvedAt: Date?

        enum CodingKeys: String, CodingKey {
            case id, title, details, category, priority, status, photos, summary, comments
            case resolvedAt = "resolved_at"
            case organizationId = "organization_id"
            case unitId = "unit_id"
            case tenantId = "tenant_id"
            case videoPath = "video_path"
            case scheduledFor = "scheduled_for"
            case createdAt = "created_at"
            case tenantReplySentAt = "tenant_reply_sent_at"
            case accessPermission = "access_permission"
            case accessWindow = "access_window"
            case urgencyScore = "urgency_score"
            case categoryConfidence = "category_confidence"
            case suggestedActions = "suggested_actions"
            case suggestedVendorId = "suggested_vendor_id"
            case draftTenantReply = "draft_tenant_reply"
            case propertyName = "property_name"
            case propertyAddress = "property_address"
            case unitLabel = "unit_label"
            case tenantName = "tenant_name"
            case vendorId = "vendor_id"
            case vendorCompany = "vendor_company"
            case vendorContact = "vendor_contact"
            case vendorTrades = "vendor_trades"
            case vendorRating = "vendor_rating"
            case vendorJobs = "vendor_jobs"
            case vendorResponseHours = "vendor_response_hours"
        }

        var vendor: Vendor? {
            guard let vendorId, let vendorCompany else { return nil }
            return Vendor(
                id: vendorId.uuidString.lowercased(),
                name: vendorContact ?? vendorCompany,
                company: vendorCompany,
                specialty: MaintenanceMapping.category(vendorTrades?.first ?? "general"),
                rating: vendorRating ?? 0,
                completedJobs: vendorJobs ?? 0,
                responseTime: vendorResponseHours.map { "\($0)h" } ?? "—"
            )
        }

        func ticket(videoURL: URL? = nil, photoData: [Data] = []) -> MaintenanceTicket {
            MaintenanceTicket(
                id: id.uuidString.lowercased(),
                title: title,
                description: details,
                propertyName: propertyName,
                unitName: unitLabel.map { $0.hasPrefix("Unit") ? $0 : "Unit \($0)" } ?? "Common area",
                tenantName: tenantName ?? "Staff report",
                priority: MaintenanceMapping.priority(priority),
                status: MaintenanceMapping.status(status),
                category: MaintenanceMapping.category(category),
                createdAgo: createdAt.formatted(.relative(presentation: .named)),
                photoCount: photos.count,
                paletteIndex: Int(id.uuid.0) % 6,
                ai: summary.map {
                    TicketAIAnalysis(
                        urgencyScore: urgencyScore ?? 0, categoryConfidence: categoryConfidence ?? 0,
                        summary: $0, suggestedActions: suggestedActions,
                        draftReply: draftTenantReply ?? "",
                        suggestedVendorID: suggestedVendorId?.uuidString.lowercased() ?? ""
                    )
                },
                vendor: vendor,
                comments: comments.map {
                    TicketComment(author: $0.author, isManager: $0.isManager, text: $0.body,
                                  time: $0.at.formatted(.relative(presentation: .named)))
                },
                replySent: tenantReplySentAt != nil,
                access: accessPermission.map {
                    TicketAccess(permissionToEnter: $0, window: AccessWindow(rawValue: accessWindow ?? "") ?? .anytime)
                },
                photoData: photoData,
                unitID: unitId?.uuidString.lowercased(),
                scheduledVisit: scheduledFor,
                propertyAddress: propertyAddress,
                tenantID: tenantId?.uuidString.lowercased(),
                createdAt: createdAt,
                videoURL: videoURL,
                resolvedAt: resolvedAt
            )
        }
    }

    // MARK: Reads

    func tickets(matching query: MaintenanceQuery, forceRefresh: Bool) async throws -> Page<MaintenanceTicket> {
        query.apply(to: try await board(forceRefresh: forceRefresh).map { $0.ticket() }).page(query.page)
    }

    /// One job with its files: photos downloaded, the video as a signed link.
    func ticket(id: String) async throws -> MaintenanceTicket {
        let matches: (BoardRow) -> Bool = { $0.id.uuidString.lowercased() == id.lowercased() }
        var found = try await board(forceRefresh: false).first(where: matches)
        if found == nil { found = try await board(forceRefresh: true).first(where: matches) }
        guard let row = found else { throw AppError.notFound("Request") }
        let storage = client.storage.from(Self.bucket)
        var photos: [Data] = []
        for photo in row.photos.prefix(MaintenanceRequestDraft.maxPhotos) {
            if let data = try? await storage.download(path: photo.path) { photos.append(data) }
        }
        let video = try? await row.videoPath.asyncMap { try await storage.createSignedURL(path: $0, expiresIn: 3600) }
        return row.ticket(videoURL: video ?? nil, photoData: photos)
    }

    func summary(forceRefresh: Bool) async throws -> MaintenanceSummary {
        let all = try await board(forceRefresh: forceRefresh).map { $0.ticket() }
        let open = all.filter { $0.status != .done }
        return MaintenanceSummary(
            open: open.count,
            urgent: open.filter { $0.priority == .urgent }.count,
            unassigned: open.filter { $0.vendor == nil }.count,
            averageResolutionText: "—"
        )
    }

    private func board(forceRefresh: Bool) async throws -> [BoardRow] {
        try await cache.fetch(key: "\(Self.namespace).board", lifetime: 20, forceRefresh: forceRefresh) {
            do {
                return try await self.client.from("maintenance_board")
                    .select()
                    .order("created_at", ascending: false)
                    .execute().value
            } catch {
                throw SupabaseErrorMapper.map(error)
            }
        }
    }

    func vendors() async throws -> [Vendor] {
        struct Row: Decodable {
            let id: UUID
            let companyName: String
            let contactName: String?
            let trades: [String]
            let rating: Double?
            let completedJobCount: Int
            let responseTimeHours: Int?
            enum CodingKeys: String, CodingKey {
                case id, trades, rating
                case companyName = "company_name"
                case contactName = "contact_name"
                case completedJobCount = "completed_job_count"
                case responseTimeHours = "response_time_hours"
            }
        }
        return try await cache.fetch(key: "\(Self.namespace).vendors", lifetime: 60) {
            do {
                let rows: [Row] = try await self.client.from("vendors")
                    .select("id, company_name, contact_name, trades, rating, completed_job_count, response_time_hours")
                    .filter("deleted_at", operator: "is", value: "null")
                    .order("company_name")
                    .execute().value
                return rows.map {
                    Vendor(id: $0.id.uuidString.lowercased(), name: $0.contactName ?? $0.companyName, company: $0.companyName,
                           specialty: MaintenanceMapping.category($0.trades.first ?? "general"),
                           rating: $0.rating ?? 0, completedJobs: $0.completedJobCount,
                           responseTime: $0.responseTimeHours.map { "\($0)h" } ?? "—")
                }
            } catch {
                throw SupabaseErrorMapper.map(error)
            }
        }
    }

    func vendor(id: String) async throws -> Vendor? {
        try await vendors().first { $0.id == id.lowercased() }
    }

    func timeline(forTicketID id: String) async throws -> [TenantEvent] {
        struct Row: Decodable {
            let kind: String
            let title: String
            let detail: String
            let happenedAt: Date
            enum CodingKeys: String, CodingKey { case kind, title, detail; case happenedAt = "happened_at" }
        }
        do {
            let rows: [Row] = try await client.rpc("request_timeline", params: ["p_request": id]).execute().value
            return rows.map { row in
                let (icon, kind): (String, DSStatusKind) = switch row.kind {
                case "created": (TicketStatus.new.icon, .info)
                case "vendor_assigned": ("person.crop.circle.badge.checkmark", .info)
                case "scheduled": (TicketStatus.scheduled.icon, .info)
                case "tenant_notified": ("paperplane.fill", .success)
                case "resolved": (TicketStatus.done.icon, .success)
                case "photos_added": (DS.Icons.camera, .neutral)
                default: (TicketStatus.inProgress.icon, .info)
                }
                return TenantEvent(icon: icon, kind: kind, title: row.title, detail: row.detail,
                                   date: row.happenedAt.formatted(.relative(presentation: .named)))
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Writes

    func create(_ draft: MaintenanceRequestDraft) async throws -> MaintenanceTicket {
        guard let propertyID = draft.propertyID else { throw AppError.validation("Choose the property.") }
        guard draft.photos.count <= MaintenanceRequestDraft.maxPhotos else {
            throw AppError.validation("Attach up to \(MaintenanceRequestDraft.maxPhotos) photos.")
        }
        struct Params: Encodable {
            let p_property_id: String
            let p_unit_id: String?
            let p_title, p_details, p_category, p_priority: String
            let p_access_permission: Bool
            let p_access_window: String
        }
        let id: UUID
        do {
            id = try await client.rpc("create_maintenance_request", params: Params(
                p_property_id: propertyID, p_unit_id: draft.unitID,
                p_title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                p_details: draft.details.trimmingCharacters(in: .whitespacesAndNewlines),
                p_category: MaintenanceMapping.databaseValue(draft.category),
                p_priority: MaintenanceMapping.databaseValue(draft.priority),
                p_access_permission: draft.access.permissionToEnter,
                p_access_window: draft.access.window.rawValue
            )).execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
        try await uploadMedia(for: id, photos: draft.photos, video: draft.video)
        invalidate()
        return try await ticket(id: id.uuidString.lowercased())
    }

    /// Uploads to <organization>/<request>/ and records the paths. The
    /// request already exists, so a failed upload leaves a request without
    /// that file rather than no request at all.
    private func uploadMedia(for id: UUID, photos: [Data], video: URL?) async throws {
        guard !photos.isEmpty || video != nil else { return }
        struct Org: Decodable { let organizationId: UUID; enum CodingKeys: String, CodingKey { case organizationId = "organization_id" } }
        do {
            let org: Org = try await client.from("maintenance_board").select("organization_id")
                .eq("id", value: id.uuidString.lowercased()).single().execute().value
            let folder = "\(org.organizationId.uuidString.lowercased())/\(id.uuidString.lowercased())"
            let storage = client.storage.from(Self.bucket)
            var photoPaths: [String] = []
            for (index, data) in photos.enumerated() {
                let path = "\(folder)/photo-\(index + 1).jpg"
                try await storage.upload(path, data: data, options: FileOptions(contentType: "image/jpeg"))
                photoPaths.append(path)
            }
            var videoPath: String?
            if let video {
                let ext = video.pathExtension.isEmpty ? "mov" : video.pathExtension.lowercased()
                let path = "\(folder)/video.\(ext)"
                try await storage.upload(path, data: try Data(contentsOf: video),
                                         options: FileOptions(contentType: ext == "mp4" ? "video/mp4" : "video/quicktime"))
                videoPath = path
            }
            struct Params: Encodable { let p_request: String; let p_photo_paths: [String]; let p_video_path: String? }
            try await client.rpc("attach_request_media", params: Params(
                p_request: id.uuidString.lowercased(), p_photo_paths: photoPaths, p_video_path: videoPath
            )).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func move(_ ticketID: String, to status: TicketStatus) async throws {
        struct Params: Encodable { let p_request, p_status: String }
        try await call("set_request_status", Params(p_request: ticketID, p_status: MaintenanceMapping.databaseValue(status)))
    }

    func assign(_ vendorID: String, to ticketID: String) async throws {
        struct Params: Encodable { let p_request, p_vendor: String }
        try await call("assign_request_vendor", Params(p_request: ticketID, p_vendor: vendorID))
    }

    func addComment(_ text: String, to ticketID: String) async throws {
        struct Params: Encodable { let p_request, p_body: String; let p_internal: Bool }
        try await call("add_request_comment", Params(p_request: ticketID, p_body: text, p_internal: false))
    }

    func markReplySent(_ ticketID: String) async throws {
        try await call("mark_request_reply_sent", ["p_request": ticketID])
    }

    func bookVisit(_ ticketID: String, at date: Date, note: String) async throws {
        guard date > .now else { throw AppError.validation("Choose a time in the future.") }
        struct Params: Encodable { let p_request: String; let p_at: Date; let p_note: String }
        try await call("book_request_visit", Params(p_request: ticketID, p_at: date, p_note: note))
    }

    // MARK: Vendor Actions
    //
    // The vendor's name comes from the server (their vendor record), not
    // from what the phone says; the parameter is kept for the protocol.

    func accept(_ ticketID: String, by vendorName: String) async throws {
        try await call("vendor_accept_job", ["p_request": ticketID])
    }

    func decline(_ ticketID: String, by vendorName: String, reason: String) async throws {
        try await call("vendor_decline_job", ["p_request": ticketID, "p_reason": reason])
    }

    func scheduleVisit(_ ticketID: String, at date: Date, by vendorName: String, note: String) async throws {
        try await bookVisit(ticketID, at: date, note: note)
    }

    func complete(_ ticketID: String, by vendorName: String, notes: String) async throws {
        guard !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppError.validation("Say what was done, so the landlord and tenant know.")
        }
        try await call("vendor_complete_job", ["p_request": ticketID, "p_notes": notes])
    }

    func addVendorNote(_ text: String, to ticketID: String, by vendorName: String) async throws {
        try await addComment(text, to: ticketID)
    }

    // MARK: Internals

    private func call(_ function: String, _ params: some Encodable & Sendable) async throws {
        do {
            try await client.rpc(function, params: params).execute()
            invalidate()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private func invalidate() {
        cache.invalidate(prefix: Self.namespace)
        cache.invalidate(prefix: "tenants.live")
    }
}

// MARK: - Mapping

/// The app's four board columns and four priorities, against the
/// database's finer statuses and trades.
enum MaintenanceMapping {

    static func status(_ value: String) -> TicketStatus {
        switch value {
        case "in_progress", "awaiting_parts": .inProgress
        case "scheduled": .scheduled
        case "completed", "cancelled": .done
        default: .new
        }
    }

    static func databaseValue(_ status: TicketStatus) -> String {
        switch status {
        case .new: "new"
        case .inProgress: "in_progress"
        case .scheduled: "scheduled"
        case .done: "completed"
        }
    }

    static func priority(_ value: String) -> TicketPriority {
        switch value {
        case "emergency", "urgent": .urgent
        case "high": .high
        case "low": .low
        default: .medium
        }
    }

    static func databaseValue(_ priority: TicketPriority) -> String {
        switch priority {
        case .urgent: "urgent"
        case .high: "high"
        case .medium: "medium"
        case .low: "low"
        }
    }

    static func category(_ value: String) -> TicketCategory {
        switch value {
        case "plumbing": .plumbing
        case "electrical": .electrical
        case "hvac": .hvac
        case "appliance": .appliance
        default: .general
        }
    }

    static func databaseValue(_ category: TicketCategory) -> String {
        switch category {
        case .plumbing: "plumbing"
        case .electrical: "electrical"
        case .hvac: "hvac"
        case .appliance: "appliance"
        case .general: "general"
        }
    }
}

private extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}
