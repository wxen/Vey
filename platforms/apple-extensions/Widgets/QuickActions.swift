// SPDX-License-Identifier: MIT
import SwiftUI
import WidgetKit

private struct QuickEntry: TimelineEntry {
    let date = Date()
}

/// Fixed shortcuts. No network calls, user data or periodic refreshes.
private struct QuickTimeline: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntry { QuickEntry() }
    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) {
        completion(QuickEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        completion(Timeline(entries: [QuickEntry()], policy: .never))
    }
}

private struct HomeActions: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if family == .systemMedium {
                VeyMediumWidget().widgetURL(VeyWidgetAction.open.url)
            } else {
                VeySmallWidget().widgetURL(VeyWidgetAction.new.url)
            }
        }
        .containerBackground(for: .widget) { VeyWidgetPaper() }
    }
}

struct VeyHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: VeyWidgetAction.scheme + ".home", provider: QuickTimeline()) { _ in
            HomeActions()
        }
        .configurationDisplayName("Quick actions")
        .description("Start a draft, open voice chat or search your conversations.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct LockAction: View {
    @Environment(\.widgetFamily) private var family
    let action: VeyWidgetAction
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(action.label, systemImage: action.symbol)
            case .accessoryRectangular:
                HStack(spacing: 9) {
                    Image(systemName: action.symbol).font(.title2).widgetAccentable()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: VeyWidgetAction.title).font(.caption).foregroundStyle(.secondary)
                        Text(action.label).font(.headline)
                    }.lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    if action == .open {
                        VeyScriptMark().frame(width: 29, height: 23)
                    } else {
                        Image(systemName: action.symbol).font(.title3.weight(.medium))
                    }
                }
                .widgetAccentable()
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(action.url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(action.label))
        .accessibilityHint(Text(action.hint))
    }
}

protocol VeyLockShortcut { static var action: VeyWidgetAction { get } }
enum OpenShortcut: VeyLockShortcut { static let action = VeyWidgetAction.open }
enum DraftShortcut: VeyLockShortcut { static let action = VeyWidgetAction.new }
enum TalkShortcut: VeyLockShortcut { static let action = VeyWidgetAction.voice }
enum SearchShortcut: VeyLockShortcut { static let action = VeyWidgetAction.search }

struct VeyLockWidget<Shortcut: VeyLockShortcut>: Widget {
    private var action: VeyWidgetAction { Shortcut.action }
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: VeyWidgetAction.scheme + ".lock." + action.rawValue,
            provider: QuickTimeline()
        ) { _ in
            LockAction(action: action)
        }
        .configurationDisplayName(Text(action.label))
        .description(Text(action.hint))
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
