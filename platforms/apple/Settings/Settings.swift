import SwiftUI

/// Mirror the effective policy without overwriting the saved choice while
/// strict mode takes precedence. A pre-existing opt-out stays off.
struct PublicReadControl: View {
    @Environment(Session.self) private var app
    var body: some View {
        let strict = app.prefs.confirmEveryTime
        Toggle(L("Allow public searches and link reads without asking"), isOn: Binding(
            get: { !app.prefs.confirmEveryTime && app.prefs.alwaysAllowReadTools },
            set: { enabled in
                guard !app.prefs.confirmEveryTime else { return }
                app.prefs.alwaysAllowReadTools = enabled
            }
        ))
        .accessibilityIdentifier("public-web-without-confirmation")
        .disabled(strict)
        if strict {
            Text(L("Turn off “Confirm each model request” in Privacy to allow automatic public lookups."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension Panel {
    var name: String {
        switch self {
        case .settings: "Settings"
        case .services: "Services"
        case .chatTools: "Chat tools"
        case .toolSettings: "Manage tools"
        case .sustained: "Sustained thinking"
        case .proxies: "Proxies"
        case .memory: "Memory"
        case .documents: "Knowledge"
        case .library: "Library"
        case .live: "Voice chat"
        case .theme: "Appearance"
        case .advanced: "Developer"
        case .export: "Export"
        case .integrations: "Messaging"
        case .plugins: "Plugins"
        case .shortcuts: "Voice and input"
        case .tasks: "Tasks"
        case .sync: "Nearby devices"
        case .transfer: "Encrypted transfer"
        case .invite: "Vey Internal"
        case .canvas: "Canvas"
        case .instructions: "Instructions"
        case .inspector: "Details"
        case .compare: "Compare models"
        }
    }
    var icon: String {
        switch self {
        case .settings: "gearshape"
        case .services: "square.stack.3d.up"
        case .chatTools: "square.grid.2x2"
        case .toolSettings: "slider.horizontal.3"
        case .sustained: "timer"
        case .proxies: "network"
        case .memory: "brain.head.profile"
        case .documents: "doc.text.magnifyingglass"
        case .library: "books.vertical"
        case .live: "waveform"
        case .theme: "paintpalette"
        case .advanced: "hammer"
        case .export: "square.and.arrow.up"
        case .integrations: "paperplane"
        case .plugins: "puzzlepiece.extension"
        case .shortcuts: "mic"
        case .tasks: "checklist"
        case .sync: "rectangle.connected.to.line.below"
        case .transfer: "lock.doc"
        case .invite: "key"
        case .canvas: "rectangle.and.pencil.and.ellipsis"
        case .instructions: "text.alignleft"
        case .inspector: "info.circle"
        case .compare: "square.split.2x1"
        }
    }
}
struct SheetContent: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    let panel: Panel
    @State private var path = [Panel]()
    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            child(panel).navigationDestination(for: Panel.self) { key in child(key) }
        }
        .alert(L("Vey"), isPresented: Binding(get: { app.error != nil }, set: { if !$0 { app.error = nil } })) {
            Button(L("OK")) { app.error = nil }
        } message: {
            Text(app.error ?? "")
        }
        #if os(macOS)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }
    func child(_ key: Panel) -> some View {
        page(key)
            .navigationTitle(L(key.name))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }.accessibilityIdentifier("done-panel")
                }
            }
    }
    @ViewBuilder func page(_ key: Panel) -> some View {
        switch key {
        case .settings: SettingsPage()
        case .services: ServiceList()
        case .chatTools: ChatToolsPage()
        case .toolSettings: ChatToolPreferences()
        case .sustained: Form { SustainedSettings(standalone: true) }.formStyle(.grouped)
        case .proxies: ProxyList()
        case .plugins: PluginPage()
        case .theme: ThemePage()
        case .shortcuts: VoiceSettings()
        case .advanced: DeveloperPage()
        case .memory: Notebook(documents: false)
        case .documents: Notebook(documents: true)
        case .library: LibraryPage(query: app.libraryQuery)
        case .instructions: InstructionsPage()
        case .inspector: InspectorPage()
        case .compare: CompareView()
        case .export: ExportPage()
        case .tasks: TaskPage()
        case .live: LivePage()
        case .canvas: CanvasPage()
        case .invite:
            #if VEY_INTERNAL
                ActivationView()
            #else
                SettingsPage()
            #endif
        case .sync: NearbyView()
        case .transfer: PortablePage(incoming: app.incomingTransfer)
        case .integrations: MessagingPage()
        }
    }
}
struct Destination: View {
    let panel: Panel
    var detail: String?
    init(_ panel: Panel, _ detail: String? = nil) { self.panel = panel; self.detail = detail }
    var body: some View {
        NavigationLink(value: panel) {
            HStack {
                Label(L(panel.name), systemImage: panel.icon)
                Spacer()
                if let detail { Text(detail).lineLimit(1).foregroundStyle(.secondary).font(.callout) }
            }
        }.accessibilityIdentifier("destination-" + panel.rawValue)
    }
}
struct SettingsPage: View {
    @Environment(Session.self) var app
    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                HStack(spacing: 13) {
                    Glyph(size: 51)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Vey")
                            .font(.title2.bold())
                        Text(L("Local storage · Your own services")).font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 5)
                #if VEY_INTERNAL
                    if InternalImport.mayOffer(app.prefs) { Destination(.invite) }
                #endif
                Picker(L("Language"), selection: $app.prefs.language) {
                    Text(L("System")).tag("system"); Text("English").tag("en"); Text("简体中文").tag("zh");
                    Text("日本語").tag("ja")
                }
                Destination(.theme)
                Destination(.shortcuts)
            }
            Section(L("Models and tools")) {
                Destination(.services, app.selected?.title)
                Destination(.toolSettings)
                Destination(.sustained, app.prefs.sustainedLabel)
                Destination(.proxies, String(app.prefs.proxies.count))
                Destination(.plugins)
                Destination(.integrations)
                Destination(.instructions)
            }
            Section(L("Workspace")) {
                Destination(.memory, String(app.notebookCounts.memory))
                Destination(.documents, String(app.notebookCounts.documents))
                Destination(.tasks)
                Destination(.sync)
                Destination(.transfer)
                #if os(iOS)
                    Toggle(L("Show progress on the Lock Screen"), isOn: $app.prefs.liveProgress)
                        .onChange(of: app.prefs.liveProgress) { _, enabled in
                            if !enabled { LiveStatus.shared.reset() }
                        }
                #endif
                Toggle(L("Open one ongoing chat"), isOn: $app.prefs.singleTimeline)
                    .onChange(of: app.prefs.singleTimeline) { _, on in
                        if on && !app.messages.isEmpty && !app.current.privateMode {
                            app.prefs.longID = app.current.id
                        }
                    }
                if app.prefs.singleTimeline {
                    Toggle(L("Find relevant earlier requests in this chat"), isOn: $app.prefs.retrieveEarlier)
                }
                if app.prefs.singleTimeline && !app.messages.isEmpty && !app.current.privateMode {
                    Button(L("Use current chat as the ongoing chat")) { app.prefs.longID = app.current.id }
                }
            }
            Section(L("Privacy")) {
                Toggle(L("Confirm each model request"), isOn: $app.prefs.confirmEveryTime)
                    .accessibilityIdentifier("confirm-each-model")
                PublicReadControl()
                Button(L("Forget saved approvals")) { app.prefs.approvals = [] }.disabled(
                    app.prefs.approvals.isEmpty)
            }
            Section {
                Destination(.advanced)
                NavigationLink {
                    ScrollView {
                        if let url = Bundle.main.url(forResource: "Notices", withExtension: "txt"),
                            let notices = try? String(contentsOf: url, encoding: .utf8)
                        {
                            Text(verbatim: notices).font(.callout).textSelection(.enabled).padding()
                        } else {
                            Text(L("Unavailable"))
                        }
                    }.navigationTitle(L("Licenses and notices"))
                } label: {
                    Label(L("Licenses and notices"), systemImage: "doc.text")
                }
                Link(L("Source code"), destination: URL(string: "https://github.com/wxen/Vey")!)
                Link(L("Privacy"), destination: URL(string: "https://github.com/wxen/Vey/blob/main/PRIVACY.md")!)
                LabeledContent(
                    L("Version"),
                    value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                        ?? "1.0.0")
            } footer: {
                Text(
                    L(
                        "Vey has no account system. Your configured services can receive the content you send to them."
                    ))
            }
        }.formStyle(.grouped)
    }
}

