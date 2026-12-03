//
//  ShowingRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Showings on the demo backend. Each seeded live listing
//  gets a few times: one later today (so the Live Activity has something
//  to show), one past with a check-in and a no-show, and two ahead.
//  The rules match the server's (showing_slot_guard): occupied units only
//  once the tenancy is ending, 8 a.m. to 8 p.m.; no overbooking.
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryShowingRepository: ShowingRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "showings.slots") private var savedSlots: [Domain.ShowingSlot] = []
    @ObservationIgnored @WorkspaceLocal(saved: "showings.bookings") private var savedBookings: [Domain.ShowingBooking] = []
    @ObservationIgnored @WorkspaceLocal(saved: "showings.seededFor") private var seededFor: [String] = []
    private let listings: ListingRepositoryProtocol
    private let leads: LeadRepositoryProtocol

    init(listings: ListingRepositoryProtocol, leads: LeadRepositoryProtocol) {
        self.listings = listings
        self.leads = leads
    }

    func slots(listingID: String?) async throws -> [Domain.ShowingSlot] {
        try await SimulatedLatency.wait(.list)
        await seedIfNeeded()
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        return savedSlots
            .filter { (listingID == nil || $0.listingID.description == listingID) && $0.endsAt > weekAgo }
            .sorted { $0.startsAt < $1.startsAt }
    }

    func bookings(slotIDs: [String]) async throws -> [Domain.ShowingBooking] {
        try await SimulatedLatency.wait(.list)
        let ids = Set(slotIDs)
        return savedBookings.filter { ids.contains($0.slotID.description) }.sorted { $0.createdAt < $1.createdAt }
    }

    func occupancy(listingID: String) async throws -> ShowingOccupancy? {
        guard let listing = try await listings.listings().first(where: { $0.id.description == listingID }) else {
            throw AppError.notFound("Listing")
        }
        return Self.occupancy(unitID: listing.unitID, in: FakeBackend.shared)
    }

    func addSlot(_ new: NewShowingSlot) async throws -> Domain.ShowingSlot {
        try await SimulatedLatency.wait(.write)
        guard let listing = try await listings.listings().first(where: { $0.id.description == new.listingID }) else {
            throw AppError.notFound("Listing")
        }
        guard listing.status.isOpen else { throw AppError.validation("This listing is closed.") }
        guard (1...30).contains(new.capacity) else { throw AppError.validation("A viewing holds 1 to 30 people.") }
        let occupied = Self.occupancy(unitID: listing.unitID, in: FakeBackend.shared) != nil
        if let problem = OntarioTenancyRules.showingProblem(start: new.startsAt, end: new.endsAt,
                                                             occupied: occupied, tenancyEnding: new.tenancyEnding) {
            throw AppError.validation(problem)
        }
        let slot = Domain.ShowingSlot(
            id: .init(), organizationID: listing.organizationID, listingID: listing.id,
            startsAt: new.startsAt, endsAt: new.endsAt, capacity: new.capacity, status: .open,
            visitorNote: new.visitorNote?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank,
            occupied: occupied, tenancyEnding: new.tenancyEnding, tenantInformedAt: nil,
            createdAt: .now, updatedAt: .now)
        savedSlots.append(slot)
        return slot
    }

    func cancelSlot(id: String) async throws -> Domain.ShowingSlot {
        try await SimulatedLatency.wait(.write)
        guard let index = savedSlots.firstIndex(where: { $0.id.description == id }) else { throw AppError.notFound("Showing") }
        savedSlots[index].status = .cancelled
        savedSlots[index].updatedAt = .now
        for i in savedBookings.indices where savedBookings[i].slotID.description == id && savedBookings[i].status == .booked {
            savedBookings[i].status = .cancelled
            savedBookings[i].updatedAt = .now
        }
        return savedSlots[index]
    }

    func markTenantInformed(slotIDs: [String]) async throws {
        try await SimulatedLatency.wait(.write)
        let ids = Set(slotIDs)
        for i in savedSlots.indices where ids.contains(savedSlots[i].id.description) {
            savedSlots[i].tenantInformedAt = .now
        }
    }

    func book(slotID: String, leadID: String?, name: String, email: String?, phone: String?) async throws -> Domain.ShowingBooking {
        try await SimulatedLatency.wait(.write)
        guard let slot = savedSlots.first(where: { $0.id.description == slotID }) else { throw AppError.notFound("Showing") }
        guard slot.status == .open else { throw AppError.validation("That time was cancelled.") }
        let taken = savedBookings.filter { $0.slotID == slot.id && $0.status == .booked }.count
        guard taken < slot.capacity else { throw AppError.validation("That time is full.") }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError.validation("Add their name.") }
        let booking = Domain.ShowingBooking(
            id: .init(), organizationID: slot.organizationID, slotID: slot.id,
            leadID: leadID.map { .init(stringLiteral: $0) }, name: name,
            email: email?.nilIfBlank, phone: phone?.nilIfBlank, status: .booked,
            checkedInAt: nil, remindedAt: nil, createdAt: .now, updatedAt: .now)
        savedBookings.append(booking)
        if let leadID, let lead = try? await leads.leads(listingID: nil).first(where: { $0.id.description == leadID }),
           lead.status == .new || lead.status == .contacted {
            _ = try? await leads.setStatus(.showing, note: lead.statusNote, leadID: leadID)
        }
        return booking
    }

    func setBookingStatus(_ status: Domain.ShowingBooking.Status, bookingID: String) async throws -> Domain.ShowingBooking {
        try await SimulatedLatency.wait(.write)
        guard let index = savedBookings.firstIndex(where: { $0.id.description == bookingID }) else {
            throw AppError.notFound("Booking")
        }
        if status == .booked, savedBookings[index].status != .booked {
            guard let slot = savedSlots.first(where: { $0.id == savedBookings[index].slotID }), slot.status == .open,
                  savedBookings.filter({ $0.slotID == slot.id && $0.status == .booked }).count < slot.capacity else {
                throw AppError.validation("That time is full.")
            }
        }
        savedBookings[index].status = status
        savedBookings[index].checkedInAt = status == .attended ? (savedBookings[index].checkedInAt ?? .now) : nil
        savedBookings[index].updatedAt = .now
        return savedBookings[index]
    }

    func viewingsInMyHome() async throws -> [Domain.ShowingSlot] {
        try await SimulatedLatency.wait(.list)
        let backend = FakeBackend.shared
        guard let tenant = InMemoryTenantPortalRepository.demoTenant(in: backend),
              let lease = backend.activeLease(for: tenant.id) else { return [] }
        let mine = Set(try await listings.listings().filter { $0.unitID == lease.unitID }.map(\.id))
        return savedSlots
            .filter { mine.contains($0.listingID) && $0.occupied && $0.status == .open && $0.endsAt > .now }
            .sorted { $0.startsAt < $1.startsAt }
    }

    // MARK: Helpers

    static func occupancy(unitID: Domain.Identifier<Domain.Unit>, in backend: FakeBackend) -> ShowingOccupancy? {
        guard let lease = backend.leases.first(where: { $0.unitID == unitID && $0.status.isCurrent }),
              let tenant = backend.tenants.first(where: { $0.id == lease.primaryTenantID }) else { return nil }
        return ShowingOccupancy(tenantID: tenant.id.description, tenantName: tenant.fullName, leaseEnds: lease.term.end)
    }

    // MARK: Demo seed

    private func seedIfNeeded() async {
        guard FakeBackend.workspace == .demo, let all = try? await listings.listings() else { return }
        let calendar = PropertyTime.calendar
        let today = calendar.startOfDay(for: .now)
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        // Later today: the next whole hour at least an hour out, but not
        // past 7 p.m.
        let soon = calendar.date(byAdding: .hour, value: 2, to: .now) ?? .now
        let todayStart = calendar.date(bySettingHour: min(19, calendar.component(.hour, from: soon)), minute: 0, second: 0, of: today) ?? soon

        for (position, listing) in all.filter({ $0.status == .live }).enumerated()
        where !seededFor.contains(listing.id.description) {
            seededFor.append(listing.id.description)
            let people = (try? await leads.leads(listingID: listing.id.description)) ?? []
            func slot(_ start: Date, minutes: Int, capacity: Int, note: String?) -> Domain.ShowingSlot {
                Domain.ShowingSlot(
                    id: .init(), organizationID: listing.organizationID, listingID: listing.id,
                    startsAt: start, endsAt: start.addingTimeInterval(Double(minutes) * 60), capacity: capacity,
                    status: .open, visitorNote: note, occupied: false, tenancyEnding: false, tenantInformedAt: nil,
                    createdAt: .now.addingTimeInterval(-3 * 86_400), updatedAt: .now)
            }
            func seat(_ slot: Domain.ShowingSlot, _ lead: Domain.Lead?, fallback: String, status: Domain.ShowingBooking.Status) {
                savedBookings.append(Domain.ShowingBooking(
                    id: .init(), organizationID: slot.organizationID, slotID: slot.id, leadID: lead?.id,
                    name: lead?.name ?? fallback, email: lead?.email, phone: lead?.phone, status: status,
                    checkedInAt: status == .attended ? slot.startsAt.addingTimeInterval(4 * 60) : nil, remindedAt: nil,
                    createdAt: slot.createdAt, updatedAt: slot.createdAt))
            }
            let note = "Buzz the unit number at the side door. I'll meet you in the lobby."
            let past = slot(at(-2, 18), minutes: 30, capacity: 1, note: note)
            let ahead = slot(at(1 + position, 18, 30), minutes: 30, capacity: 1, note: note)
            let openHouse = slot(at(3 + position, 11), minutes: 60, capacity: 6, note: "Open house. Shoes off at the door, please.")
            savedSlots += [past, ahead, openHouse]
            seat(past, nil, fallback: "Alex Moreau", status: .noShow)
            seat(openHouse, people.dropFirst().first, fallback: "Dana Lee", status: .booked)
            seat(openHouse, nil, fallback: "Chris Patel", status: .booked)
            if position == 0 {
                let todaySlot = slot(todayStart, minutes: 30, capacity: 2, note: note)
                savedSlots.append(todaySlot)
                seat(todaySlot, people.first, fallback: "Sam Ito", status: .booked)
            } else {
                seat(ahead, people.first, fallback: "Sam Ito", status: .booked)
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
