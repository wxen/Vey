// SPDX-License-Identifier: MIT
import SwiftUI

@MainActor
struct VoiceTurnsView: View {
    @Environment(Session.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let call: VoiceTurns
    @State private var selection = TurnSelection()
    @State private var hold = false
    @State private var pressing = false
    @State private var pressID = UUID()
    @State private var discard = false
    @State private var startError: String?
    @State private var owner: String?
    @State private var revision: UInt64?
    @GestureState private var touching = false

    private var chats: [Service] {
        let models = app.chatPreferences.ordered(.chat, preferred: app.selected?.id ?? app.prefs.selectedChat)
            .filter(app.prefs.configured)
        if app.localChatOnly {
            return models.filter { $0.isLocalChat && $0.id == app.selected?.id }
        }
        return models
    }
    private var localOnly: Bool { app.localChatOnly || selectedChat?.isLocalChat == true }
    private var deviceOnly: Bool { app.current.privateMode || localOnly }
    private var inputs: [Service] { deviceOnly ? [] : app.prefs.ordered(.transcription).filter(app.prefs.configured) }
    private var outputs: [Service] { deviceOnly ? [] : app.prefs.ordered(.speech).filter(app.prefs.configured) }
    private var selectedChat: Service? { chats.first { $0.id == selection.chatID } }
    private var selectedInput: Service? {
        guard case .service(let id) = selection.input else { return nil }
        return inputs.first { $0.id == id }
    }
    private var selectedOutput: Service? {
        guard case .service(let id) = selection.output else { return nil }
        return outputs.first { $0.id == id }
    }
    private var canInterrupt: Bool { call.stage == .answering || call.stage == .speaking }
    private var usesHold: Bool { hold && !voiceOver }
    private var services: [Service] { chats + inputs + outputs }

    var body: some View {
        Group {
            if call.active { conversation } else { configuration }
        }
        .onAppear {
            hold = app.prefs.voiceGesture == "hold"
            selection.input = .onDevice(quality: app.prefs.onDeviceSpeechQuality)
        }
        .onChange(of: services, initial: true) { old, new in
            if call.active, old != new { stop() }
            if selectedChat == nil { selection.chatID = chats.first?.id ?? "" }
            if case .service = selection.input, selectedInput == nil {
                selection.input = .onDevice(quality: true)
            }
            if case .service = selection.output, selectedOutput == nil { selection.output = .system }
        }
        .onChange(of: app.voiceBoundary.revision) { _, _ in stop() }
        .onChange(of: app.prefs.confirmEveryTime) { _, _ in if call.active { stop() } }
        .onChange(of: app.current.privateMode) { _, _ in if call.active { stop() } }
        .onChange(of: app.prefs.proxies) { _, _ in if call.active { stop() } }
        .onChange(of: selection) { _, _ in startError = nil }
        .onChange(of: touching) { _, down in
            // A cancelled gesture (for example an OS interruption) has no onEnded.
            if !down && pressing {
                let finishedPress = pressID
                Task { @MainActor in
                    await Task.yield()
                    guard finishedPress == pressID, !touching, pressing else { return }
                    cancelTurn()
                }
            }
        }
        .onDisappear { stop() }
    }

    private var configuration: some View {
        Form {
            Section {
                Label(L("One turn at a time"), systemImage: "arrow.left.arrow.right")
                    .font(.headline)
                Text(
                    L(
                        "Speak, send the transcript, then listen to the reply. This mode uses a chat model and does not listen while it speaks."
                    )
                )
                .font(.callout).foregroundStyle(.secondary)
            }
            if chats.isEmpty {
                Section {
                    Text(L("Add a chat model in Services to use voice turns."))
                    Destination(.services)
                }
            } else {
                Section {
                    Picker(
                        L("Chat model"),
                        selection: Binding(
                            get: { selectedChat?.id ?? chats.first?.id ?? "" },
                            set: { selection.chatID = $0 }
                        )
                    ) {
                        ForEach(chats) { service in Text(service.title).tag(service.id) }
                    }
                    Picker(L("Transcription"), selection: $selection.input) {
                        Text(L("On device · Quality")).tag(TurnInput.onDevice(quality: true))
                        Text(L("On device · Performance")).tag(TurnInput.onDevice(quality: false))
                        ForEach(inputs) { service in Text(service.title).tag(TurnInput.service(service.id)) }
                    }
                    Picker(L("Spoken replies"), selection: $selection.output) {
                        Text(L("System voice")).tag(TurnOutput.system)
                        Text(L("Text only")).tag(TurnOutput.text)
                        ForEach(outputs) { service in Text(service.title).tag(TurnOutput.service(service.id)) }
                    }
                    if !voiceOver { Toggle(L("Hold to speak"), isOn: $hold) }
                    Destination(.services)
                } header: {
                    Text(L("Call settings"))
                }
                Section {
                    if app.localChatOnly {
                        Text(
                            L(
                                "Local voice turns use on-device dictation and the system voice. Live services are off for this chat."
                            )
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    }
                    if let service = selectedChat {
                        endpoint(service, label: L("Call text"), icon: "text.bubble")
                    }
                    if let service = selectedInput {
                        endpoint(service, label: L("Microphone audio"), icon: "mic")
                        if service.model.hasPrefix("flux-") {
                            Text(
                                L(
                                    "Audio streams while you speak. Discarding a turn cannot retract audio already sent."
                                )
                            )
                            .foregroundStyle(.secondary).font(.caption)
                        } else {
                            Text(L("The recorded clip is uploaded when you finish a turn."))
                                .foregroundStyle(.secondary).font(.caption)
                        }
                    }
                    if let service = selectedOutput {
                        endpoint(service, label: L("Reply text"), icon: "speaker.wave.2")
                    }
                } header: {
                    Text(L("Where your data goes"))
                } footer: {
                    Text(
                        L(
                            "The chat model receives text from this call only. Up to six exchanges stay in memory until you end the call."
                        ))
                }
                if let startError {
                    Section { Text(startError).foregroundStyle(.red).font(.callout) }
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            if !chats.isEmpty {
                Button(L("Start voice turns"), systemImage: "phone.fill") { start() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .tint(app.prefs.theme.actionColor)
                    .disabled(selectedChat == nil)
                    .padding(.vertical, 12).frame(maxWidth: .infinity)
                    .background(.bar)
                    .accessibilityIdentifier("turns-start")
            }
        }
    }

    private func endpoint(_ service: Service, label: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label, systemImage: icon).font(.subheadline.weight(.medium))
            Text(
                [service.model, URL(string: service.baseURL)?.host ?? ""].filter { !$0.isEmpty }
                    .joined(separator: " · ")
            )
            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if let profile = app.prefs.proxies.first(where: { $0.id == service.proxyID }) {
                Text(profile.name).font(.caption).foregroundStyle(.secondary)
                if service.directOnProxyAuth {
                    Text(L("Direct requests can disclose your source IP.")).font(.caption)
                }
            }
        }
    }

    private var conversation: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.title).foregroundStyle(app.prefs.theme.actionColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Voice turns")).font(.headline)
                    Text(selectedChat?.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button(L("End call"), systemImage: "phone.down.fill") { stop() }
                    .buttonStyle(.bordered).tint(.red).accessibilityIdentifier("turns-end")
            }
            if selectedInput != nil || selectedOutput != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let input = selectedInput {
                        Label(
                            L("Microphone audio") + " · " + (URL(string: input.baseURL)?.host ?? input.title),
                            systemImage: "mic")
                    }
                    if let output = selectedOutput {
                        Label(
                            L("Reply text") + " · " + (URL(string: output.baseURL)?.host ?? output.title),
                            systemImage: "speaker.wave.2")
                    }
                }.font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 17) {
                        ForEach(call.history) { exchange in
                            line(L("You"), text: exchange.question)
                            line("Vey", text: exchange.answer)
                        }
                        if call.stage == .reviewing {
                            if let chat = selectedChat {
                                endpoint(chat, label: L("Call text"), icon: "text.bubble")
                            }
                            TextField(
                                L("Review transcription"),
                                text: Binding(get: { call.question }, set: { call.edit($0) }), axis: .vertical
                            )
                            .lineLimit(2...6).textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("turns-review-text")
                        } else if !call.question.isEmpty {
                            line(L("You"), text: call.question)
                        }
                        if !call.answer.isEmpty { line("Vey", text: call.answer) }
                        if !call.draft.isEmpty { line(L("You"), text: call.draft) }
                        if call.stage != .reviewing, call.history.isEmpty, call.draft.isEmpty,
                            call.question.isEmpty
                        {
                            VStack(spacing: 14) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 44, weight: .medium))
                                    .symbolEffect(
                                        .variableColor.iterative, options: .repeating,
                                        isActive: !reduceMotion && call.stage == .listening
                                    )
                                    .foregroundStyle(app.prefs.theme.actionColor)
                                    .accessibilityHidden(true)
                                Text(
                                    L(
                                        "The microphone is off between turns. You can interrupt a reply at any time."
                                    )
                                )
                                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity).padding(.vertical, 20)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: call.stage) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
                .onChange(of: call.answer) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
                .onChange(of: call.draft) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
            }
            if let issue = call.feedback { Text(issue).font(.callout).foregroundStyle(.red) }
            controls
        }
        .frame(maxWidth: 640)
        .padding(20)
        .privacySensitive()
    }

    private func line(_ source: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(text).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var guidance: String {
        if discard { return L("Release to discard") }
        switch call.stage {
        case .idle: return ""
        case .ready:
            if call.needsReview {
                return usesHold
                    ? L("Release to review. Slide up to discard.") : L("Tap to speak. Tap again to review.")
            }
            return usesHold ? L("Release to send. Slide up to discard.") : L("Tap to speak. Tap again to send.")
        case .preparing: return L("Preparing…")
        case .held:
            if call.needsReview { return usesHold ? L("Release to review") : L("Review transcription") }
            return usesHold ? L("Release to send") : L("Ready to send")
        case .listening: return call.streamingInput ? L("Streaming microphone audio…") : L("Listening…")
        case .transcribing: return L("Transcribing…")
        case .reviewing: return L("Check the transcript before sending it to the chat model.")
        case .answering: return call.answer.isEmpty ? L("Waiting for a reply…") : L("Replying…")
        case .speaking: return L("Reading the reply…")
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text(guidance).font(.callout).foregroundStyle(discard ? .red : .secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                if call.stage == .reviewing {
                    Button(L("Allow and send"), systemImage: "paperplane.fill") { call.confirm() }
                        .disabled(call.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("turns-confirm")
                } else if usesHold {
                    holdButton
                } else {
                    Button {
                        switch call.stage {
                        case .ready, .answering, .speaking: call.listen()
                        case .held, .listening: call.finishInput()
                        default: break
                        }
                    } label: {
                        Label(
                            L(
                                call.stage == .listening || call.stage == .held
                                    ? (call.needsReview ? "Review transcription" : "Send turn") : "Speak"),
                            systemImage: call.stage == .listening || call.stage == .held
                                ? "arrow.up" : "mic.fill"
                        )
                        .frame(minWidth: 100)
                    }
                    .disabled(call.stage == .preparing || call.stage == .transcribing)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .tint(app.prefs.theme.actionColor)
                    .accessibilityIdentifier("turns-toggle-microphone")
                }
                if call.stage != .ready && !pressing {
                    Button {
                        cancelTurn()
                    } label: {
                        Label(
                            L(canInterrupt ? "Interrupt" : "Discard"),
                            systemImage: canInterrupt ? "stop.fill" : "xmark")
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("turns-cancel")
                }
            }
            if call.stage == .ready, !call.history.isEmpty {
                Button(L("Use transcript")) {
                    guard owner == app.current.id, revision == app.voiceBoundary.revision,
                        call.active, call.stage == .ready, !call.history.isEmpty
                    else { return }
                    let text = call.history.map { L("You") + "\n" + $0.question + "\n\nVey\n" + $0.answer }
                        .joined(separator: "\n\n")
                    app.draft += (app.draft.isEmpty ? "" : "\n\n") + text
                    stop()
                    dismiss()
                }
                .font(.callout)
            }
        }
    }

    private var holdButton: some View {
        Label(
            L(
                discard
                    ? "Release to discard"
                    : pressing ? (call.needsReview ? "Release to review" : "Release to send") : "Hold to speak"),
            systemImage: "mic.fill"
        )
        .lineLimit(2).multilineTextAlignment(.center)
        .font(.headline).padding(.horizontal, 19).frame(minHeight: 48)
        .foregroundStyle(discard ? Color.white : app.prefs.theme.resolvedAccent(dark: scheme == .dark).foreground.color)
        .background(discard ? Color.red : app.prefs.theme.actionColor, in: Capsule())
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { gesture in
                    if !pressing {
                        guard call.stage == .ready || canInterrupt else { return }
                        pressID = UUID()
                        pressing = true
                        call.listen()
                    }
                    discard = gesture.translation.height < -55
                }
                .onEnded { gesture in
                    guard pressing else { return }
                    pressing = false
                    if discard || gesture.translation.height < -55 {
                        call.interrupt()
                    } else {
                        call.finishInput()
                    }
                    discard = false
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("turns-hold")
    }

    private func start() {
        do {
            guard selectedChat != nil else { throw VeyFault.noProvider }
            let plan = try selection.plan(
                in: app.chatPreferences, privateChat: app.current.privateMode, localOnly: app.localChatOnly)
            VoiceReader.shared.stop()
            startError = nil
            owner = app.current.id
            revision = app.voiceBoundary.revision
            call.start(plan, boundary: app.voiceBoundary)
        } catch { startError = describe(error) }
    }

    private func cancelTurn() {
        pressing = false
        discard = false
        call.interrupt()
    }

    private func stop() {
        owner = nil
        revision = nil
        pressID = UUID()
        pressing = false
        discard = false
        call.end()
    }
}
