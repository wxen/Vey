// SPDX-License-Identifier: MIT
import SwiftUI

/// The editor may travel by the keyboard's entire height. Only the movement
/// between the finger's two screen coordinates can change the release action.
struct DictationHold: Equatable {
    struct Owner: Equatable {
        let thread: String
        let epoch: String
        let revision: UInt64
    }

    enum Release { case ignore, tap, discard, finish, interrupt }
    static let slop: CGFloat = 14
    static let slide: CGFloat = 55

    let id = UUID()
    let owner: Owner
    let origin: CGPoint
    private(set) var active = false
    private(set) var discard = false
    private(set) var moved = false

    /// Keep the contact disarmed until its real lift, even if a route or a
    /// conversation changes back while the same finger is still down.
    mutating func invalidate() {
        active = false
        moved = true
        discard = false
    }

    mutating func activate(for current: Owner) -> Bool {
        guard !active, !moved, current == owner else { return false }
        active = true
        return true
    }

    /// Only a crossing into discard gets feedback, never every drag sample.
    mutating func move(to point: CGPoint) -> Bool {
        guard active else {
            if !nearOrigin(point) { moved = true }
            return false
        }
        let wasDiscard = discard
        discard = point.y < origin.y - Self.slide
        return discard && !wasDiscard
    }

    func release(at point: CGPoint, valid: Bool, preparing: Bool) -> Release {
        guard valid else { return active ? .interrupt : .ignore }
        guard active else { return !moved && nearOrigin(point) ? .tap : .ignore }
        return preparing || point.y < origin.y - Self.slide ? .discard : .finish
    }

    private func nearOrigin(_ point: CGPoint) -> Bool {
        hypot(point.x - origin.x, point.y - origin.y) <= Self.slop
    }
}

@MainActor @Observable
final class DictationFinger {
    var y: CGFloat = 0
}

/// Pass an anchor, not the meter readings, through the chat layout. Only the
/// status view observes those readings and the recognizer's tentative text.
enum DictationOverlay: PreferenceKey {
    struct Presentation {
        let bounds: Anchor<CGRect>
        let mic: Dictation
        let finger: DictationFinger?
        let discard: Bool
    }

    static var defaultValue: Presentation? { nil }
    static func reduce(value: inout Presentation?, nextValue: () -> Presentation?) {
        if let next = nextValue() { value = next }
    }

    struct Placement {
        let top: CGFloat
        let height: CGFloat
        let belowFinger: Bool
    }

    static func placement(
        height: CGFloat, composerTop: CGFloat, fingerY: CGFloat?, compactHeight: CGFloat = 42
    ) -> Placement {
        let limit = max(0, height - 4)
        let minimum = min(limit, compactHeight)
        let aboveComposer = composerTop - 10
        let aboveFinger = fingerY.map { $0 - 40 } ?? limit
        // At the top edge, clamping the status above a raised finger would
        // hide the discard decision behind the finger. Use the free side.
        if let fingerY, aboveFinger < minimum, limit - fingerY - 40 > aboveFinger {
            let top = min(limit - minimum, max(0, fingerY + 40))
            let bottom = min(limit, max(top + minimum, aboveComposer))
            return Placement(top: top, height: bottom - top, belowFinger: true)
        }
        let bottom = min(limit, max(minimum, min(aboveComposer, aboveFinger)))
        return Placement(top: 0, height: bottom, belowFinger: false)
    }
}

struct DictationHUD: View {
    let presentation: DictationOverlay.Presentation
    let reduceMotion: Bool
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 20

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy[presentation.bounds]
            let fingerY = presentation.finger.map { $0.y - proxy.frame(in: .global).minY }
            let region = DictationOverlay.placement(
                height: proxy.size.height, composerTop: bounds.minY, fingerY: fingerY,
                compactHeight: max(42, lineHeight + 22))
            DictationStatus(
                mic: presentation.mic, holding: presentation.finger != nil, discard: presentation.discard,
                reduceMotion: reduceMotion
            )
            .frame(maxWidth: min(386, max(0, proxy.size.width - 24)))
            .frame(width: proxy.size.width, height: region.height, alignment: region.belowFinger ? .top : .bottom)
            .offset(y: region.top)
        }
    }
}

