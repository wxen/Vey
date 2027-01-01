import SwiftUI
import PhotosUI

struct ThemePage: View {
    @Environment(Session.self) var app
    @Environment(\.colorScheme) private var scheme
    @State private var item: PhotosPickerItem?
    @State private var icon = Platform.icon
    #if os(iOS)
        @Environment(\.scenePhase) private var scene
        @State private var permitsIconChange = UIApplication.shared.supportsAlternateIcons
    #endif
    @State private var importFile = false
    @State private var changePending = false
    var body: some View {
        @Bindable var app = app
        let theme = app.prefs.theme
        Form {
            Section {
                VStack(alignment: .trailing, spacing: 16) {
                    Text(L("Your messages will look like this."))
                        .font(.system(size: theme.textSize, design: theme.design))
                        .foregroundStyle(theme.background(in: scheme).foreground.color)
                        .padding(.horizontal, 15).padding(.vertical, 12)
                        .background(
                            theme.tintedMessages
                                ? theme.actionColor.opacity(0.18)
                                : theme.background(in: scheme).foreground.color.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: theme.radius))
                    HStack {
                        Image(systemName: "plus")
                        Text(L("Message Vey")).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "arrow.up.circle.fill").font(.title).foregroundStyle(theme.actionColor)
                    }.padding(13).chatSurface(theme, radius: theme.radius + 3)
                }.padding(15).background(theme.background(in: scheme).color, in: RoundedRectangle(cornerRadius: 21))
            }
            #if os(iOS)
                if permitsIconChange && UIApplication.shared.supportsAlternateIcons {
                    Section(L("App icon")) {
                        HStack {
                            ForEach(["Script", "Fold", "Bloom"], id: \.self) { name in
                                Button {
                                    guard !changePending, icon != name else { return }
                                    guard UIApplication.shared.supportsAlternateIcons else {
                                        permitsIconChange = false
                                        icon = "Script"
                                        return
                                    }
                                    changePending = true
                                    UIApplication.shared.setAlternateIconName(name == "Script" ? nil : name) {
                                        error in
                                        Task { @MainActor in
                                            defer { changePending = false }
                                            for attempt in 0...3 {
                                                if attempt > 0 { try? await Task.sleep(nanoseconds: 180_000_000) }
                                                icon = Platform.icon
                                                if icon == name { app.syncVersion += 1; return }
                                            }
                                            let fault = error as NSError?
                                            let retry = fault?.domain == NSPOSIXErrorDomain && fault?.code == 35
                                            app.error = L(
                                                retry
                                                    ? "The system is busy. Try changing the icon later."
                                                    : "The system did not confirm this icon. Reopen Vey to check it."
                                            )
                                        }
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        Image("Preview" + name).resizable().scaledToFit().frame(
                                            width: 64, height: 64
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 15))
                                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.primary.opacity(0.09)))
                                        Text(L(name)).font(.caption)
                                        Image(systemName: icon == name ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(icon == name ? theme.actionColor : Color.secondary)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 6)
                                }.buttonStyle(.plain).accessibilityIdentifier("icon-" + name)
                                    .accessibilityValue(icon == name ? L("Selected") : L("Not selected"))
                            }
                        }
                    }
                }
            #endif
            Section(L("Appearance")) {
                Picker(L("Mode"), selection: $app.prefs.theme.appearance) {
                    ForEach(ChatTheme.Appearance.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag($0) }
                }.pickerStyle(.segmented)
                Picker(L("Surface"), selection: $app.prefs.theme.surface) {
                    Text(L("Liquid Glass")).tag(ChatTheme.Surface.glass)
                    Text(L("Matte")).tag(ChatTheme.Surface.matte)
                    Text(L("Solid")).tag(ChatTheme.Surface.flat)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("Accent"))
                    HStack(spacing: 2) {
                        ForEach([0, 0x2466d7, 0x078178, 0xad6144, 0xc83f66, 0x7746c8, 0x57585b], id: \.self) { hex in
                            let ink = Ink(UInt32(hex))
                            Button {
                                app.prefs.theme.accent = ink
                            } label: {
                                Circle().fill(ink.color).frame(width: 27, height: 27)
                                    .overlay(Circle().strokeBorder(.primary.opacity(0.22)))
                                    .overlay {
                                        if theme.accent == ink {
                                            Image(systemName: "checkmark").font(.caption.bold())
                                                .foregroundStyle(ink.foreground.color)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(ink.hex)
                                .accessibilityValue(theme.accent == ink ? L("Selected") : L("Not selected"))
                                .accessibilityIdentifier("accent-" + String(ink.hex.dropFirst()))
                        }
                    }
                }
                ColorField(title: L("Custom accent"), value: $app.prefs.theme.accent)
                ColorField(title: L("Light background"), value: $app.prefs.theme.paper)
                ColorField(title: L("Dark background"), value: $app.prefs.theme.night)
                Toggle(L("Tint my messages"), isOn: $app.prefs.theme.tintedMessages)
                Toggle(L("Show suggestions"), isOn: $app.prefs.showSuggestions)
                Toggle(L("Reduce motion"), isOn: $app.prefs.theme.reduceMotion)
            }
            Section(L("Reading")) {
                Picker(L("Typeface"), selection: $app.prefs.theme.typeface) {
                    ForEach(ChatTheme.Typeface.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag($0) }
                }
                Picker(L("In-text emphasis"), selection: $app.prefs.theme.replyEmphasis) {
                    Text(L("Standard")).tag(ReplyEmphasis.standard)
                    Text(L("Subtle")).tag(ReplyEmphasis.subtle)
                    Text(L("Headings only")).tag(ReplyEmphasis.plain)
                }
                .accessibilityIdentifier("reply-emphasis")
                Text(ReplyTypography.display(L("A short answer with **one key detail**."),
                                             size: theme.textSize, design: theme.design,
                                             emphasis: theme.replyEmphasis))
                    .font(.system(size: theme.textSize, design: theme.design))
                    .lineSpacing(theme.lineGap)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("reply-emphasis-example")
                metric("Text size", value: $app.prefs.theme.textSize, range: 13...26)
                metric("Line spacing", value: $app.prefs.theme.lineGap, range: 0...14)
                metric("Corner radius", value: $app.prefs.theme.radius, range: 4...32)
                metric("Reading width", value: $app.prefs.theme.contentWidth, range: 500...1160)
            }
            Section(L("Wallpaper")) {
                PhotosPicker(selection: $item, matching: .images) {
                    Label(L("Choose an image"), systemImage: "photo")
                }
                .onChange(of: item) { _, newValue in
                    guard let newValue else { return }
                    Task {
                        do {
                            guard let bytes = try await newValue.loadTransferable(type: Data.self) else {
                                throw VeyFault.invalidFile
                            }
                            let image = try MediaBytes.prepareImage(bytes)
                            let name = try Home.save(image.bytes, extension: "img")
                            updateWallpaper(name)
                        } catch { app.fail(error) }
                        item = nil
                    }
                }
                if app.prefs.wallpaper != nil {
                    Slider(value: $app.prefs.wallpaperOpacity, in: 0.05...0.5) { Text(L("Opacity")) }
                    Button(L("Remove wallpaper"), role: .destructive) { updateWallpaper(nil) }
                }
            }
            Section {
                Button(L("Import theme")) { importFile = true }
                if let text = try? JSONEncoder().encode(theme) {
                    ShareLink(item: String(decoding: text, as: UTF8.self)) {
                        Label(L("Share theme JSON"), systemImage: "square.and.arrow.up")
                    }
                }
                Button(L("Reset appearance"), role: .destructive) {
                    app.prefs.theme = .veyDefault; updateWallpaper(nil)
                }
            }
        }.formStyle(.grouped)
            .onAppear { icon = Platform.icon }
            #if os(iOS)
                .onChange(of: scene) { _, value in
                    if value == .active {
                        permitsIconChange = UIApplication.shared.supportsAlternateIcons
                        icon = Platform.icon
                    }
                }
            #endif
            .fileImporter(isPresented: $importFile, allowedContentTypes: [.json, .plainText]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 64 * 1024 else {
                        throw NetworkFault.tooLarge
                    }
                    app.prefs.theme = try JSONDecoder().decode(ChatTheme.self, from: Data(contentsOf: url))
                } catch { app.fail(error) }
            }
    }
    func metric(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(L(title)); Spacer();
                Text(String(Int(value.wrappedValue))).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: 1) { Text(L(title)) }.labelsHidden()
        }
    }
    func updateWallpaper(_ path: String?) {
        if let old = app.prefs.wallpaper { try? FileManager.default.removeItem(at: Home.asset(old)) }
        app.prefs.wallpaper = path
    }
}
struct ColorField: View {
    let title: String
    @Binding var value: Ink
    @State private var hex = ""
    var body: some View {
        HStack {
            Text(title); Spacer()
            TextField("#RRGGBB", text: $hex).font(.body.monospaced()).frame(width: 98)
                .onAppear { hex = value.hex }
                .onChange(of: value) { _, v in hex = v.hex }
                .onChange(of: hex) { _, v in if let ink = Ink(hex: v) { value = ink } }
                .onSubmit { hex = value.hex }
            Circle().fill(value.color).frame(width: 23, height: 23).overlay(
                Circle().stroke(.secondary.opacity(0.25)))
        }
    }
}
extension Preferences {
    var novaDictationRevision: String? {
        guard speechMode == "remote", let service = ordered(.transcription).first,
            service.provider == "deepgram", service.enabled, configured(service),
            NovaSpeech.supports(model: service.model, baseURL: service.baseURL)
        else { return nil }
        return chatRevision(service)
    }
    var streamsNovaDictation: Bool {
        guard let revision = novaDictationRevision else { return false }
        return revision == liveDictationReceipt
    }
}

