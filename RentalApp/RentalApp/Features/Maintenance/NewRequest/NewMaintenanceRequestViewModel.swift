//
//  NewMaintenanceRequestViewModel.swift
//  RentalApp (Purrperty)
//
//  Maintenance — State and rules for the new-request form.
//
//  Picking a property loads its units; picking a unit fills in the
//  tenant from the unit's current lease. Saving goes through the
//  repository, then tells the rest of the app through the sync engine so
//  the inbox behind the sheet refreshes.
//

import SwiftUI
import Observation
import AVFoundation

/// A unit the request is fixed to, when the person reporting it lives
/// there — a tenant reports for their own home and nowhere else.
struct RequestLocation: Sendable, Equatable {
    let propertyID: String
    let propertyName: String
    let unitID: String
    let unitName: String
    let tenantName: String
}

@MainActor
@Observable
final class NewMaintenanceRequestViewModel {

    // MARK: Dependencies

    private let maintenance: MaintenanceRepositoryProtocol
    private let properties: PropertyRepositoryProtocol
    private let sync: SyncEngine
    private let analytics: AnalyticsService
    private let troubleshooter: RepairTroubleshooter?

    // MARK: State

    var draft = MaintenanceRequestDraft()
    private(set) var propertyOptions: [Property] = []
    private(set) var unitOptions: [PropertyUnit] = []
    private(set) var isLoadingProperties = false
    private(set) var isLoadingUnits = false
    private(set) var isPreparingPhotos = false
    private(set) var isSubmitting = false
    private(set) var isPreparingVideo = false
    /// Video length in seconds, for the row.
    private(set) var videoSeconds: Double?
    /// "Try this first", shown once before a tenant's request is sent.
    var troubleshooting: RepairTroubleshooting?
    private(set) var isCheckingFirst = false
    private var hasTroubleshot = false
    var errorMessage: String?
    /// Set when a tenant is reporting: the location can't be changed.
    let fixedLocation: RequestLocation?

    init(
        maintenance: MaintenanceRepositoryProtocol,
        properties: PropertyRepositoryProtocol,
        sync: SyncEngine,
        analytics: AnalyticsService,
        fixedLocation: RequestLocation? = nil,
        prefill: RepairPrefill? = nil,
        troubleshooter: RepairTroubleshooter? = nil
    ) {
        self.troubleshooter = troubleshooter
        self.maintenance = maintenance
        self.properties = properties
        self.sync = sync
        self.analytics = analytics
        self.fixedLocation = fixedLocation
        self.prefillPlace = prefill?.place
        if let fixedLocation {
            draft.propertyID = fixedLocation.propertyID
            draft.propertyName = fixedLocation.propertyName
            draft.unitID = fixedLocation.unitID
            draft.unitName = fixedLocation.unitName
            draft.tenantName = fixedLocation.tenantName
        }
        if let prefill {
            draft.title = prefill.title
            draft.details = prefill.details
            draft.category = prefill.category
            draft.priority = prefill.priority
        }
        startingDraft = draft
    }

    /// Where a repair started from a chat happens, to pick once the
    /// properties load.
    private let prefillPlace: String?

    /// The draft as the form opened, prefilled or not.
    private var startingDraft = MaintenanceRequestDraft()

    var isTenantReporting: Bool { fixedLocation != nil }

    // MARK: Derived

    var canSubmit: Bool {
        draft.propertyID != nil
            && draft.title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
            && !isSubmitting && !isPreparingPhotos && !isPreparingVideo && !isCheckingFirst
    }

    /// Something worth confirming before it's thrown away.
    var hasChanges: Bool { draft != startingDraft }

    var remainingPhotoSlots: Int {
        MaintenanceRequestDraft.maxPhotos - draft.photos.count
    }

    // MARK: Loading

    func load() async {
        guard fixedLocation == nil, propertyOptions.isEmpty else { return }
        isLoadingProperties = true
        defer { isLoadingProperties = false }
        do {
            let query = PropertyQuery(
                filter: .all,
                sort: SortOrder(.name),
                page: PageRequest(page: 0, size: 200)
            )
            propertyOptions = try await properties.properties(matching: query, forceRefresh: false).items
            // One property? Nothing to choose.
            if propertyOptions.count == 1, let only = propertyOptions.first {
                await selectProperty(id: only.id)
            }
            if let prefillPlace { await select(place: prefillPlace) }
        } catch {
            errorMessage = (error as? AppError ?? .unknown).errorDescription
        }
    }

