import SwiftUI

struct ProxyList: View {
    @Environment(Session.self) var app
    @State private var edited: ProxyProfile?
    @State private var stats = [String: TrafficCount]()
    @State private var selection = Set<String>()
    @State private var chosen: String?
    @State private var bulk = false
    @State private var fallback = false
    @State private var confirm = false
    @State private var removing: ProxyProfile?
    var body: some View {
        Form {
            Section {
                Button(L("Add proxy"), systemImage: "plus.circle.fill") {
                    edited = ProxyProfile(name: "", secretID: "")
                }
                ForEach(app.prefs.proxies) { p in
                    let attached = app.prefs.services.filter { $0.proxyID == p.id }.count
                    HStack {
                        Button {
                            edited = p
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(p.name).font(.headline)
                                Text(
                                    "\(attached) " + L("services") + " · " + L("Concurrency") + " \(p.concurrency)"
                                )
                                .font(.caption).foregroundStyle(.secondary)
                                if let c = stats[p.id] { TrafficLine(data: c) }
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Button(role: .destructive) {
                            removing = p
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless).disabled(attached > 0).accessibilityLabel(L("Delete"))
                    }
                }
            } footer: {
                Text(
                    L(
                        "Use an HTTPS proxy URL with its own username and password. A proxy in use must be detached before deletion. Settings affect only Vey."
                    ))
            }
            Section {
                Toggle(L("Edit multiple routes"), isOn: $bulk)
                if bulk {
                    HStack {
                        Button(L("Select all")) { selection = Set(app.prefs.services.map(\.id)) }
                        Spacer()
                        Button(L("Clear")) { selection.removeAll() }
                    }
                    proxyPicker(selection: $chosen)
                    if chosen != nil { Toggle(L("Allow direct retry if proxy credentials fail"), isOn: $fallback) }
                    Button(L("Apply to selected services") + " (\(selection.count))") { confirm = true }.disabled(
                        selection.isEmpty)
                }
                ForEach(app.prefs.services) { s in
                    VStack(alignment: .leading, spacing: 7) {
                        if bulk {
                            Toggle(
                                s.title,
                                isOn: Binding(
                                    get: { selection.contains(s.id) },
                                    set: { selected in
                                        if selected { selection.insert(s.id) } else { selection.remove(s.id) }
                                    }))
                        } else {
                            HStack {
                                Text(s.title).lineLimit(1)
                                Spacer()
                                proxyPicker(
                                    selection: Binding(
                                        get: { s.proxyID },
                                        set: { value in
                                            guard let i = app.prefs.services.firstIndex(where: { $0.id == s.id })
                                            else { return }
                                            app.prefs.services[i].proxyID = value
                                            if value == nil { app.prefs.services[i].directOnProxyAuth = false }
                                        })
                                ).labelsHidden().fixedSize()
                            }
                            if s.proxyID != nil {
                                Toggle(
                                    L("Allow direct retry if proxy credentials fail"),
                                    isOn: Binding(
                                        get: { s.directOnProxyAuth },
                                        set: { value in
                                            guard let i = app.prefs.services.firstIndex(where: { $0.id == s.id })
                                            else { return }
                                            app.prefs.services[i].directOnProxyAuth = value
                                        })
                                ).font(.caption).toggleStyle(.switch)
                            }
                        }
                        if let c = stats[s.id] { TrafficLine(data: c) }
                    }.padding(.vertical, 3)
                }
            } header: {
                Text(L("All services"))
            } footer: {
                Text(
                    L(
                        "Counters reflect app payloads on this device. They exclude protocol overhead and are not provider billing totals."
                    ))
            }
        }
        .formStyle(.grouped)
        .task { stats = await Traffic.shared.snapshot() }
        .refreshable { stats = await Traffic.shared.snapshot() }
        .sheet(item: $edited) { p in ProxyEditor(profile: p) }
        .alert(L("Apply routing changes?"), isPresented: $confirm) {
            Button(L("Apply")) {
                for i in app.prefs.services.indices where selection.contains(app.prefs.services[i].id) {
                    app.prefs.services[i].proxyID = chosen
                    app.prefs.services[i].directOnProxyAuth = chosen != nil && fallback
                }
                selection.removeAll(); bulk = false
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(
                chosen == nil || fallback
                    ? L("Direct requests can disclose your source IP.")
                    : L("Selected services will use the chosen proxy."))
        }
        .alert(
            L("Delete this proxy?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { p in
            Button(L("Delete"), role: .destructive) { do { try app.removeProxy(p) } catch { app.fail(error) } }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
    func proxyPicker(selection: Binding<String?>) -> some View {
        Picker(L("Proxy"), selection: selection) {
            Text(L("Direct")).tag(String?.none)
            ForEach(app.prefs.proxies) { p in Text(p.name).tag(Optional(p.id)) }
        }
    }
}

struct TrafficLine: View {
    let data: TrafficCount
    var body: some View {
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(data.received + data.sent), countStyle: .file)
        Text(
            "\(data.requests) " + L("requests") + " · \(bytes) · \(data.failures) " + L("failed")
                + " · \(data.lastMilliseconds) ms"
        )
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
}
struct ProxyEditor: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State var profile: ProxyProfile
    @State private var url = ""
    @State private var failed = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Display name"), text: $profile.name)
                    SecureField(
                        L(profile.secretID.isEmpty ? "HTTPS proxy URL" : "Replace the proxy URL"), text: $url
                    )
                    .textContentType(.password).autocorrectionDisabled()
                    Stepper(L("Concurrency") + "  \(profile.concurrency)", value: $profile.concurrency, in: 1...64)
                    Stepper(
                        L("Requests per minute") + "  " + (profile.rpm == 0 ? L("Unlimited") : "\(profile.rpm)"),
                        value: $profile.rpm, in: 0...600, step: 5)
                } footer: {
                    Text("https://user:password@proxy.example:443").font(.caption.monospaced())
                }
                if failed { Text(L("Check the proxy address and credentials.")).foregroundStyle(.red) }
            }.formStyle(.grouped).navigationTitle(L("Proxy"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Save")) {
                            do { try app.saveProxy(profile, url: url); dismiss() } catch { failed = true }
                        }
                    }
                }
        }
        #if os(macOS)
            .frame(width: 490, height: 335)
        #endif
    }
}
