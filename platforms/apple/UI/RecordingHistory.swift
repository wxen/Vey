// SPDX-License-Identifier: MIT
import Combine
import SwiftUI

/// A direct link only opens that recording. In particular, a private take
/// must never cause the history directory to be enumerated.
@MainActor struct RecordingHistory: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    private let clip: VoiceClip?
    private let preview: String
    private let onUse: ((VoiceClip, String) -> Bool)?
    private let onDelete: ((VoiceClip) -> Void)?
    @State private var scope: RecordingScope?
    @State private var items: [VoiceClip]?
    @State private var path = [String]()
    @State private var refresh = 0
    @State private var failed = false

    init(
        clip: VoiceClip? = nil, onUse: ((VoiceClip, String) -> Bool)? = nil,
        onDelete: ((VoiceClip) -> Void)? = nil, preview: String = ""
    ) {
        self.preview = clip == nil ? "" : preview
        self.clip = clip
        self.onUse = onUse
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack(path: $path) {
            if let scope, scope == RecordingScope(app), scope.allows(clip) {
                if let clip {
                    detail(clip, scope: scope)
                } else {
                    history
                        .navigationDestination(for: String.self) { id in
                            if let selected = items?.first(where: { $0.id == id }) {
                                detail(selected, scope: scope)
                            }
                        }
                        .task(id: refresh) { await load(scope) }
                }
            }
        }
        #if os(macOS)
            .frame(width: 540, height: 560)
        #endif
        .privacySensitive()
        .opacity(scene == .active ? 1 : 0)
        .accessibilityHidden(scene != .active)
        .disabled(scene != .active)
        .onAppear {
            let initial = RecordingScope(app)
            guard initial.allows(clip) else { dismiss(); return }
            scope = initial
        }
        .onChange(of: RecordingScope(app)) { _, _ in dismiss() }
        .onChange(of: scene) { _, value in
            if value == .background && clip?.temporary == true { dismiss() }
            if value == .active { refresh &+= 1 }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: Notification.Name("vey.recordingsChanged"))
                .receive(on: DispatchQueue.main)
        ) { _ in
            if clip?.temporary != true { refresh &+= 1 }
        }
    }

    private var history: some View {
        List {
            if let items {
                ForEach(items) { item in
                    NavigationLink(value: item.id) {
                        RecordingLabel(clip: item)
                    }
                    .accessibilityIdentifier("recording-row")
                }
            }
        }
        .overlay {
            if failed {
                ContentUnavailableView {
                    Label(L("Couldn’t load recordings."), systemImage: "exclamationmark.triangle")
                } actions: {
                    Button(L("Try again")) { refresh &+= 1 }
                }
            } else if let items, items.isEmpty {
                ContentUnavailableView(L("No recordings"), systemImage: "waveform")
            } else if items == nil {
                ProgressView()
            }
        }
        .navigationTitle(L("Dictation recordings"))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) { dismiss() }
            }
        }
    }

    private func load(_ original: RecordingScope) async {
        guard clip == nil, !original.privateChat, original == RecordingScope(app) else { return }
        let result = try? await RecordingLibrary.shared.recordings()
        guard !Task.isCancelled, original == RecordingScope(app) else { return }
        failed = result == nil
        items = result
        if let id = path.last, result?.contains(where: { $0.id == id }) != true { path.removeAll() }
    }

    private func detail(_ item: VoiceClip, scope: RecordingScope) -> some View {
        RecordingDetail(
            app: app, scope: scope, clip: item, refresh: refresh,
            preview: item.id == clip?.id ? preview : "", onUse: onUse, done: { dismiss() },
            removed: { removed in
                onDelete?(removed)
                if clip != nil {
                    dismiss()
                } else {
                    if path.last == removed.id { path.removeAll() }
                    items?.removeAll { $0.id == removed.id }
                }
            }
        )
        .id(item.id)
    }
}

private func recordingTime(_ seconds: Double) -> String {
    let tenths = Int(min(3600, max(0, seconds)) * 10)
    return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
}

