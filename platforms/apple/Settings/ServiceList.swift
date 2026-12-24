import SwiftUI

struct ServiceList: View {
    @Environment(Session.self) var app
    @State private var edit: Service?
    @State private var deleting: Service?
    @State private var query = ""
    @State private var kind: ServiceKind?
    @State private var pickingKind = false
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
                                                app.prefs.services[i].enabled = value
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

struct ServiceEditor: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State var value: Service
    @State private var key = ""
    @State private var alternate = ""
    @State private var raw = ""
    @State private var clearKey = false
    @State private var clearAlternate = false
    @State private var testing = false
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
                    if value.kind.adapters.count > 1 {
                        Picker(L("API format"), selection: $value.provider) {
                            ForEach(value.kind.adapters, id: \.self) { Text($0).tag($0) }
                        }.onChange(of: value.provider) { _, p in
                            if value.pluginID == nil {
                                let preset = Service.preset(value.kind, p)
                                value.model = preset.model
                                if original == nil || value.baseURL.isEmpty {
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
                    if value.kind == .speech || value.kind == .duplex {
                        TextField(L("Voice ID"), text: $value.voice)
                    }
                    if value.kind == .im { TextField(L("Your user ID"), text: $value.voice) }
                    Toggle(L("Enabled"), isOn: $value.enabled)
                }
                Section {
                    keyInput
                    if value.kind == .chat || value.kind == .image {
                        SecureField(
                            value.alternateKeyID == nil
                                ? L("Backup key for rate limits") : L("Replace saved backup key"), text: $alternate)
                        if value.alternateKeyID != nil { Toggle(L("Remove backup key"), isOn: $clearAlternate) }
                    }
                } header: {
                    Text(L("Credentials"))
                } footer: {
                    Text(
                        L(
                            "Keys stay in this device’s keychain. Re-enter a key when you change the destination. Local services can use a blank key."
                        ))
                }
                Section {
                    Picker(L("Proxy"), selection: $value.proxyID) {
                        Text(L("Direct")).tag(String?.none)
                        ForEach(app.prefs.proxies) { p in Text(p.name).tag(Optional(p.id)) }
                    }
                    SecureField(L("Or paste an HTTPS proxy URL"), text: $raw)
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
                }
                Section {
                    if value.kind != .im {
                        Button {
                            test()
                        } label: {
                            if testing {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(
                                    L(value.kind == .search ? "Test search" : "Check connection"),
                                    systemImage: "arrow.triangle.2.circlepath")
                            }
                        }.disabled(testing)
                    }
                    if let result { Text(result).font(.callout).textSelection(.enabled) }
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
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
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
            .textContentType(.password).autocorrectionDisabled().accessibilityIdentifier("service-key")
        if value.keyID != nil { Toggle(L("Remove saved key"), isOn: $clearKey) }
    }
    func normalized() -> Service {
        var s = value
        if s.pluginID?.hasSuffix(":sub2api") == true {
            while s.baseURL.last == "/" { s.baseURL.removeLast() }
            if !s.baseURL.isEmpty && !s.baseURL.hasSuffix("/v1") { s.baseURL += "/v1" }
        }
        return s
    }
    func save() {
        do {
            try app.saveService(
                normalized(), key: key, alternate: alternate, inlineProxy: raw, removeKey: clearKey,
                removeAlternate: clearAlternate);
            dismiss()
        } catch { self.error = describe(error) }
    }
    func test() {
        testing = true; result = nil; models = []
        Task {
            var temp = [String]()
            defer { for id in temp { try? Vault.remove(id) }; testing = false }
            do {
                var s = normalized(), prefs = app.prefs
                s.enabled = true
                if s.model.isEmpty && s.requiresModel { s.model = "discovery" }
                if !key.isEmpty {
                    s.keyID = try Vault.write(key); temp.append(s.keyID!)
                } else if clearKey {
                    s.keyID = nil
                } else if original?.baseURL != s.baseURL && s.keyID != nil {
                    throw NetworkFault.originMismatch
                }
                if !raw.isEmpty {
                    _ = try Wire.validateProxy(raw)
                    let id = try Vault.write(raw); temp.append(id)
                    let p = ProxyProfile(name: "Test", secretID: id)
                    prefs.proxies.append(p); s.proxyID = p.id
                }
                let listing = try await Connectors.models(s, prefs: prefs)
                let counters = listing.counters.keys.sorted().map { "\($0)  \(listing.counters[$0] ?? 0)" }.joined(
                    separator: " · ")
                models = listing.models
                result = L("Connected") + " · \(models.count) " + L("entries") + "  " + counters
            } catch { result = describe(error) }
        }
    }
}