struct VoiceSettings: View {
    @Environment(Session.self) var app
    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                Destination(
                    .live, app.localChatOnly
                        ? L("Voice turns")
                        : app.chatPreferences.ordered(.duplex).first(where: app.prefs.configured)?.title
                            ?? L(app.chatReady ? "Voice turns" : "Live voice")
                )
                .disabled(app.running || app.preparing)
            } footer: {
                Text(L(app.localChatOnly
                    ? "Local voice turns use on-device dictation and the system voice. Live services are off for this chat."
                    : "Choose a live model or take turns. Opening this screen does not start a call."))
            }
            Section {
                Picker(L("Recognition"), selection: $app.prefs.speechMode) {
                    Text(L("On device · Quality")).tag("quality")
                    Text(L("On device · Performance")).tag("fast")
                    Text(L("Configured transcription service")).tag("remote")
                }
                Picker(L("Recognition language"), selection: $app.prefs.voiceLanguage) {
                    Text(L("App language")).tag("auto"); Text("English").tag("en-US")
                    Text("普通话").tag("zh-CN"); Text("粵語").tag("zh-HK"); Text("日本語").tag("ja-JP")
                }.accessibilityIdentifier("recognition-language")
                if app.prefs.speechMode == "remote" {
                    if !app.current.privateMode && !app.localChatOnly && app.prefs.novaDictationRevision != nil {
                        Toggle(L("Show words as I speak"), isOn: Binding(
                            get: { app.prefs.streamsNovaDictation },
                            set: { enabled in
                                app.prefs.liveDictationReceipt = enabled ? app.prefs.novaDictationRevision : nil
                            }))
                            .accessibilityIdentifier("stream-nova-dictation")
                        if !app.prefs.streamsNovaDictation {
                            Text(L("Turning this on sends live audio to Deepgram. Text can change until you finish. The service may charge for the stream."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    DictationLanguageHint(liveNova: app.prefs.streamsNovaDictation)
                }
                Picker(L("Dictation"), selection: $app.prefs.voiceGesture) {
                    Text(L("Tap microphone")).tag("tap")
                    Text(L("Hold input field")).tag("hold")
                }.accessibilityIdentifier("dictation-gesture")
                Toggle(L("Tap empty space to hide the keyboard"), isOn: $app.prefs.dismissKeyboardOnBlank)
                    .accessibilityIdentifier("dismiss-on-blank")
                if app.prefs.voiceGesture == "hold" {
                    Picker(L("Keyboard while holding"), selection: $app.prefs.lowerKeyboardOnHold) {
                        Text(L("Keep its height")).tag(false)
                        Text(L("Lower smoothly")).tag(true)
                    }.accessibilityIdentifier("hold-keyboard-choice")
                }
            } footer: {
                Text(
                    L(
                        "Quality adds punctuation. Performance uses larger audio buffers. On-device recognition never switches to a network service. Hold to speak, then release to keep or slide up to discard."
                    ))
            }
            DictationStorageSettings()
            Section {
                Toggle(L("Read replies aloud"), isOn: $app.prefs.readAloud)
                    .accessibilityIdentifier("auto-read-replies")
                Toggle(L("Send with Return on desktop"), isOn: $app.prefs.enterToSend)
                Destination(.services)
            } footer: {
                Text(
                    L(
                        "A configured speech service receives the text you ask it to read. Private chats use the system voice."
                    ))
            }
            Section(L("Shortcuts")) {
                NavigationLink {
                    IncomingDraftGuide()
                } label: {
                    Label(L("Receive shared items"), systemImage: "square.and.arrow.down")
                }
                Label(L("Draft a message"), systemImage: "square.and.pencil")
                Label(L("Search chats"), systemImage: "magnifyingglass")
                Label(L("Open voice conversation"), systemImage: "waveform")
            }
        }.formStyle(.grouped)
    }
}

// Translate a known built-in identifier only at the point of display.
// Preserve the original event, provider diagnostics and remote method names.
func displayedActivity(_ notice: String) -> String {
    let edge = notice.prefix(32)
    guard let part = edge.range(of: " · "),
          let tool = ChatTool.choices.first(where: { $0.id == edge[..<part.lowerBound] }),
          tool.id != "mcp" else { return notice }
    return L(tool.label) + notice[part.lowerBound...]
}

private struct ChatTool: Identifiable {
    let id: String
    let label: String
    let icon: String
    init(_ name: String, _ label: String, _ icon: String) {
        self.id = name
        self.label = label
        self.icon = icon
    }
    // Labels are shared by the on-demand local summary and preferences.
    // Availability comes from the request builder, not from the title or language.
    static let choices = [
        ChatTool("calculate", "Calculator", "function"),
        ChatTool("local_time", "Local date and time", "clock"),
        ChatTool("calendar_list", "Calendar events", "calendar"),
        ChatTool("memory_search", "Saved notes", "brain.head.profile"),
        ChatTool("document_find", "Document search", "doc.text.magnifyingglass"),
        ChatTool("web_search", "Web search", "globe"),
        ChatTool("page_read", "Read a link", "link"),
        ChatTool("image_generate", "Image generation", "photo"),
        ChatTool("video_generate", "Video generation", "video"),
        ChatTool("speech_synthesize", "Text to speech", "speaker.wave.2"),
        ChatTool("mcp", "MCP servers", "point.3.connected.trianglepath.dotted")
    ]
    func configurable(in settings: Preferences) -> Bool {
        switch id {
        case "image_generate": return settings.actionService(.image) != nil
        case "video_generate": return settings.actionService(.video) != nil
        case "speech_synthesize": return settings.actionService(.speech) != nil
        case "mcp": return settings.ordered(.mcp).contains(where: settings.hasRoute)
        default: return true
        }
    }
}

struct ChatToolsPage: View {
    @Environment(Session.self) private var app
    @State private var preview: Session.ToolPreview?
    @State private var failed = false

    var body: some View {
        Form {
            if let preview {
                Section {
                    ForEach(ChatTool.choices.filter { preview.names.contains($0.id) }) { item in
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L(item.label))
                                if let destination = preview.destinations[item.id] {
                                    Text(verbatim: destination).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        } icon: {
                            Image(systemName: item.icon).foregroundStyle(app.prefs.theme.actionColor)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("available-tool-" + item.id)
                    }
                    if preview.names.isEmpty && preview.servers.isEmpty {
                        Text(L("No tools are available for this message.")).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(app.selected?.title ?? L("Chat tools"))
                } footer: {
                    if !preview.names.isEmpty {
                        Text(L("The model can use these tools together in a normal reply. No mode selection is needed."))
                    }
                }
                if !preview.servers.isEmpty {
                    Section {
                        ForEach(preview.servers.indices, id: \.self) { i in
                            Label(preview.servers[i], systemImage: "point.3.connected.trianglepath.dotted")
                        }
                    } header: {
                        Text(L("MCP servers"))
                    } footer: {
                        Text(L("Vey checks these servers for available tools when you send a message."))
                    }
                }
            } else if failed {
                Text(L("Tool list unavailable")).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            if preview != nil || failed {
                Section {
                    NavigationLink(value: Panel.toolSettings) {
                        Label(L("Manage tools"), systemImage: Panel.toolSettings.icon)
                    }.accessibilityIdentifier("manage-chat-tools")
                }
            }
        }
        .formStyle(.grouped)
        .task {
            preview = nil
            failed = false
            do {
                let next = try await app.toolPreview()
                try Task.checkCancellation()
                preview = next
            } catch is CancellationError {
            } catch { failed = true }
        }
    }
}

private struct ChatToolSettings: View {
    @Environment(Session.self) private var app
    var body: some View {
        ForEach(ChatTool.choices.filter { $0.configurable(in: app.prefs) }) { choice in
            Toggle(isOn: Binding(
                get: { app.prefs.disabledChatTools?.contains(choice.id) != true },
                set: { app.prefs.setChatTool(choice.id, enabled: $0) }
            )) {
                Label(L(choice.label), systemImage: choice.icon)
            }
            .disabled(!app.prefs.enabledTools)
            .accessibilityIdentifier("chat-tool-" + choice.id)
            if choice.id == "memory_search", app.prefs.useMemory,
                app.prefs.disabledChatTools?.contains(choice.id) != true
            {
                Toggle(isOn: Binding(
                    get: { app.prefs.searchNotesDuringReply },
                    set: { app.prefs.searchNotesDuringReply = $0 }
                )) {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("Search saved notes in chat"))
                            Text(L("Allow the model to request matching notes during a reply when memory is on. Turning this off keeps the initial note selection."))
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "arrow.turn.down.right").imageScale(.small)
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                }
                .disabled(!app.prefs.enabledTools)
                .accessibilityIdentifier("search-notes-during-reply")
            }
        }
        Text(L("Tools also need an available source or service. Turning off saved notes or document search here also stops automatic use of that library in chat. Text you attach still accompanies your message."))
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct ChatToolPreferences: View {
    @Environment(Session.self) private var app
    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                Toggle(L("Enable tools"), isOn: $app.prefs.enabledTools)
                    .accessibilityIdentifier("chat-tools-enabled")
                if app.selected?.useTools == false {
                    Text(L("This model has tools turned off in Services.")).foregroundStyle(.secondary)
                }
            }
            Section(L("Chat tools")) { ChatToolSettings() }
            Section {
                Destination(.services)
                Toggle(L("Offer built-in web search without an API key"), isOn: $app.prefs.builtInSearch)
                PublicReadControl()
            } footer: {
                Text(L("Automatic search prefers Exa. With only official DeepSeek configured, each message allows up to two paid searches and two paid page reads on that account. Otherwise built-in search can use DuckDuckGo."))
            }
        }.formStyle(.grouped)
    }
}