private struct RecordingLabel: View {
    let clip: VoiceClip

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(clip.created, format: .dateTime.year().month().day().hour().minute().second())
                .font(.body.weight(.medium))
            HStack(spacing: 8) {
                Label(recordingTime(clip.seconds), systemImage: "waveform").monospacedDigit()
                Text(Int64(clip.bytes), format: .byteCount(style: .file))
            }
            .font(.subheadline).foregroundStyle(.secondary)
            if clip.partial {
                Label(L("Recording may be incomplete"), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor private struct RecordingDetail: View {
    @Environment(Session.self) private var app
    @Environment(\.scenePhase) private var scene
    @State private var speech: RecordedSpeech
    @State private var language: String
    @State private var confirmingDelete = false
    @State private var copied = false
    private let refresh: Int
    private let onUse: ((VoiceClip, String) -> Bool)?
    private let done: () -> Void
    private let removed: (VoiceClip) -> Void

    init(
        app: Session, scope: RecordingScope, clip: VoiceClip, refresh: Int, preview: String,
        onUse: ((VoiceClip, String) -> Bool)?, done: @escaping () -> Void, removed: @escaping (VoiceClip) -> Void
    ) {
        _speech = State(initialValue: RecordedSpeech(clip: clip, scope: scope, app: app, preview: preview))
        _language = State(initialValue: RecordedSpeech.selectedLanguage(clip.language))
        self.refresh = refresh
        self.onUse = onUse
        self.done = done
        self.removed = removed
    }

    var body: some View {
        Form {
            Section {
                RecordingLabel(clip: speech.clip)
                if speech.available { RecordingPlayback(speech: speech) }
            }
            if speech.available { recognition }
            if let message = speech.message {
                Section { Text(message).font(.callout).foregroundStyle(.red) }
            }
            if speech.transcript != nil { editor }
            if speech.available { deletion }
        }
        .formStyle(.grouped)
        .privacySensitive()
        .navigationTitle(L("Recording"))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) {
                    speech.close(); done()
                }
                .disabled(speech.phase == .deleting)
            }
        }
        .interactiveDismissDisabled(speech.phase == .deleting)
        .onAppear { speech.open() }
        .task(id: refresh) { await speech.verify() }
        .onChange(of: scene) { _, value in
            if value == .background || (value != .active && !speech.busy) { speech.stop() }
        }
        .onChange(of: speech.transcript) { _, _ in copied = false }
        .onDisappear { speech.close() }
    }

    private var recognition: some View {
        Section {
            Picker(L("Language"), selection: $language) {
                Text(L("App language")).tag("auto")
                Text(verbatim: "普通话").tag("zh-CN")
                Text(verbatim: "粵語").tag("zh-HK")
                Text(verbatim: "English").tag("en-US")
                Text(verbatim: "日本語").tag("ja-JP")
            }
            .disabled(speech.busy)
            .accessibilityIdentifier("recording-language")
            if speech.phase == .recognizing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(L("Transcribing…"))
                    Spacer()
                    Button(L("Cancel")) { speech.stop() }.buttonStyle(.borderless)
                }
            } else {
                Button(L("Retry with system speech recognition"), systemImage: "waveform") {
                    speech.retry(language: language)
                }
                .disabled(speech.busy)
                .accessibilityIdentifier("recording-retry-local")
                if let destination = RecordingDestination.selected(app, clip: speech.clip) {
                    retryService(destination).disabled(speech.busy)
                } else if app.prefs.speechMode == "remote", !speech.clip.temporary, !app.localChatOnly {
                    Text(
                        L(
                            "To upload a recording, select a file transcription service. Flux only accepts live audio."
                        )
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L("Transcription"))
        }
    }

