import SwiftUI
import UniformTypeIdentifiers

struct ServiceList: View {
    @Environment(Session.self) var app
    @State private var edit: Service?
    @State private var deleting: Service?
    @State private var query = ""
    @State private var kind: ServiceKind?
    @State private var pickingKind = false
    @State private var showingWebChoices = false
    private var visible: [Service] {
        app.prefs.services.filter { service in
            (kind == nil || service.kind == kind)
                && (query.isEmpty
                    || [service.title, service.baseURL, service.model, service.provider].contains(where: {
                        $0.localizedCaseInsensitiveContains(query)
                    }))
        }.sorted { ($0.priority, $0.name) < ($1.priority, $1.name) }
    }
    var body: some View {
        Form {
            Section {
                #if os(macOS)
                    Menu {
                        ForEach(ServiceKind.allCases, id: \.self) { group in
                            Button(L(group.title), systemImage: group.symbol) { edit = draft(group) }
                                .accessibilityIdentifier("add-" + group.rawValue)
                        }
                    } label: {
                        Label(L("Add service"), systemImage: "plus.circle")
                    }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("add-service")
                #else
                    Button {
                        pickingKind = true
                    } label: {
                        Label(L("Add service"), systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("add-service")
                    .confirmationDialog(L("Add service"), isPresented: $pickingKind, titleVisibility: .visible) {
                        ForEach(ServiceKind.allCases, id: \.self) { group in
                            Button(L(group.title)) { edit = draft(group) }
                                .accessibilityIdentifier("add-" + group.rawValue)
                        }
                        Button(L("Cancel"), role: .cancel) {}
                    }
                #endif
                if app.prefs.services.allSatisfy({ $0.kind != .chat }) {
                    HStack {
                        ForEach(["openai-responses", "anthropic", "google", "deepseek"], id: \.self) { p in
                            Button(Service.preset(.chat, p).name) { edit = draft(.chat, p) }.buttonStyle(.bordered)
                                .lineLimit(1).minimumScaleFactor(0.68)
                        }
                    }
                }
                Toggle(
                    L("Try the next route on service failure"),
                    isOn: Binding(get: { app.prefs.autoFallback }, set: { app.prefs.autoFallback = $0 }))
                Toggle(
                    L("Select the next model after a refusal"),
                    isOn: Binding(
                        get: { app.prefs.selectNextOnRefusal },
                        set: { app.prefs.selectNextOnRefusal = $0 })
                )
                .accessibilityIdentifier("select-next-after-refusal")
                Toggle(L("Offer a longer-context model"), isOn: Binding(
                    get: { app.prefs.routeLonger == true },
                    set: { app.prefs.routeLonger = $0 ? true : nil }))
                    .accessibilityIdentifier("long-context-routing")
                if app.prefs.routeLonger == true {
                    Text(L("If the current model cannot fit a text chat, Vey checks longer windows in priority order. Review the new service before sending."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Destination(.proxies)
                Destination(.plugins)
            } footer: {
                Text(
                    L(
                        "The selected model runs first. Lower priority numbers run next. Automatic fallback can send a request to another provider. It stops after output or a tool call."
                    ))
                Text(
                    L(
                        "An explicit refusal ends this request. You can select the next model for this chat automatically and review the destination before your next message."
                    ))
            }
            Section {
                DisclosureGroup(L("Web tools"), isExpanded: $showingWebChoices) {
                    WebChoices()
                }
            }
            if app.prefs.services.count > 5 {
                Section {
                    TextField(L("Find a service"), text: $query)
                    Picker(L("Type"), selection: $kind) {
                        Text(L("All")).tag(ServiceKind?.none)
                        ForEach(ServiceKind.allCases, id: \.self) { k in Text(L(k.title)).tag(Optional(k)) }
                    }
                }
            }
            ForEach(ServiceKind.allCases, id: \.self) { group in
                let rows = visible.filter { $0.kind == group }
                if !rows.isEmpty {
                    Section(L(group.title)) {
                        ForEach(rows) { s in
                            HStack(spacing: 12) {
                                Button {
                                    edit = s
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: group.symbol).foregroundStyle(.tint).frame(width: 25)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(s.title).font(.headline).lineLimit(1)
                                                if s.id == app.selected?.id {
                                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(
                                                        .tint)
                                                }
                                            }
                                            Text(
                                                (URL(string: s.baseURL)?.host ?? s.provider) + " · "
                                                    + (app.prefs.proxies.first(where: { $0.id == s.proxyID })?.name
                                                        ?? L("Direct"))
                                            )
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Toggle(
                                    L("Enabled"),
                                    isOn: Binding(
                                        get: { s.enabled },
                                        set: { value in
                                            if let i = app.prefs.services.firstIndex(where: { $0.id == s.id }) {
                                                var next = app.prefs
                                                next.services[i].enabled = value
                                                next.clearStaleCatalogs()
                                                do { try app.update(next) } catch { app.fail(error) }
                                            }
                                        })
                                ).labelsHidden().toggleStyle(.switch)
                                Menu {
                                    Button(L("Edit"), systemImage: "pencil") { edit = s }
                                    if s.kind == .chat {
                                        Button(L("Set as default"), systemImage: "checkmark") {
                                            app.chooseModel(s.id)
                                        }.disabled(!s.enabled)
                                    }
                                    Button(L("Duplicate without keys"), systemImage: "doc.on.doc") {
                                        var copy = s; copy.id = uuid(); copy.name = s.title + " 2";
                                        copy.keyID = nil; copy.alternateKeyID = nil
                                        edit = copy
                                    }
                                    Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = s }
                                } label: {
                                    Image(systemName: "ellipsis").frame(width: 26, height: 34)
                                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            }.padding(.vertical, 3)
                        }
                    }
                }
            }
        }.formStyle(.grouped)
            .sheet(item: $edit) { s in ServiceEditor(value: s) }
            .alert(
                L("Delete this service?"),
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { s in
                Button(L("Delete"), role: .destructive) {
                    do { try app.deleteService(s) } catch { app.fail(error) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text($0.title)
            }
    }
    func draft(_ kind: ServiceKind, _ provider: String? = nil) -> Service {
        var s = Service.preset(kind, provider)
        s.priority = app.prefs.services.filter { $0.kind == kind }.count
        return s
    }
}

private struct WebChoices: View {
    @Environment(Session.self) private var app

    var body: some View {
        ForEach(WebUse.allCases, id: \.rawValue) { use in
            let current = app.prefs.choice(use)
            let services = app.prefs.ordered(.search).filter { $0.supports(use) }
            let actual = app.chatPreferences.endpoint(use, privateMode: app.current.privateMode, chat: app.selected)
            Picker(L(use.label), selection: Binding(
                get: { app.prefs.choice(use) },
                set: { app.prefs.choose($0, for: use) }
            )) {
                Text(L("Disabled")).tag(WebChoice.disabled)
                Text(L("Automatic web service")).tag(WebChoice.automatic)
                if use == .read {
                    Text(L("Read directly on this device")).tag(WebChoice.builtin)
                } else if use == .search, app.prefs.builtInSearch {
                    Text(L("Built-in web search")).tag(WebChoice.builtin)
                }
                ForEach(services) { service in
                    Text(verbatim: app.prefs.webTitle(service)).tag(WebChoice.binding(service))
                }
                if case .configured = current, !services.contains(where: { WebChoice.binding($0) == current }) {
                    Text(L("Unavailable")).tag(current)
                } else if current == .builtin && actual == .unavailable {
                    Text(L("Unavailable")).tag(current)
                }
            }.accessibilityIdentifier("choose-web-" + use.rawValue)
            if app.localChatOnly {
                Text(L("Web tools are off in this local chat.")).font(.footnote).foregroundStyle(.secondary)
            } else if let service = actual.service {
                Text(verbatim: app.prefs.webRecipient(service)).font(.caption).foregroundStyle(.secondary)
            } else if actual == .unavailable {
                let brave = app.prefs.endpoint(use, privateMode: true).service?.provider == "brave"
                Text(brave ? L("Brave Search is available in temporary chats. It cannot read a link you provide.")
                    : L("The selected web service is unavailable. No alternative will receive the request."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        Text(L("Automatic search prefers Exa. With only official DeepSeek configured, each message allows up to two paid searches and two paid page reads on that account. Otherwise built-in search can use DuckDuckGo."))
            .font(.footnote).foregroundStyle(.secondary)
        Text(L("Direct reading contacts the website. A reading service receives the full link. You can turn off search and page reading separately."))
            .font(.footnote).foregroundStyle(.secondary)
        Text(L("Save a web service before choosing it. Adding Tavily or Brave does not change existing routes."))
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct ServiceEditor: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State var value: Service
    @State private var key = ""
    @State private var alternate = ""
    @State private var raw = ""
    @State private var clearKey = false
    @State private var clearAlternate = false
    @State private var testing: ServiceCheck?
    @State private var check: Task<Void, Never>?
    @State private var revision = 0
    @State private var choosingKey = false
    @State private var keyImported = false
    @State private var closing = false
    private var formats: [String] {
        app.prefs.connector(for: value)?.allowedProviders ?? value.kind.adapters
    }
    private var local: Bool { value.isLocalChat || original?.isLocalChat == true }
    private var sameScope: Bool { original.map { value.sharesCredentialScope(with: $0) } ?? true }
    @State private var result: String?
    @State private var models = [String]()
    @State private var error: String?
    @State private var advanced = false
    var original: Service? { app.prefs.services.first(where: { $0.id == value.id }) }
    var body: some View {
        NavigationStack {
            Form {
                Section(L("Connection")) {
                    TextField(L("Display name"), text: $value.name)
                    if formats.count > 1 {
                        Picker(L("API format"), selection: $value.provider) {
                            ForEach(formats, id: \.self) { p in
                                Text(value.kind == .search ? Service.preset(.search, p).title : p).tag(p)
                            }
                        }
                        .accessibilityIdentifier("service-api-format")
                        .onChange(of: value.provider) { _, p in
                            if value.pluginID == nil {
                                let preset = Service.preset(value.kind, p)
                                value.model = preset.model
                                if value.kind == .search { value.webTrial = nil }
                                if original == nil || value.baseURL.isEmpty || value.kind == .search {
                                    value.baseURL = preset.baseURL; value.name = preset.name
                                }
                            }
                            models = []
                        }
                    }
                    TextField(
                        value.kind == .catalog ? L("Raw index URL") : L("API root including version"),
                        text: $value.baseURL
                    )
                    .textContentType(.URL).autocorrectionDisabled().accessibilityIdentifier("endpoint")
                    .disabled(value.kind == .search && value.provider != "exa")
                    #if os(iOS)
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                    if value.requiresModel || value.provider == "slack" {
                        TextField(value.provider == "slack" ? L("Channel ID") : L("Model ID"), text: $value.model)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("model-id")
                            #if os(iOS)
                                .textInputAutocapitalization(.never)
                            #endif
                    }
                    if value.kind == .chat && !value.isLocalConnector {
                        ModelWindowControl(service: $value)
                        if value.supportsMessageCache {
                            MessageCacheControl(service: $value, changingRecipient: original.map {
                                !value.sharesCredentialScope(with: $0) || value.model != $0.model
                                    || clearKey || !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            } ?? false)
                        }
                    }
                    if value.kind == .speech || value.kind == .duplex {
                        TextField(L("Voice ID"), text: $value.voice)
                    }
                    if value.kind == .im { TextField(L("Your user ID"), text: $value.voice) }
                    Toggle(L("Enabled"), isOn: $value.enabled)
                    if local {
                        Label(L("On this device"), systemImage: "lock.fill").foregroundStyle(.tint)
                        Text(L("Network tools, proxies, online voice and fallback models are off for this chat. Check that the local service itself works offline."))
                            .font(.caption).foregroundStyle(.secondary)
                        if value.isLocalConnector {
                            Text(L("Start the text service on this device first. A phone cannot use the Mac’s loopback address."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    if value.provider == "tavily" {
                        Toggle(L("Keyless trial"), isOn: Binding(
                            get: { value.webTrial == true }, set: { value.webTrial = $0 ? true : nil }
                        ))
                        .disabled(value.keyID != nil || !key.isEmpty)
                        .accessibilityIdentifier("web-trial")
                        if value.webTrial == true {
                            Text(L("Tavily receives your queries or links. The trial has limits and never switches to a paid key."))
                                .font(.callout).foregroundStyle(.secondary)
                        } else if value.keyID != nil {
                            Text(L("Remove the saved key and save before switching to a trial."))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if !local && app.prefs.connector(for: value)?.adapter == "sub2api" {
                        if let url = app.prefs.gatewayKeyPage(for: value) {
                            Link(destination: url) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(L("Open gateway key manager"), systemImage: "arrow.up.right.square")
                                    Text(verbatim: url.absoluteString)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("gateway-key-page")
                            Text(L("Sign in on your gateway, then paste its API key here. The browser uses its own network settings."))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(L("Enter the gateway HTTPS origin or its /v1 address. For other paths, open your own key manager and paste a gateway API key."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if value.webTrial != true { keyInput }
                    if value.provider == "brave" {
                        Text(L("Brave Search is available in temporary chats. It cannot read a link you provide."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if !local && (value.kind == .chat || value.kind == .image) {
                        SecureField(
                            value.alternateKeyID == nil
                                ? L("Backup key for rate limits") : L("Replace saved backup key"), text: $alternate)
                            .textContentType(nil).privacySensitive().autocorrectionDisabled()
                        if value.alternateKeyID != nil { Toggle(L("Remove backup key"), isOn: $clearAlternate) }
                    }
                } header: {
                    Text(L("Credentials"))
                } footer: {
                    if !sameScope && (original?.keyID != nil || original?.alternateKeyID != nil) {
                        Text(L("The destination or API format changed. Replace or remove the saved keys before continuing."))
                    } else if value.isLocalConnector {
                        Text(L("Use the dedicated local text key. Keep your internal activation code separate."))
                    } else if value.webTrial != true {
                        Text(L("Keys stay in this device’s keychain. Re-enter a key when you change the destination. Local services can use a blank key."))
                    }
                }
                if !local { Section {
                    Picker(L("Proxy"), selection: $value.proxyID) {
                        Text(L("Direct")).tag(String?.none)
                        ForEach(app.prefs.proxies) { p in Text(p.name).tag(Optional(p.id)) }
                    }
                    SecureField(L("Or paste an HTTPS proxy URL"), text: $raw)
                        .textContentType(nil).privacySensitive().autocorrectionDisabled()
                    if value.proxyID != nil || !raw.isEmpty {
                        Toggle(L("Allow direct retry if proxy credentials fail"), isOn: $value.directOnProxyAuth)
                    }
                } footer: {
                    if value.directOnProxyAuth {
                        Text(
                            L(
                                "Direct retry exposes the device’s source IP to this service. TLS errors never trigger it."
                            ))
                    }
                } }
                Section {
                    if value.kind != .im {
                        Button {
                            test()
                        } label: {
                            if testing == .listing {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(
                                    L(value.kind == .search ? "Test search" : "Check connection"),
                                    systemImage: "arrow.triangle.2.circlepath")
                            }
                        }.disabled(testing != nil).accessibilityIdentifier("test-service")
                    }
                    if value.kind == .chat && !local {
                        Button {
                            test(.reply)
                        } label: {
                            if testing == .reply {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L("Test reply"), systemImage: "text.bubble")
                            }
                        }
                        .disabled(testing != nil || value.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("test-reply")
                        Text(L("Sends only “Reply with OK.” to this model, with a 128-token output limit. Charges may apply."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let result {
                        Text(verbatim: result).font(.callout).textSelection(.enabled)
                            .accessibilityIdentifier("connection-result")
                    }
                    if !models.isEmpty && value.requiresModel {
                        Menu(L("Choose a discovered model")) {
                            ForEach(models.prefix(180), id: \.self) { model in Button(model) { value.model = model }
                            }
                        }
                    }
                }
                Section {
                    if value.kind == .mcp {
                        TextField(
                            L("Discovery keywords"),
                            text: Binding(
                                get: { value.discoveryTerms ?? "" },
                                set: { value.discoveryTerms = $0.isEmpty ? nil : $0 }), axis: .vertical
                        )
                        .lineLimit(1...4).autocorrectionDisabled()
                        Text(
                            L(
                                "Separate terms with commas. Leave empty to check this server for every request with tools."
                            )
                        )
                        .font(.caption).foregroundStyle(.secondary)
                        TextField(
                            L("Excluded MCP tools"),
                            text: Binding(
                                get: { value.excludedMethods ?? "" },
                                set: { value.excludedMethods = $0.isEmpty ? nil : $0 }), axis: .vertical
                        )
                        .lineLimit(2...6).autocorrectionDisabled()
                        .accessibilityIdentifier("mcp-excluded-methods")
                        Text(L("Enter one original tool name per line, matching the server’s capitalization. These tools stay hidden and cannot be called. Disable the server to stop discovery."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Stepper(L("Priority") + "   \(value.priority)", value: $value.priority, in: 0...100)
                    Stepper(L("Concurrency") + "   \(value.concurrency)", value: $value.concurrency, in: 1...64)
                    Stepper(L("Timeout") + "   \(value.timeout) s", value: $value.timeout, in: 10...1800, step: 10)
                    if value.kind == .chat {
                        Toggle(L("Stream responses"), isOn: $value.stream)
                        Toggle(L("Allow tools"), isOn: $value.useTools)
                        DisclosureGroup(L("Custom parameters"), isExpanded: $advanced) {
                            TextField("{\"temperature\": 0.4}", text: $value.extra, axis: .vertical).lineLimit(
                                2...7
                            ).font(.body.monospaced())
                                .autocorrectionDisabled()
                            Text(
                                L(
                                    "Numeric sampling controls only. Authentication, content and routing fields are reserved."
                                )
                            ).font(.caption)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L(value.kind.title))
            .onChange(of: value) { previous, current in
                if current.kind == .chat && (current.model != previous.model || current.provider != previous.provider
                    || current.baseURL != previous.baseURL) {
                    value.contextWindow = nil
                    if original != nil && value.messageCache != nil { value.messageCache = .off }
                }
                if !current.sharesCredentialScope(with: previous) {
                    key = ""; alternate = ""; keyImported = false
                }
                if current.isLocalChat && !previous.isLocalChat {
                    value.proxyID = nil
                    value.directOnProxyAuth = false
                    raw = ""
                }
                invalidate()
            }
            .onChange(of: key) { _, _ in invalidate() }
            .onChange(of: alternate) { _, _ in invalidate() }
            .onChange(of: clearKey) { _, _ in invalidate() }
            .onChange(of: clearAlternate) { _, _ in invalidate() }
            .onChange(of: raw) { _, _ in invalidate() }
            .onChange(of: original) { _, _ in invalidate() }
            .onChange(of: app.prefs.proxies) { _, _ in invalidate() }
            .onChange(of: app.prefs.installed) { _, _ in invalidate() }
            .onChange(of: closing) { _, completed in if completed { dismiss() } }
            .onDisappear { invalidate() }
            #if os(macOS)
                .fileImporter(isPresented: $choosingKey, allowedContentTypes: [.data]) { result in
                    if case .success(let url) = result {
                        do {
                            guard value.isLocalConnector, value.baseURL == Service.localRoot else {
                                throw NetworkFault.originMismatch
                            }
                            key = try Service.localKey(at: url)
                            clearKey = false
                            keyImported = true
                        } catch {
                            self.error = L("Choose the dedicated LocalChat.txt or access.key file on this Mac.")
                        }
                    }
                }
            #endif
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { closeEditor() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) { save() }.accessibilityIdentifier("save-service")
                }
            }
            .alert(L("Vey"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(L("OK")) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        #if os(macOS)
            .frame(width: 570, height: 590)
        #endif
    }
    @ViewBuilder var keyInput: some View {
        SecureField(value.keyID == nil ? L("API key or read token") : L("Replace saved key"), text: $key)
            .textContentType(nil).privacySensitive().autocorrectionDisabled().accessibilityIdentifier("service-key")
        #if os(macOS)
            if value.isLocalConnector && value.baseURL == Service.localRoot {
                Button(L("Choose local key file"), systemImage: "doc.badge.plus") { choosingKey = true }
                    .accessibilityIdentifier("choose-local-key")
                if keyImported && !key.isEmpty {
                    Label(L("Key loaded. Save to keep it on this Mac."), systemImage: "checkmark")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        #endif
        if value.keyID != nil { Toggle(L("Remove saved key"), isOn: $clearKey) }
    }
    private func normalized() -> Service {
        var s = value
        if app.prefs.connector(for: s)?.adapter == "sub2api" {
            s.baseURL = s.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            while s.baseURL.last == "/" { s.baseURL.removeLast() }
            if !s.baseURL.isEmpty && !s.baseURL.hasSuffix("/v1") { s.baseURL += "/v1" }
        }
        if local {
            s.loopbackOnly = true
            s.proxyID = nil
            s.directOnProxyAuth = false
            s.alternateKeyID = nil
        }
        if clearAlternate { s.alternateKeyID = nil }
        return s
    }

    private func save() {
        do {
            invalidate()
            try app.saveService(
                normalized(), key: key, alternate: local ? "" : alternate, inlineProxy: local ? "" : raw,
                removeKey: clearKey, removeAlternate: local || clearAlternate)
            closeEditor()
        } catch { self.error = describe(error) }
    }

    private func closeEditor() {
        // Clear fields before dismissing so a token is not mistaken for a website login.
        invalidate()
        key = ""; alternate = ""; raw = ""
        closing = true
    }

    private func invalidate() {
        check?.cancel()
        check = nil
        revision &+= 1
        testing = nil
        result = nil
        models = []
    }

    private func test(_ operation: ServiceCheck = .listing) {
        guard testing == nil, !closing else { return }
        invalidate()
        let ticket = revision
        let settings = app.prefs
        let snapshot = value
        let old = original
        var service = normalized()
        let removingKey = clearKey
        if removingKey { service.keyID = nil }
        let secret = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let override = local ? "" : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let current: @MainActor @Sendable () -> Bool = {
            ticket == revision && !closing && snapshot == value && old == original && removingKey == clearKey &&
                secret == key.trimmingCharacters(in: .whitespacesAndNewlines) &&
                override == (local ? "" : raw.trimmingCharacters(in: .whitespacesAndNewlines)) &&
                settings.proxies == app.prefs.proxies && settings.installed == app.prefs.installed
        }
        testing = operation
        check = Task {
            defer { if ticket == revision { testing = nil; check = nil } }
            do {
                guard current(), !Task.isCancelled else { return }
                let report = try await operation.perform(
                    service, prefs: settings, transientKey: secret.isEmpty ? nil : secret,
                    transientProxy: override.isEmpty ? nil : override,
                    validate: {
                        try Task.checkCancellation()
                        guard await current() else { throw CancellationError() }
                    })
                guard !Task.isCancelled, current() else { return }
                models = report.models
                result = report.summary
            } catch {
                if !Task.isCancelled && current() { result = describe(error) }
            }
        }
    }
}

/// Presets carry exact token counts. "1M" is decimal. Binary and provider-specific
/// windows are separate choices so no endpoint is rounded up without permission.
struct ContextCountPicker: View {
    let label: String
    let presets: [Int]
    let hint: Int?
    let input: Bool
    @Binding var count: Int?
    @State private var editing = false
    @State private var custom = ""

    private var values: [Int] {
        guard let count, count > 0, !presets.contains(count) else { return presets }
        return (presets + [count]).sorted(by: >)
    }
    private var limit: Int { input ? ContextSize.maximumInput : 4_000_000 }
    private var parsed: Int? {
        let trimmed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 12, trimmed.utf8.allSatisfy({ (48...57).contains($0) }),
            let value = Int(trimmed), (1024...limit).contains(value)
        else { return nil }
        return value
    }
    var body: some View {
        Picker(L(label), selection: Binding(
            get: { count ?? -1 },
            set: { n in
                if n == -2 {
                    custom = String(count ?? hint ?? (input ? 24576 : 1_000_000))
                    editing = true
                } else { count = n == -1 ? nil : n }
            })
        ) {
            if !input {
                Text(verbatim: L("Auto") + " · " + (hint?.formatted() ?? L("Unknown"))).tag(-1)
                if hint != nil || count == 0 { Text(L("Unspecified")).tag(0) }
            }
            ForEach(values, id: \.self) { value in Text(verbatim: ContextSize.title(value)).tag(value) }
            Text(L("Exact token count…")).tag(-2)
        }
        .accessibilityIdentifier(input ? "context-input-budget" : "model-context-window")
        .alert(L(label), isPresented: $editing) {
            TextField(L("Tokens"), text: $custom)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Apply")) { if let parsed { count = parsed } }.disabled(parsed == nil)
        } message: {
            Text(verbatim: "1,024 – " + limit.formatted() + " " + L("Tokens"))
        }
    }
}

private struct MessageCacheControl: View {
    @Binding var service: Service
    let changingRecipient: Bool
    var body: some View {
        Picker(L("Prompt caching"), selection: $service.messageCache) {
            Text(L("Auto")).tag(nil as MessageCacheMode?)
            Text(L("Disabled")).tag(MessageCacheMode.off as MessageCacheMode?)
            Text(L("System and tools")).tag(MessageCacheMode.prefix as MessageCacheMode?)
            Text(L("Include chat history")).tag(MessageCacheMode.conversation as MessageCacheMode?)
        }
        .disabled(changingRecipient)
        .accessibilityIdentifier("message-cache-policy")
        if changingRecipient {
            Text(L("Save the new account or model before choosing a cache setting."))
                .font(.caption).foregroundStyle(.secondary)
        } else if service.messageCache == nil {
            Text(service.automaticMessageCache
                 ? L("Auto requests short-term caching of built-in instructions and tools only. Custom instructions or external tools turn it off.")
                 : L("Auto sends no cache request for this model or endpoint."))
                .font(.caption).foregroundStyle(.secondary)
        }
        if !changingRecipient && service.messageCache == .conversation {
            Text(L("The service can also cache messages, attached content and tool results."))
                .font(.caption).foregroundStyle(.secondary)
        } else if !changingRecipient && service.messageCache == .prefix {
            Text(L("The service can cache instructions and tool definitions, including custom ones."))
                .font(.caption).foregroundStyle(.secondary)
        }
        if service.messageCache != .off && (service.automaticMessageCache || service.messageCache != nil) {
            Text(L("The provider may charge for short-term cache writes. Private chats skip these requests."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ModelWindowControl: View {
    @Environment(Session.self) private var app
    @Binding var service: Service
    var body: some View {
        ContextCountPicker(label: "Context window", presets: ContextSize.models, hint: service.contextHint,
                           input: false, count: $service.contextWindow)
        if !service.isLocalChat && service.totalWindow > 0 {
            Toggle(L("Allow as a longer-context alternative"), isOn: Binding(
                get: { service.longerCandidate != false }, set: { service.longerCandidate = $0 ? nil : false }))
                .accessibilityIdentifier("model-context-candidate")
        }
        VStack(alignment: .leading, spacing: 4) {
            Text(L("The model window includes input and output. Vey reserves space for the reply."))
            Text(verbatim: L("Developer input budget") + " · " + app.prefs.boundedInput.formatted())
            if service.totalWindow > app.prefs.boundedInput {
                Text(L("Increase the input budget in Developer to use more history. Long prompts can cost more."))
            } else if service.totalWindow == 0 {
                Text(L("Set a limit supplied by your provider to enable context-aware routing."))
            }
        }.font(.footnote).foregroundStyle(.secondary)
    }
}