    // MARK: Selection

    func selectProperty(id: String?) async {
        guard id != draft.propertyID else { return }
        draft.propertyID = id
        draft.propertyName = propertyOptions.first { $0.id == id }?.name ?? ""
        selectUnit(id: nil)
        unitOptions = []

        guard let id else { return }
        isLoadingUnits = true
        defer { isLoadingUnits = false }
        unitOptions = (try? await properties.units(forPropertyID: id)) ?? []
    }

    /// Picks the property and unit named in "Unit 402 · Beacon Place".
    /// Leaves the choice to the person when nothing matches.
    private func select(place: String) async {
        let parts = place.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let property = propertyOptions.first(where: { parts.contains($0.name) }) else { return }
        await selectProperty(id: property.id)
        if let unit = unitOptions.first(where: { option in parts.contains { $0 == option.displayName } }) {
            selectUnit(id: unit.id)
        }
        startingDraft = draft
    }

    /// Nil selects the common area, which has no tenant.
    func selectUnit(id: String?) {
        let unit = unitOptions.first { $0.id == id }
        draft.unitID = unit?.id
        draft.unitName = unit?.displayName ?? ""
        draft.tenantName = unit?.tenantName
    }

    // MARK: Photos

    /// Downscales and attaches picked photos, up to the limit.
    func attachPhotos(_ originals: [Data]) async {
        isPreparingPhotos = true
        defer { isPreparingPhotos = false }
        for data in originals.prefix(remainingPhotoSlots) {
            if let jpeg = await ImageDownscaler.jpeg(from: data) {
                draft.photos.append(jpeg)
            }
        }
    }

    func removePhoto(at index: Int) {
        guard draft.photos.indices.contains(index) else { return }
        draft.photos.remove(at: index)
    }

    // MARK: Video

    /// Attaches one short video, if it's short and small enough.
    func attachVideo(_ load: () async throws -> URL?) async {
        isPreparingVideo = true
        defer { isPreparingVideo = false }
        errorMessage = nil
        do {
            guard let url = try await load() else { return }
            let seconds = try await AVURLAsset(url: url).load(.duration).seconds
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard seconds <= MaintenanceRequestDraft.maxVideoSeconds + 0.5 else {
                errorMessage = "Keep the video under a minute."
                try? FileManager.default.removeItem(at: url)
                return
            }
            guard bytes <= MaintenanceRequestDraft.maxVideoBytes else {
                errorMessage = "That video is too big. Try a shorter one."
                try? FileManager.default.removeItem(at: url)
                return
            }
            removeVideo()
            draft.video = url
            videoSeconds = seconds
        } catch {
            errorMessage = "That video couldn't be added."
        }
    }

    func removeVideo() {
        if let url = draft.video { try? FileManager.default.removeItem(at: url) }
        draft.video = nil
        videoSeconds = nil
    }

    // MARK: Try this first

    /// For a tenant's first tap on Send: true when there's something worth
    /// trying first (shown in `troubleshooting`); false means send now.
    func shouldTryFirst() async -> Bool {
        guard isTenantReporting, !hasTroubleshot, let troubleshooter else { return false }
        hasTroubleshot = true
        isCheckingFirst = true
        defer { isCheckingFirst = false }
        troubleshooting = await troubleshooter.suggestions(for: draft)
        return troubleshooting != nil
    }

    // MARK: Submit

    /// The new ticket on success; nil with `errorMessage` set on failure.
    func submit() async -> MaintenanceTicket? {
        guard canSubmit else { return nil }
        isSubmitting = true
        defer { isSubmitting = false }
        errorMessage = nil

        do {
            let ticket = try await maintenance.create(draft)
            await analytics.track(.maintenanceTicketCreated(priority: draft.priority.title.lowercased()))
            await sync.publishLocalChange(.maintenanceRequests)
            return ticket
        } catch {
            errorMessage = (error as? AppError ?? .unknown).errorDescription
            return nil
        }
    }
}