    private func retryService(_ target: RecordingDestination) -> some View {
        let local = target.service.directLocalTranscription
        return Button {
            speech.retry(language: language, destination: target)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(local ? L("Retry with the local service") : L("Upload and retry"),
                      systemImage: local ? "waveform.circle" : "arrow.up.circle")
                Text(verbatim: target.endpoint + " · " + target.service.model)
                    .font(.callout).foregroundStyle(.primary)
                    .lineLimit(nil)
                if let proxy = target.proxy {
                    Text(verbatim: L("Proxy") + " · " + proxy.name).font(.caption).foregroundStyle(.secondary)
                }
                if local {
                    Text(L("The service at this local address receives the audio. Its settings determine any further processing."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(L("This service will receive the recording and may charge for this request."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if MediaEngine.transcriptionLanguage(
                    model: target.service.model, language: RecordedSpeech.language(language)) == nil
                {
                    Text(L("The service chooses the language. The selection above applies to system recognition."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recording-retry-upload")
    }

    private var editor: some View {
        let showingPrevious = speech.showingPrevious
        return Section {
            if let previous = speech.previousLabel {
                Picker(L("Transcript"), selection: Binding(
                    get: { speech.showingPrevious }, set: { speech.showPrevious($0) }
                )) {
                    Text(previous).tag(true)
                    Text(L("Retry result")).tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(speech.busy)
                .accessibilityIdentifier("recording-transcript-version")
            }
            if speech.unconfirmed {
                Label(L("Partial text. Check it before using it."), systemImage: "info.circle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("partial-dictation-warning")
            }
            TextEditor(text: Binding(get: { speech.transcript ?? "" }, set: { text in
                if showingPrevious == speech.showingPrevious { speech.edit(text) }
            }))
                .frame(minHeight: 100, maxHeight: 230)
                .disabled(speech.busy)
                .accessibilityLabel(L("Transcript"))
                .accessibilityIdentifier("recording-transcript")
            HStack {
                Button(L(copied ? "Copied" : "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc") {
                    Platform.copy(speech.words)
                    copied = true
                }
                if let onUse {
                    Spacer()
                    Button(L("Use in draft"), systemImage: "square.and.pencil") {
                        speech.use(onUse, done: done)
                    }
                    .disabled(speech.busy)
                    .accessibilityIdentifier("recording-use")
                }
            }
            .buttonStyle(.borderless)
            .disabled(speech.words.isEmpty)
        } header: {
            Text(L("Transcript"))
        } footer: {
            Text(L("Closing this view clears the transcript. Copy any text you want to keep."))
        }
    }

    private var deletion: some View {
        Section {
            Button(role: .destructive) {
                speech.stop()
                confirmingDelete = true
            } label: {
                Label(L("Delete recording"), systemImage: "trash")
            }
            .disabled(speech.phase == .deleting || speech.phase == .applying)
            .accessibilityIdentifier("recording-delete")
            .confirmationDialog(
                L("Delete this recording?"), isPresented: $confirmingDelete, titleVisibility: .visible
            ) {
                Button(L("Delete"), role: .destructive) { speech.delete(removed: removed) }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("The audio will be removed from this device. Drafts and messages will stay as they are."))
            }
        }
    }
}

// Isolate the playback clock from route validation and the text editor.
@MainActor private struct RecordingPlayback: View {
    let speech: RecordedSpeech

    var body: some View {
        VStack(spacing: 10) {
            ProgressView(value: speech.elapsed, total: speech.clip.seconds)
                .accessibilityLabel(L("Playback position"))
                .accessibilityValue(recordingTime(speech.elapsed))
            HStack {
                let playing = speech.phase == .playing
                let label = playing ? "Pause" : speech.phase == .paused ? "Resume" : "Play"
                Button(L(label), systemImage: playing ? "pause.fill" : "play.fill") { speech.togglePlayback() }
                    .accessibilityIdentifier("recording-play")
                    .disabled(speech.phase == .opening)
                Button(L("Stop"), systemImage: "stop.fill") { speech.stop() }
                    .disabled(speech.phase == .idle)
                Spacer()
                Text(verbatim: recordingTime(speech.elapsed)).monospacedDigit().foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .disabled(speech.busy)
    }
}

/// This shortcut is deliberately independent of history. Hiding it never
/// deletes a regular recording. A temporary clip exists only for this draft.
struct RecentDictation: View {
    let clip: VoiceClip
    let issue: String?
    let inspect: () -> Void
    let hide: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var validating: UInt64 = 0

    var body: some View {
        HStack(spacing: 6) {
            Button(action: inspect) {
                HStack(spacing: 9) {
                    Image(systemName: "play.circle.fill").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(clip.temporary ? L("Temporary audio") : L("Recording saved on this device"))
                            .font(.caption.weight(.semibold))
                        if let problem = issue ?? (clip.partial ? L("Recording may be incomplete") : nil) {
                            Text(problem).font(.caption).lineLimit(2)
                        }
                        Text(String(format: "%.1f s", clip.seconds) + " · " + L("Listen or transcribe again"))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 42)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("last-dictation")
            Button(action: hide) {
                Image(systemName: "xmark").foregroundStyle(.secondary)
                    .frame(width: 40, height: 42).contentShape(Rectangle())
            }
            .accessibilityLabel(clip.temporary ? L("Discard") : L("Hide recording shortcut"))
            .accessibilityIdentifier("hide-recording-shortcut")
        }
        .buttonStyle(.plain)
        .padding(.leading, 10).padding(.vertical, 4)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
        .opacity(phase == .active ? 1 : 0)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("vey.recordingsChanged"))
            .receive(on: DispatchQueue.main)) { _ in
                if !clip.temporary { validating &+= 1 }
            }
        .task(id: validating) {
            guard validating != 0 else { return }
            if (try? await RecordingLibrary.shared.file(for: clip)) == nil && !Task.isCancelled {
                hide()
            }
        }
    }
}
