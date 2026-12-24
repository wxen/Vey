import SwiftUI

struct PluginPage: View {
    @Environment(Session.self) var app
    @State private var list = [Plugin]()
    @State private var query = ""
    @State private var loading = false
    @State private var job: Task<Void, Never>?
    @State private var revision = 0
    @State private var status = [String]()
    @State private var edit: Service?
    @State private var sourceToDelete: Service?
    @State private var add: Plugin?
    @State private var remove: Plugin?
    private var available: [Plugin] {
        list.filter { p in
            query.isEmpty || p.name.localizedCaseInsensitiveContains(query)
                || p.id.localizedCaseInsensitiveContains(query) || p.adapter.localizedCaseInsensitiveContains(query)
                || origin(p).localizedCaseInsensitiveContains(query)
                || p.description.values.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
    }
    private var repos: [Service] { app.prefs.services.filter { $0.kind == .catalog } }
    var body: some View {
        Form {
            Section {
                TextField(L("Search plugins"), text: $query)
                Button {
                    refresh()
                } label: {
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L("Refresh catalogs"), systemImage: "arrow.clockwise")
                    }
                }.disabled(loading)
                ForEach(status.indices, id: \.self) { i in
                    Text(verbatim: status[i]).font(.caption).foregroundStyle(.secondary)
                }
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
                                .buttonStyle(.borderless).accessibilityIdentifier("configure-" + p.localID)
                            Spacer()
                            Button(L("Uninstall"), role: .destructive) { remove = p }
                                .buttonStyle(.borderless).accessibilityIdentifier("remove-" + p.localID)
                        }
                        ForEach(app.prefs.services.filter { $0.pluginID == p.localID }) { s in
                            Button(s.title) { edit = s }
                        }
                    }
                }
            }
            Section(L("Available")) {
                ForEach(available, id: \.localID) { p in
                    let change = app.prefs.change(for: p)
                    HStack {
                        item(p)
                        Spacer()
                        switch change {
                        case .same:
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                .accessibilityLabel(L("Installed"))
                        case .install, .upgrade:
                            Button(L(change == .install ? "Install" : "Update")) { add = p }
                                .buttonStyle(.bordered).disabled(loading)
                                .accessibilityIdentifier("install-" + p.localID)
                        case .downgrade, .changed, .incompatible:
                            Label(L(change == .downgrade ? "Older version" :
                                change == .changed ? "Changed without a version update" : "Adapter changed"),
                                systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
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
        .task { reload() }
        .onDisappear { cancel() }
        .onChange(of: repos) { _, _ in reload() }
        .onChange(of: app.prefs.proxies) { _, _ in reload() }
        .sheet(item: $edit, onDismiss: { reload() }) { s in ServiceEditor(value: s) }
        .alert(
            L("Install this connector?"), isPresented: Binding(get: { add != nil }, set: { if !$0 { add = nil } }),
            presenting: add
        ) { p in
            Button(L("Install")) {
                do {
                    guard list.contains(p), !loading else { throw VeyFault.disabled }
                    var next = app.prefs
                    let first = next.change(for: p) == .install
                    try next.install(p)
                    try app.update(next)
                    if first { configure(p) }
                } catch { app.fail(error) }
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
                do {
                    var next = app.prefs
                    next.uninstall(p)
                    try app.update(next)
                } catch { app.fail(error) }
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
                do { try app.deleteService(s); reload() } catch { app.fail(error) }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
    private func installationSummary(_ plugin: Plugin) -> String {
        let title = "\(plugin.name) · \(plugin.version)"
        let details = plugin.description[Language.code] ?? plugin.description["en"] ?? ""
        return [title, origin(plugin), plugin.adapter, details].joined(separator: "\n")
    }
    func item(_ p: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(p.name).font(.headline)
                Text("v" + p.version).font(.caption).foregroundStyle(.secondary)
            }
            Text(p.description[Language.code] ?? p.description["en"] ?? "").font(.callout)
            Text(verbatim: origin(p) + " · " + p.adapter)
            .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 5)
    }
    private func origin(_ plugin: Plugin) -> String {
        if plugin.source == "official" { return L("Vey official") }
        guard let service = repos.first(where: { $0.id == plugin.source }),
            let url = URL(string: service.baseURL), let host = url.host else { return L("Unknown source") }
        return service.title + " · " + host + url.path
    }
    func configure(_ p: Plugin) {
        guard app.prefs.installed.contains(p) else { return }
        edit = p.connection(priority: app.prefs.ordered(.chat).count)
    }
    private func bundled() -> [Plugin] {
        guard let url = Bundle.main.url(forResource: "OfficialCatalog", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let items = try? Connectors.decodeCatalog(data, source: "official")
        else { return [] }
        return items
    }
    private func cancel() {
        job?.cancel()
        job = nil
        revision &+= 1
        loading = false
    }
    private func reload() {
        cancel()
        add = nil
        let shelf = CatalogShelf.offline(app.prefs, bundled: bundled())
        list = shelf.items
        status = shelf.messages
    }
    private func refresh() {
        cancel()
        let ticket = revision
        let snapshot = app.prefs
        let offline = bundled()
        loading = true
        status = []
        job = Task {
            defer { if ticket == revision { loading = false; job = nil } }
            do {
                let shelf = try await CatalogShelf.refresh(snapshot, bundled: offline)
                guard !Task.isCancelled, ticket == revision,
                    shelf.canApply(snapshot: snapshot, current: app.prefs)
                else { return }
                var next = app.prefs
                for (service, entries) in shelf.received { next.cache(entries, from: service) }
                try app.update(next)
                list = shelf.items
                status = shelf.messages
            } catch is CancellationError {
            } catch {
                if ticket == revision { app.fail(error) }
            }
        }
    }
}
