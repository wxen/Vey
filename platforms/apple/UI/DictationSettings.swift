// SPDX-License-Identifier: MIT
import SwiftUI

struct DictationLanguageHint: View {
    let liveNova: Bool
    @Environment(Session.self) private var app
    var body: some View {
        Group {
            if app.current.privateMode || app.localChatOnly {
                Text(L("This chat uses only on-device recognition."))
            } else if let service = app.prefs.ordered(.transcription).first {
                let language = Dictation.language(app.prefs.voiceLanguage, app: Language.code)
                if liveNova || service.model.hasPrefix("flux-") {
                    Text(L("Streaming sends audio as you speak. Discarding cannot recall audio already sent."))
                    if !liveNova && language.hasPrefix("zh") && !service.model.hasPrefix("flux-general-multi-v1.5") {
                        Text(L("Check Chinese support for this streaming model. You can also choose on-device recognition or a compatible file service."))
                    }
                } else if service.directLocalTranscription
                    && MediaEngine.transcriptionLanguage(model: service.model, language: language) == nil {
                    Text(L("After recording, the local service receives the audio and chooses the recognition language."))
                } else if let code = MediaEngine.transcriptionLanguage(model: service.model, language: language) {
                    Text(L("Audio is sent after recording. Recognition language") + " · " + code)
                } else {
                    Text(L("Audio is sent after recording. The service chooses the recognition language."))
                }
            } else {
                Text(L("Add a transcription service or choose on-device recognition."))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct DictationStorageSettings: View {
    @Environment(Session.self) private var app
    @State private var showHistory = false
    var body: some View {
        Section {
            Button {
                showHistory = true
            } label: {
                Label(L("Dictation recordings"), systemImage: "waveform")
            }
            .accessibilityIdentifier("open-recording-library")
            .disabled(app.current.privateMode || app.voiceBoundary.dictating)
            .sheet(isPresented: $showHistory) { RecordingHistory() }
            NavigationLink {
                RecordingRetentionEditor(minutes: app.prefs.dictationRetentionMinutes)
            } label: {
                LabeledContent(L("Keep recordings"), value: RecordingPeriod.label(app.prefs.dictationRetentionMinutes))
            }.accessibilityIdentifier("recording-retention")
        } footer: {
            Text(L("Regular dictation stays on this device, including failed transcriptions. Recordings are excluded from sync and backups. Discarded takes and temporary chats are not added to the list."))
        }
    }
}

enum RecordingPeriod {
    static func quantity(_ minutes: Int) -> (Int, Int) {
        guard minutes > 0 else { return (1, 1440) }
        for scale in [1440, 60] where minutes.isMultiple(of: scale) { return (minutes / scale, scale) }
        return (minutes, 1)
    }
    static func label(_ minutes: Int) -> String {
        guard minutes > 0 else { return L("Until I delete them") }
        let (value, unit) = quantity(minutes)
        return "\(value) " + (unit == 1440 ? L("days") : unit == 60 ? L("hours") : L("minutes"))
    }

    static func duration(_ amount: String, scale: Int) -> Int? {
        guard [1, 60, 1440].contains(scale), let count = Int(amount), count > 0 else { return nil }
        let (value, overflow) = count.multipliedReportingOverflow(by: scale)
        return overflow ? nil : value
    }
}

private struct RecordingRetentionEditor: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var automatic: Bool
    @State private var amount: String
    @State private var unit: Int
    @State private var confirm = false
    init(minutes: Int) {
        let (quantity, scale) = RecordingPeriod.quantity(minutes)
        _automatic = State(initialValue: minutes > 0)
        _amount = State(initialValue: String(quantity))
        _unit = State(initialValue: scale)
    }
    private var result: Int? { automatic ? RecordingPeriod.duration(amount, scale: unit) : 0 }
    private func apply(_ value: Int) {
        app.prefs.dictationRetentionMinutes = value
        dismiss()
    }
    var body: some View {
        Form {
            Section {
                Toggle(L("Delete older recordings automatically"), isOn: $automatic)
                    .accessibilityIdentifier("recording-cleanup")
                if automatic {
                    TextField(L("Keep for"), text: $amount)
                        #if os(iOS)
                            .keyboardType(.numberPad)
                        #endif
                        .accessibilityIdentifier("recording-duration")
                    Picker(L("Unit"), selection: $unit) {
                        Text(L("minutes")).tag(1)
                        Text(L("hours")).tag(60)
                        Text(L("days")).tag(1440)
                    }
                    if result == nil { Text(L("Enter a positive whole number.")).foregroundStyle(.secondary) }
                }
            } footer: {
                Text(automatic
                    ? L("The time runs from recording. Older audio is removed while Vey is open or the next time it opens. Chat text is unchanged.")
                    : L("Recordings stay on this device until you delete them."))
            }
            Button(L("Save")) {
                guard let minutes = result else { return }
                let old = app.prefs.dictationRetentionMinutes
                if minutes > 0 && (old <= 0 || minutes < old) { confirm = true }
                else { apply(minutes) }
            }.disabled(result == nil).accessibilityIdentifier("save-recording-retention")
        }
        .formStyle(.grouped)
        .navigationTitle(L("Keep recordings"))
        .confirmationDialog(L("Delete recordings older than this limit?"), isPresented: $confirm,
                            titleVisibility: .visible) {
            if let minutes = result, minutes > 0 {
                Button(L("Apply and delete older recordings"), role: .destructive) { apply(minutes) }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(RecordingPeriod.label(result ?? 0) + " · " + L("This also applies to existing recordings. Deletion cannot be undone."))
        }
    }
}

struct DictationMaintenance: ViewModifier {
    @Environment(Session.self) private var app
    @Environment(\.scenePhase) private var phase
    let minutes: Int
    func body(content: Content) -> some View {
        content.task(id: phase == .active ? max(0, minutes) : -1) {
            guard phase == .active else { return }
            do {
                while !Task.isCancelled {
                    guard let delay = try await RecordingLibrary.shared.maintain(minutes: minutes) else { break }
                    try await Task.sleep(for: .seconds(delay), tolerance: .seconds(1))
                }
            } catch is CancellationError { return }
              catch {
                if !Task.isCancelled { app.error = L("Couldn’t check local recording storage. Review your recordings and try again.") }
              }
        }
    }
}