enum DictationSignal: Equatable {
    case waiting, stalled, quiet, listening

    init(hasFrames: Bool, stalled: Bool, level: Double) {
        // Relative to the capture meter's -60...0 dBFS range. Low input is
        // different from having no frames, and neither implies recognized speech.
        if stalled {
            self = .stalled
        } else if !hasFrames {
            self = .waiting
        } else if level < 0.12 {
            self = .quiet
        } else {
            self = .listening
        }
    }

    var label: String {
        switch self {
        case .waiting: L("Waiting for audio…")
        case .stalled: L("No audio input")
        case .quiet: L("Recording · Quiet input")
        case .listening: L("Recording…")
        }
    }

    static func segments(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int((min(1, max(0, value)) * 12).rounded(.up))
    }

    static func elapsed(_ seconds: Double) -> String {
        let whole = seconds.isFinite ? Int(min(86_400, max(0, seconds))) : 0
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

struct DictationStatus: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.colorScheme) private var scheme
    let mic: Dictation
    let holding: Bool
    let discard: Bool
    let reduceMotion: Bool
    @State private var quietSince: Double?

    private var capturing: Bool { mic.recording && !mic.releasePending }
    private var discarding: Bool { discard && !mic.preparing }
    private var receiving: Bool { capturing && mic.meter.hasFrames && !mic.meter.stalled }
    var nearingLimit: Bool { receiving && mic.meter.seconds >= 50 }
    private var signal: DictationSignal {
        DictationSignal(hasFrames: mic.meter.hasFrames, stalled: mic.meter.stalled, level: mic.meter.level)
    }
    var title: String {
        if discarding { return L("Release to discard") }
        if mic.preparing { return L("Preparing…") }
        if mic.transcribing { return L("Transcribing…") }
        if mic.interruptedWhileHolding { return L("Recording interrupted.") }
        if mic.releasePending { return mic.limited ? L("Paused at 55 seconds") : L("Recording stopped") }
        // Brief gaps between syllables should not flash a low-input warning.
        if signal == .quiet, let quietSince, mic.meter.seconds - quietSince < 0.45 {
            return L("Recording…")
        }
        return signal.label
    }
    private var symbol: String {
        if discarding { return "trash.fill" }
        if mic.preparing { return "mic" }
        if mic.transcribing { return "text.bubble" }
        if mic.releasePending { return "pause.fill" }
        return signal == .stalled ? "mic.slash" : receiving ? "mic.fill" : "mic"
    }
    private var warning: Bool {
        discarding || mic.interruptedWhileHolding || mic.meter.writeFailed
            || (capturing && (mic.meter.liveState == .disconnected || signal == .stalled))
    }
    private var ink: Color {
        if warning {
            return scheme == .dark
                ? Color(red: 1, green: 0.53, blue: 0.51) : Color(red: 0.73, green: 0.09, blue: 0.12)
        }
        return .primary
    }
    var detail: String {
        if mic.preparing { return "" }
        if discarding { return L("Slide back to keep") }
        if mic.meter.writeFailed { return L("Recording may be incomplete") }
        if mic.meter.liveState == .disconnected && receiving {
            return L("Live transcription stopped. Audio is still being recorded on this device.")
        }
        if mic.meter.liveState == .connecting && receiving {
            return L("Recording locally while connecting…")
        }
        if !mic.partial.isEmpty { return mic.partial }
        if mic.limited && mic.transcribing { return L("Paused at 55 seconds") }
        if mic.fileMode && receiving { return L("Text appears after you finish") }
        return ""
    }
    var guidance: String {
        guard holding, !discarding else { return "" }
        if mic.preparing { return L("Release to cancel") }
        return L("Release to keep · Slide up to discard")
    }

