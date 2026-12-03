//
//  ShowingLiveActivity.swift
//  PurrpertyWidgets
//
//  The showing Live Activity: which listing, when, how many are booked and
//  how many have arrived, on the Lock Screen and in the Dynamic Island.
//  Counts only, never visitor names. The app starts it from the showing.
//

import ActivityKit
import WidgetKit
import SwiftUI

struct ShowingLiveActivity: Widget {

    private static let link = URL(string: "rentos://properties/showings")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShowingAttributes.self) { context in
            ShowingLockScreen(context: context)
                .padding(16)
                .activityBackgroundTint(nil)
                .widgetURL(Self.link)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Showing", systemImage: "key.horizontal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.brand)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ShowingTime(state: context.state)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text(people(context.state, kind: context.attributes.kind))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "key.horizontal.fill")
                    .foregroundStyle(Color.brand)
            } compactTrailing: {
                Text("\(context.state.arrived)/\(context.state.booked)")
                    .monospacedDigit()
                    .foregroundStyle(Color.brand)
                    .accessibilityLabel("\(context.state.arrived) of \(context.state.booked) arrived")
            } minimal: {
                Image(systemName: "key.horizontal.fill")
                    .foregroundStyle(Color.brand)
            }
            .widgetURL(Self.link)
        }
    }
}

/// "2 of 3 here · Group viewing", or "1 booked · One-on-one" before it starts.
private func people(_ state: ShowingAttributes.ContentState, kind: String) -> String {
    let count = state.startsAt <= .now
        ? "\(state.arrived) of \(state.booked) here"
        : (state.booked == 1 ? "1 booked" : "\(state.booked) booked")
    return "\(count) · \(kind)"
}

private struct ShowingLockScreen: View {
    let context: ActivityViewContext<ShowingAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "key.horizontal.fill")
                .font(.title2)
                .foregroundStyle(Color.brand)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(context.attributes.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(people(context.state, kind: context.attributes.kind))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ShowingTime(state: context.state)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.trailing)
                .frame(width: 116, alignment: .trailing)
        }
    }
}

/// "In 1 hr, 5 min" before it starts, then "Until 6:30 PM".
private struct ShowingTime: View {
    let state: ShowingAttributes.ContentState

    var body: some View {
        if state.startsAt > .now {
            VStack(alignment: .trailing, spacing: 0) {
                Text(state.startsAt, style: .relative)
                    .monospacedDigit()
                Text(state.startsAt, format: .dateTime.hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if state.endsAt > .now {
            VStack(alignment: .trailing, spacing: 0) {
                Text("On now")
                    .foregroundStyle(Color.brand)
                Text("Until \(PropertyTime.time(state.endsAt))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Done")
                .foregroundStyle(.green)
        }
    }
}

#Preview("Lock Screen", as: .content, using: ShowingAttributes(
    slotID: "s1", title: "1-bedroom in Harbourfront", kind: "Group viewing"
)) {
    ShowingLiveActivity()
} contentStates: {
    ShowingAttributes.ContentState(startsAt: .now.addingTimeInterval(3600), endsAt: .now.addingTimeInterval(5400), booked: 3, arrived: 0)
    ShowingAttributes.ContentState(startsAt: .now.addingTimeInterval(-600), endsAt: .now.addingTimeInterval(1800), booked: 3, arrived: 2)
}