extension Preferences {
    var sustainedLabel: String { longTokenLimit > 0 ? longTokenLimit.formatted() : L("Disabled") }
}

struct SustainedSettings: View {
    @Environment(Session.self) private var app
    var standalone = false

    var body: some View {
        Section {
            Picker(L("Total output tokens"), selection: Binding(
                get: { app.prefs.longTokenLimit },
                set: { app.prefs.sustainedTokens = $0 == 0 ? nil : $0 }
            )) {
                Text(L("Disabled")).tag(0)
                ForEach(Preferences.sustainedTokenChoices, id: \.self) { value in
                    Text(value.formatted()).tag(value)
                }
            }.accessibilityIdentifier("sustained-tokens")
            if app.prefs.longTokenLimit > 0 {
                Picker(L("Time limit (minutes)"), selection: Binding(
                    get: { app.prefs.longMinuteLimit }, set: { app.prefs.sustainedMinutes = $0 }
                )) {
                    ForEach(Preferences.sustainedMinuteChoices, id: \.self) { value in
                        Text(value.formatted()).tag(value)
                    }
                }.accessibilityIdentifier("sustained-minutes")
                if app.prefs.maxRounds > 0 {
                    Stepper(L("Tool rounds") + "   \(app.prefs.longRoundLimit)", value: Binding(
                        get: { app.prefs.longRoundLimit }, set: { app.prefs.sustainedRounds = $0 }
                    ), in: 1...64).accessibilityIdentifier("sustained-rounds")
                }
            }
        } header: {
            if !standalone { Text(L("Sustained thinking")) }
        } footer: {
            Text(L("The total covers the main model’s output, including thinking. Keep the app open. The provider can impose lower limits and must support continuation. Extra requests may incur charges. A completed reply without tool calls ends immediately."))
        }
    }
}

