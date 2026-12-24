// SPDX-License-Identifier: MIT
import ActivityKit
import SwiftUI
import WidgetKit

struct VeyActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VeyActivityAttributes.self) { context in
            VeyProgressRow(phase: context.state.phase, stale: context.isStale)
                .activityBackgroundTint(Color(uiColor: .secondarySystemGroupedBackground))
                .activitySystemActionForegroundColor(.primary)
                .widgetURL(VeyWidgetAction.open.url)
        } dynamicIsland: { context in
            let phase = context.state.phase
            let label = context.isStale ? LocalizedStringKey("Open Vey to check progress") : phase.label
            let icon = context.isStale ? "clock" : phase.symbol
            let highlight = Color(red: 1, green: 0.61, blue: 0.46)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        VeyScriptMark().frame(width: 25, height: 20).accessibilityHidden(true)
                        Text(verbatim: VeyWidgetAction.title).font(.headline)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                        .accessibilityLabel(Text(VeyWidgetAction.open.label))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 11) {
                        Image(systemName: icon).foregroundStyle(highlight)
                            .accessibilityHidden(true)
                        Text(label).font(.system(.body, design: .rounded, weight: .medium))
                            .lineLimit(2).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 5)
                }
            } compactLeading: {
                VeyScriptMark().frame(width: 23, height: 18)
                    .accessibilityLabel(Text(verbatim: VeyWidgetAction.title))
            } compactTrailing: {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(highlight)
                    .accessibilityLabel(Text(label))
            } minimal: {
                Image(systemName: icon).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(highlight)
                    .accessibilityLabel(Text(label))
            }
            .keylineTint(highlight)
            .widgetURL(VeyWidgetAction.open.url)
        }
    }
}
