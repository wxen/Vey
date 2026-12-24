import SwiftUI

struct PluginPage: View {
    @Environment(Session.self) var app
    @State private var list = [Plugin]()
    @State private var query = ""
    @State private var loading = false
    @State private var status = [String]()
    @State private var edit: Service?
    @State private var sourceToDelete: Service?
    @State private var add: Plugin?
    @State private var remove: Plugin?
    private var available: [Plugin] {
        list.filter { p in
            query.isEmpty || p.name.localizedCaseInsensitiveContains(query)
                || p.description.values.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
    }
    private var repos: [Service] { app.prefs.services.filter { $0.kind == .catalog } }
    var body: some View {
        Form {
            Section {
                TextField(L("Search plugins"), text: $query)
                Button {
                    Task { await refresh() }
                } label: {
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L("Refresh catalogs"), systemImage: "arrow.clockwise")
                    }
                }.disabled(loading)
                ForEach(status, id: \.self) { text in Text(text).font(.caption).foregroundStyle(.secondary) }
            } footer: {
                Text(
                    L(
                        "A plugin selects a built-in adapter. Only enter gateway credentials for an endpoint you trust."
                    ))
            }
            if !app.prefs.installed.isEmpty {
                Section(L("Installed")) {
                    ForEach(app.prefs.installed, id: \.localID) { p in
                        item(p)
                        HStack {
                            Button(L("Configure a connection")) { configure(p) }
                            Spacer()
                            Button(L("Uninstall"), role: .destructive) { remove = p }
                        }
                        ForEach(app.prefs.services.filter { $0.pluginID == p.localID }) { s in
                            Button(s.title) { edit = s }
                        }
                    }
                }
            }
            Section(L("Available")) {
                ForEach(available, id: \.localID) { p in
                    let local = app.prefs.installed.first(where: { $0.localID == p.localID })
                    HStack {
                        item(p)
                        Spacer()
                        if local?.version == p.version {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button(L(local == nil ? "Install" : "Update")) { add = p }.buttonStyle(.bordered)
                        }
                    }
                }
                if !loading && available.isEmpty { Text(L("No matching plugins")).foregroundStyle(.secondary) }
            }
            Section(L("Plugin repositories")) {
                ForEach(repos) { s in
                    HStack {
                        Button {
                            edit = s
                        } label: {
                            VStack(alignment: .leading) {
                                Text(s.title);
                                Text(URL(string: s.baseURL)?.host ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Button(role: .destructive) {
                            sourceToDelete = s
                        } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless).accessibilityLabel(L("Delete"))
                    }
                }
                Button(L("Add repository"), systemImage: "plus") { edit = Service.preset(.catalog) }
                if Service.official.contains(where: { original in !repos.contains(where: { $0.id == original.id }) }
                ) {
                    Button(L("Restore official repositories")) {
                        for s in Service.official where !repos.contains(where: { $0.id == s.id }) {
                            app.prefs.services.append(s)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { loadBundled() }
        .sheet(item: $edit, onDismiss: { loadBundled() }) { s in ServiceEditor(value: s) }
        .alert(
            L("Install this connector?"), isPresented: Binding(get: { add != nil }, set: { if !$0 { add = nil } }),
            presenting: add
        ) { p in
            Button(L("Install")) {
                app.prefs.installed.removeAll { $0.localID == p.localID }
                app.prefs.installed.append(p)
                configure(p)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { plugin in
            Text(verbatim: installationSummary(plugin))
        }
        .alert(
            L("Uninstall connector?"),
            isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove
        ) { p in
            Button(L("Uninstall"), role: .destructive) {
                app.prefs.installed.removeAll { $0.localID == p.localID }
                for i in app.prefs.services.indices where app.prefs.services[i].pluginID == p.localID {
                    app.prefs.services[i].enabled = false
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L("Related routes will be disabled. Delete them under Services to erase their keys."))
        }
        .alert(
            L("Delete this repository?"),
            isPresented: Binding(get: { sourceToDelete != nil }, set: { if !$0 { sourceToDelete = nil } }),
            presenting: sourceToDelete
        ) { s in
            Button(L("Delete"), role: .destructive) {
                do { try app.deleteService(s); loadBundled() } catch { app.fail(error) }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
    private func installationSummary(_ plugin: Plugin) -> String {
        let title = "\(plugin.name) · \(plugin.version)"
        let details = plugin.description[Language.code] ?? plugin.description["en"] ?? ""
        return [title, plugin.adapter, details].joined(separator: "\n")
    }
    func item(_ p: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(p.name).font(.headline)
                Text("v" + p.version).font(.caption).foregroundStyle(.secondary)
            }
            Text(p.description[Language.code] ?? p.description["en"] ?? "").font(.callout)
            Text(
                p.source == "official"
                    ? "Vey" : (repos.first(where: { $0.id == p.source })?.title ?? L("Unknown source"))
            )
            .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 5)
    }
    func configure(_ p: Plugin) {
        var s = Service.preset(.chat, p.adapter == "sub2api" ? "openai" : p.adapter)
        s.name = p.name; s.pluginID = p.localID; s.model = ""; s.baseURL = ""
        s.priority = app.prefs.ordered(.chat).count
        edit = s
    }
    func official(_ s: Service) -> Bool {
        Service.official.contains(where: { $0.id == s.id && $0.baseURL == s.baseURL })
    }
    func bundled() -> [Plugin] {
        guard repos.contains(where: { $0.enabled && official($0) }),
            let url = Bundle.main.url(forResource: "OfficialCatalog", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let items = try? Connectors.decodeCatalog(data, source: "official")
        else { return [] }
        return items
    }
    func loadBundled() { list = bundled(); status = list.isEmpty ? [] : [L("Bundled catalog · offline")] }
    func refresh() async {
        loading = true; status = []
        defer { loading = false }
        var found = [Plugin](), done = false
        for s in app.prefs.ordered(.catalog).sorted(by: { a, b in
            let order = ["catalog-github": 0, "catalog-gitee": 1]
            return (order[a.id] ?? 2) < (order[b.id] ?? 2)
        }) {
            if official(s) && done { continue }
            do {
                let items = try await Connectors.catalog(s, prefs: app.prefs)
                if official(s) { done = true }
                for var item in items { if official(s) { item.source = "official" }; found.append(item) }
                status.append(s.title + " · " + L("Updated"))
            } catch { status.append(s.title + " · " + describe(error)) }
        }
        if !done && !bundled().isEmpty { found += bundled(); status.append(L("Bundled catalog · offline")) }
        list = found
    }
}