struct DeveloperPage: View {
    @Environment(Session.self) var app
    @State private var progress = ""
    @State private var stats = [String: TrafficCount]()
    @State private var loading = false
    @State private var showTest = false
    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                DepthPicker()
                Picker(L("Progress updates"), selection: $app.prefs.description) {
                    Text(L("Native")).tag("native")
                    Text(L("Explain milestones")).tag("guided")
                    Text(L("Separate model")).tag("delegate")
                }
                if app.prefs.description == "delegate" {
                    Picker(L("Description model"), selection: $app.prefs.narrator) {
                        Text(L("None")).tag(String?.none)
                        ForEach(app.prefs.ordered(.chat)) { s in Text(s.title).tag(Optional(s.id)) }
                    }
                }
                Toggle(L("Show tool activity"), isOn: $app.prefs.theme.showToolActivity)
                Toggle(L("Enable tools"), isOn: $app.prefs.enabledTools)
                DisclosureGroup(L("Chat tools")) { ChatToolSettings() }
                Toggle(L("Start completed read-only calls while streaming"), isOn: $app.prefs.incremental)
                Toggle(L("Offer built-in web search without an API key"), isOn: $app.prefs.builtInSearch)
                PublicReadControl()
                Stepper(L("Tool rounds") + "   \(app.prefs.maxRounds)", value: $app.prefs.maxRounds, in: 1...24)
                ContextCountPicker(label: "Context budget", presets: ContextSize.developer, hint: nil, input: true,
                                   count: Binding(get: { app.prefs.boundedInput },
                                                  set: { if let value = $0 { app.prefs.contextBudget = value } }))
                Text(L("Maximum estimated input per chat request. The model window and reply reserve can reduce it. More history may increase cost, wait time and memory use."))
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text(L("Agent"))
            } footer: {
                Text(
                    L(
                        "The description model receives public outcomes and counts. Searches and page reads follow your web and proxy settings. Temporary chats and sensitive requests still ask first."
                    ))
            }
            SustainedSettings()
            Section(L("Diagnostics")) {
                Toggle(L("Collect local request details"), isOn: $app.prefs.diagnostics)
                Destination(.compare)
                Destination(.inspector)
                Button(L("Check model endpoints")) { showTest = true }.disabled(loading)
                if !progress.isEmpty { Text(progress).font(.caption.monospaced()).textSelection(.enabled) }
                ForEach(app.prefs.services.filter { stats[$0.id] != nil }) { s in
                    VStack(alignment: .leading) {
                        Text(s.title); if let data = stats[s.id] { TrafficLine(data: data) }
                    }
                }
                Button(L("Clear local counters"), role: .destructive) {
                    Task {
                        await Traffic.shared.reset(); stats = [:]; app.inspector = []
                    }
                }
            }
        }.formStyle(.grouped).task { stats = await Traffic.shared.snapshot() }
            .alert(L("Check enabled models?"), isPresented: $showTest) {
                Button(L("Check")) { Task { await testAll() } }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(
                    L("Vey will request model lists from each active chat provider. It will not send chat history.")
                )
            }
    }
    func testAll() async {
        loading = true; progress = ""
        for service in app.prefs.ordered(.chat) {
            let now = Date()
            do {
                let models = try await Connectors.models(service, prefs: app.prefs)
                progress +=
                    service.title + " · \(models.models.count) · \(Int(-now.timeIntervalSinceNow*1000)) ms\n"
            } catch { progress += service.title + " · " + describe(error) + "\n" }
        }
        loading = false; stats = await Traffic.shared.snapshot()
    }
}

struct InspectorPage: View {
    @Environment(Session.self) var app
    @State private var counts = [String: Int]()
    @State private var bytes = 0
    var body: some View {
        Form {
            Section(L("Storage")) {
                LabeledContent(
                    L("Local data"),
                    value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                ForEach(counts.keys.sorted(), id: \.self) { k in
                    LabeledContent(L(k.capitalized), value: String(counts[k] ?? 0))
                }
            }
            Section(L("Request details")) {
                if app.inspector.isEmpty {
                    Text(L("No local diagnostics yet.")).foregroundStyle(.secondary)
                } else {
                    ShareLink(item: app.inspector.joined(separator: "\n")) {
                        Label(L("Share details"), systemImage: "square.and.arrow.up")
                    }
                    ForEach(app.inspector.indices, id: \.self) { ix in
                        Text(app.inspector[ix]).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }.formStyle(.grouped).task {
            if let stats = try? await app.store.statistics() { bytes = stats.0; counts = stats.1 }
        }
    }
}
