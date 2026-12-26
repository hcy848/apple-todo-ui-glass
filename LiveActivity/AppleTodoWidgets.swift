import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AppleTodoWidgets: WidgetBundle {
    var body: some Widget { FocusLiveWidget() }
}

struct FocusLiveWidget: Widget {
    private let mint = Color(red: 0.82, green: 0.95, blue: 0.63)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            // Lock Screen: elapsed time is the visual anchor, followed by task and state.
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    LiveClock(state: context.state)
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(context.state.label)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(context.state.waiting ? .orange : context.state.start == nil ? .secondary : mint)
                            .frame(width: 6, height: 6)
                        Text(statusText(context.state))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: context.state.resting ? "cup.and.saucer.fill" : "timer")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(mint)
                    .frame(width: 54, height: 54)
                    .background(.white.opacity(0.10), in: Circle())
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.10, green: 0.15, blue: 0.13).opacity(0.92))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "appletodo://focus"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: context.state.resting ? "cup.and.saucer.fill" : "timer")
                            .font(.title3)
                            .foregroundStyle(mint)
                        Text(context.state.resting ? "休息中" : "专注中")
                            .font(.caption2.weight(.medium))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveClock(state: context.state)
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .frame(minWidth: 92, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack {
                            Text(context.state.label).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text(statusText(context.state)).font(.caption).foregroundStyle(.secondary)
                        }
                        if let start = context.state.start, let end = context.state.end, start < end {
                            ProgressView(timerInterval: start...end, countsDown: false)
                                .tint(mint)
                        }
                    }
                    .padding(.top, 3)
                }
            } compactLeading: {
                Image(systemName: context.state.start == nil ? "pause.fill" : context.state.resting ? "cup.and.saucer.fill" : "timer")
                    .foregroundStyle(mint)
            } compactTrailing: {
                LiveClock(state: context.state)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 48)
            } minimal: {
                Image(systemName: context.state.start == nil ? "pause.fill" : "timer")
                    .foregroundStyle(mint)
            }
            .widgetURL(URL(string: "appletodo://focus"))
            .keylineTint(mint)
        }
    }

    private func statusText(_ state: FocusActivity.ContentState) -> String {
        if state.waiting { return "待开始" }
        if state.start == nil { return "已暂停" }
        return state.resting ? "休息中" : "专注中"
    }
}

private struct LiveClock: View {
    var state: FocusActivity.ContentState

    var body: some View {
        Group {
            if let start = state.start, let end = state.end, start < end {
                Text(timerInterval: start...end, countsDown: false, showsHours: false)
            } else {
                Text(clock(state.frozen))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .multilineTextAlignment(.trailing)
    }

    private func clock(_ seconds: Int) -> String {
        let value = max(0, seconds)
        return value >= 3600
            ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
            : String(format: "%d:%02d", value / 60, value % 60)
    }
}