    var body: some View {
        let time = DictationSignal.elapsed(mic.meter.seconds) + (nearingLimit ? " / 0:55" : "")
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 6) {
                summary(time)
                if !detail.isEmpty {
                    Text(verbatim: detail).font(.callout).lineLimit(2).truncationMode(.head)
                        .foregroundStyle(mic.meter.writeFailed ? ink : Color.primary)
                }
                if !guidance.isEmpty {
                    Text(verbatim: guidance).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, 12).fixedSize(horizontal: false, vertical: true)
            summary(time, compact: true).padding(.vertical, 8)
        }
        .padding(.horizontal, 15)
        .foregroundStyle(Color.primary)
        .background(.background, in: shape)
        .overlay { shape.strokeBorder(warning ? ink : Color.primary.opacity(0.14), lineWidth: warning ? 1.5 : 1) }
        .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.14), radius: 12, y: 4)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: discarding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(
            Text(verbatim: [time, detail, guidance].filter { !$0.isEmpty }.joined(separator: ". "))
        )
        .accessibilityIdentifier("dictation-status")
        .privacySensitive()
        .onChange(of: signal) { previous, next in
            quietSince = previous == .listening && next == .quiet ? mic.meter.seconds : nil
            if voiceOver && capturing && next == .stalled {
                AccessibilityNotification.Announcement(L("No audio input")).post()
            }
        }
        .onChange(of: mic.meter.writeFailed) { _, failed in
            if voiceOver && failed {
                AccessibilityNotification.Announcement(L("Recording may be incomplete")).post()
            }
        }
        .onChange(of: mic.startedPulse) { _, _ in
            if voiceOver && receiving { AccessibilityNotification.Announcement(title).post() }
        }
        .onChange(of: nearingLimit) { _, near in
            if voiceOver && near {
                AccessibilityNotification.Announcement(L("Recording stops at 55 seconds.")).post()
            }
        }
        .onChange(of: mic.stoppedPulse) { _, _ in
            if voiceOver && mic.transcribing { AccessibilityNotification.Announcement(L("Transcribing…")).post() }
        }
    }

    private func summary(_ time: String, compact: Bool = false) -> some View {
        // On narrow screens or at large text sizes the timer and meter can
        // wrap together. In a single row, prioritize the release decision.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                statusLabel
                Spacer(minLength: 0)
                readings(time)
            }
            if compact {
                statusLabel
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    statusLabel
                    readings(time)
                }
            }
        }
    }

    private var statusLabel: some View {
        HStack(spacing: 9) {
            if mic.transcribing && !reduceMotion {
                ProgressView().controlSize(.small).frame(minWidth: 17)
            } else {
                Image(systemName: symbol).font(.subheadline.weight(.semibold))
                    .foregroundStyle(receiving && !warning ? Color.red : ink)
                    .frame(minWidth: 17)
            }
            Text(verbatim: title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
        }
    }

    private func readings(_ time: String) -> some View {
        HStack(spacing: 9) {
            if capturing {
                DictationLevels(
                    level: signal == .stalled ? 0 : mic.meter.level,
                    peak: signal == .stalled ? 0 : mic.meter.peak
                )
                .frame(minWidth: 36, maxWidth: 70, minHeight: 20, maxHeight: 20)
            }
            Text(verbatim: time).font(.subheadline.monospacedDigit().weight(.semibold)).fixedSize()
        }
    }
}

private struct DictationLevels: View {
    let level: Double
    let peak: Double

    var body: some View {
        // Each segment is a fixed threshold. Empty input lights no segments.
        // The small peak mark reflects the actual maximum of this recording.
        Canvas { context, size in
            guard size.width > 0 else { return }
            let step = size.width / 12
            let width = min(3.5, step * 0.7)
            let filled = DictationSignal.segments(level)
            let marker = DictationSignal.segments(peak) - 1
            for index in 0..<12 {
                let active = index < filled
                let high = index == marker
                let height: CGFloat = high ? size.height : size.height * 0.73
                let rect = CGRect(
                    x: (CGFloat(index) + 0.5) * step - width / 2, y: (size.height - height) / 2,
                    width: width, height: height)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: width / 2),
                    with: .color(.primary.opacity(active ? 0.95 : high ? 0.5 : 0.15)))
            }
        }
        .accessibilityHidden(true)
    }
}