#if VEY_INTERNAL
    struct ActivationView: View {
        @Environment(Session.self) var app
        @State private var code = ""
        @State private var closing = false
        @State private var failure = false
        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                Glyph(size: 58)
                Text(L("Unlock your preset")).font(.largeTitle.bold())
                Text(
                    L(
                        InternalImport.keepsSettings(app.prefs)
                        ? "Enter the setup key to add missing services. New entries start disabled. Existing settings stay unchanged."
                        : "Enter the separate setup key once. Your own encrypted service settings will be imported into this device’s keychain. You can edit or remove them later."
                    )
                )
                .foregroundStyle(.secondary)
                SecureField(L("Setup key"), text: $code)
                    .textContentType(nil).privacySensitive().textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled().accessibilityIdentifier("activation")
                if failure { Text(L("Unable to unlock. Check the setup key.")).foregroundStyle(.red) }
                HStack {
                    Button(L("Skip")) {
                        code = ""; closing = true
                    }
                    Spacer()
                    Button(L("Unlock")) {
                        do {
                            let first = !InternalImport.keepsSettings(app.prefs)
                            app.prefs = try InternalImport.apply(code: code, to: app.prefs)
                            if first && app.messages.isEmpty && !app.current.privateMode
                                && app.prefs.ordered(.chat).count > 1 {
                                app.presetHintThread = app.current.id
                            }
                            code = ""; closing = true
                        } catch { failure = true }
                    }.buttonStyle(.borderedProminent).disabled(code.isEmpty)
                }.controlSize(.large)
            }.padding(28).frame(maxWidth: 510)
                .onChange(of: closing) { _, completed in if completed { app.panel = nil } }
        }
    }
#endif
