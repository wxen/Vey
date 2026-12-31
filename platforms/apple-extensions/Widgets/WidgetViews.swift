// SPDX-License-Identifier: MIT
import SwiftUI
import WidgetKit

extension VeyWidgetAction {
    var symbol: String {
        switch self {
        case .open: "bubble.left"
        case .new: "square.and.pencil"
        case .voice: "waveform"
        case .search: "magnifyingglass"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .open: "Open Vey"
        case .new: "New chat"
        case .voice: "Voice chat"
        case .search: "Search"
        }
    }

    var hint: LocalizedStringKey {
        switch self {
        case .open: "Return to Vey."
        case .new: "Open a blank draft."
        case .voice: "Open the voice panel without starting a call."
        case .search: "Find a previous conversation."
        }
    }
}

extension VeyLivePhase {
    var symbol: String {
        switch self {
        case .preparing: "ellipsis.bubble"
        case .connecting: "antenna.radiowaves.left.and.right"
        case .waiting: "clock"
        case .approval: "hand.tap"
        case .researching: "doc.text.magnifyingglass"
        case .tools: "wrench.and.screwdriver"
        case .responding: "text.alignleft"
        case .media: "photo.on.rectangle"
        case .finished: "checkmark.circle.fill"
        case .stopped: "stop.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .preparing: "Preparing"
        case .connecting: "Connecting"
        case .waiting: "Waiting for reply text"
        case .approval: "Needs your approval"
        case .researching: "Researching"
        case .tools: "Using a tool"
        case .responding: "Writing a reply"
        case .media: "Creating media"
        case .finished: "Complete"
        case .stopped: "Stopped"
        case .failed: "Could not finish"
        }
    }
}

struct VeyWidgetPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let night = scheme == .dark
        LinearGradient(
            colors: night
                ? [Color(red: 0.097, green: 0.097, blue: 0.11), Color(red: 0.17, green: 0.15, blue: 0.15)]
                : [Color(red: 1, green: 0.995, blue: 0.981), Color(red: 0.972, green: 0.948, blue: 0.92)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct VeyWidgetHighlight: View {
    @Environment(\.colorScheme) private var scheme
    let icon: String
    var body: some View {
        let tint =
            scheme == .dark
            ? Color(red: 1, green: 0.59, blue: 0.44) : Color(red: 0.78, green: 0.24, blue: 0.11)
        Image(systemName: icon)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(tint)
            .widgetAccentable()
            .frame(width: 45, height: 45)
            .background(tint.opacity(0.12), in: Circle())
    }
}

struct VeySmallWidget: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                VeyScriptMark()
                    .frame(width: 50, height: 39)
                    .accessibilityHidden(true)
                Spacer(minLength: 3)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 3)
            Image(systemName: VeyWidgetAction.new.symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(
                    scheme == .dark
                        ? Color(red: 1, green: 0.59, blue: 0.44)
                        : Color(red: 0.78, green: 0.24, blue: 0.11)
                )
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(VeyWidgetAction.new.label)
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(VeyWidgetAction.new.hint))
    }
}

struct VeyMediumWidget: View {
    private let actions: [VeyWidgetAction] = [.new, .voice, .search]
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                VeyScriptMark().frame(width: 29, height: 23)
                Text(verbatim: VeyWidgetAction.title)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 6)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(VeyWidgetAction.open.label))
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ForEach(actions, id: \.rawValue) { action in
                    Link(destination: action.url) {
                        VStack(spacing: 7) {
                            if action == .voice {
                                VeyWidgetHighlight(icon: action.symbol)
                            } else {
                                Image(systemName: action.symbol)
                                    .font(.system(size: 21, weight: .medium))
                                    .frame(width: 45, height: 45)
                                    .background(.primary.opacity(0.065), in: Circle())
                            }
                            Text(action.label)
                                .font(.system(.subheadline, design: .rounded, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(action.label))
                    .accessibilityHint(Text(action.hint))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct VeyProgressRow: View {
    let phase: VeyLivePhase
    let stale: Bool
    var body: some View {
        HStack(spacing: 14) {
            VeyScriptMark()
                .frame(width: 39, height: 31)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: VeyWidgetAction.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(stale ? LocalizedStringKey("Open Vey to check progress") : phase.label)
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .minimumScaleFactor(0.78)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: stale ? "clock" : phase.symbol)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 38, height: 38)
                .background(.primary.opacity(0.07), in: Circle())
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}
