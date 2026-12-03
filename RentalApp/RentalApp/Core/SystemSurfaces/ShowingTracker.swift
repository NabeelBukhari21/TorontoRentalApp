//
//  ShowingTracker.swift
//  RentalApp (Purrperty)
//
//  System Surfaces — Today's viewing on the Lock Screen and in the
//  Dynamic Island (Live Activity), and a reminder 30 minutes before each
//  viewing someone booked.
//
//  Both are opt-in from the showing ("Show on Lock Screen", "Remind
//  me"), which is when notification permission is asked for (playbook §7).
//  Reminders are scheduled on this device, so they work without push.
//

import ActivityKit
import Foundation
import Observation
import OSLog
import UserNotifications

@MainActor
@Observable
final class ShowingTracker {

    static let shared = ShowingTracker()

    /// Slot ids with a running Live Activity.
    private(set) var trackedSlotIDs: Set<String> = []
    /// Slot ids with a pending reminder.
    private(set) var remindedSlotIDs: Set<String> = []

    private init() {}

    var canShowLiveActivities: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Reads what's actually running and pending, so the toggles match.
    func refresh() async {
        trackedSlotIDs = Set(Activity<ShowingAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map(\.attributes.slotID))
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        remindedSlotIDs = Set(pending.compactMap { Self.slotID(fromReminder: $0.identifier) })
    }

    // MARK: Live Activity

    /// The activity can run up to 8 hours; offer it from 6 hours before.
    static func canTrack(_ slot: Domain.ShowingSlot, now: Date = .now) -> Bool {
        slot.status == .open && slot.endsAt > now && slot.startsAt.timeIntervalSince(now) < 6 * 3600
    }

    func track(_ slot: Domain.ShowingSlot, title: String, bookings: [Domain.ShowingBooking]) async -> Bool {
        guard canShowLiveActivities, Self.canTrack(slot) else { return false }
        let content = ActivityContent(state: Self.state(slot, bookings), staleDate: slot.endsAt.addingTimeInterval(30 * 60))
        if let existing = activity(for: slot.id.description) {
            await existing.update(content)
            trackedSlotIDs.insert(slot.id.description)
            return true
        }
        do {
            _ = try Activity.request(
                attributes: ShowingAttributes(slotID: slot.id.description, title: title,
                                              kind: slot.isGroup ? "Group viewing" : "One-on-one"),
                content: content)
            trackedSlotIDs.insert(slot.id.description)
            return true
        } catch {
            AppLog.app.failure("Couldn't start the showing Live Activity", error: error)
            return false
        }
    }

    /// Keeps a running activity in step: a check-in, a cancellation.
    func changed(_ slot: Domain.ShowingSlot, bookings: [Domain.ShowingBooking]) async {
        guard let activity = activity(for: slot.id.description) else { return }
        if slot.status != .open {
            await stopTracking(slot.id.description)
            await cancelReminder(slot.id.description)
            return
        }
        await activity.update(ActivityContent(state: Self.state(slot, bookings), staleDate: slot.endsAt.addingTimeInterval(30 * 60)))
    }

    func stopTracking(_ slotID: String) async {
        await activity(for: slotID)?.end(nil, dismissalPolicy: .immediate)
        trackedSlotIDs.remove(slotID)
    }

    private func activity(for slotID: String) -> Activity<ShowingAttributes>? {
        Activity<ShowingAttributes>.activities.first { $0.attributes.slotID == slotID }
    }

    private static func state(_ slot: Domain.ShowingSlot, _ bookings: [Domain.ShowingBooking]) -> ShowingAttributes.ContentState {
        let mine = bookings.filter { $0.slotID == slot.id }
        return .init(startsAt: slot.startsAt, endsAt: slot.endsAt,
                     booked: mine.filter { $0.status == .booked || $0.status == .attended }.count,
                     arrived: mine.filter { $0.status == .attended }.count)
    }

    // MARK: Reminder

    static let reminderLead: TimeInterval = 30 * 60

    func remind(_ slot: Domain.ShowingSlot, title: String, booked: Int) async -> Bool {
        let fireDate = slot.startsAt.addingTimeInterval(-Self.reminderLead)
        guard slot.status == .open, fireDate > .now, await requestNotificationPermission() else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Showing in 30 minutes"
        content.body = "\(title) at \(PropertyTime.time(slot.startsAt)) · \(booked == 1 ? "1 person" : "\(booked) people") booked."
        content.sound = .default
        content.threadIdentifier = "showings"
        content.userInfo = ["deep_link": DeepLink.showings?.absoluteString ?? ""]

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let request = UNNotificationRequest(
            identifier: Self.reminderIdentifier(slot.id.description), content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        do {
            try await UNUserNotificationCenter.current().add(request)
            remindedSlotIDs.insert(slot.id.description)
            return true
        } catch {
            AppLog.app.failure("Couldn't schedule the showing reminder", error: error)
            return false
        }
    }

    func cancelReminder(_ slotID: String) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.reminderIdentifier(slotID)])
        remindedSlotIDs.remove(slotID)
    }

    private func requestNotificationPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied: return false
        @unknown default: return false
        }
    }

    private static let reminderPrefix = "showing-"
    private static func reminderIdentifier(_ slotID: String) -> String { reminderPrefix + slotID }
    private static func slotID(fromReminder identifier: String) -> String? {
        identifier.hasPrefix(reminderPrefix) ? String(identifier.dropFirst(reminderPrefix.count)) : nil
    }
}
