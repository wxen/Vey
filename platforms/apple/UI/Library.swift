import SwiftUI
import UniformTypeIdentifiers

struct LibraryPage: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var found = [HistoryHit]()
    @State private var onlyFavorites = false
    @State private var starred = [(String, Message)]()
    @State private var loading = false
    private var matches: [Conversation] {
        app.conversations.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.tags.joined().localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        List {
            Section {
                TextField(L("Search titles and messages"), text: $query)
                Toggle(L("Starred messages"), isOn: $onlyFavorites)
                Destination(.documents)
                Destination(.memory)
            }
            if onlyFavorites {
                Section(L("Starred messages")) {
                    ForEach(
                        starred.filter { query.isEmpty || $0.1.text.localizedCaseInsensitiveContains(query) },
                        id: \.1.id
                    ) { pair in
                        if let t = app.conversations.first(where: { $0.id == pair.0 }) {
                            link(t, pair.1.id, pair.1.text)
                        }
                    }
                }
            } else {
                if !found.isEmpty {
                    Section(L("Messages")) {
                        ForEach(found) { hit in
                            if let t = app.conversations.first(where: { $0.id == hit.threadID }) {
                                link(t, hit.id, hit.text)
                            }
                        }
                    }
                }
                Section(L("Chats")) {
                    ForEach(matches) { t in link(t, nil, t.tags.joined(separator: " · ")) }
                }
            }
            if loading { ProgressView() }
        }
        .task(id: query) {
            guard !query.isEmpty else { found = []; return }
            do {
                try await Task.sleep(nanoseconds: 210_000_000)
                let result = try await app.store.search(query)
                try Task.checkCancellation(); found = result
            } catch {}
        }
        .task(id: onlyFavorites) {
            guard onlyFavorites else { return }
            loading = true; starred = []
            defer { loading = false }
            do {
                for t in app.conversations {
                    try Task.checkCancellation()
                    let messages = try await app.store.transcript(t.id)
                    starred += messages.filter(\.starred).map { (t.id, $0) }
                }
            } catch { app.fail(error) }
        }
    }
    func link(_ chat: Conversation, _ messageID: String?, _ preview: String) -> some View {
        Button {
            Task {
                await app.choose(chat, scrollTo: messageID); dismiss()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(chat.title).lineLimit(1).font(.headline)
                if !preview.isEmpty { Text(preview).lineLimit(3).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Notebook: View {
    @Environment(Session.self) var app
    let documents: Bool
    @State private var item: Recall?
    @State private var file = false
    @State private var question = ""
    @State private var progress = ""
    @State private var active = false
    @State private var remove: Recall?
    private var records: [Recall] { documents ? app.documents : app.memory }
    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                if documents {
                    Toggle(L("Use knowledge in chats"), isOn: $app.prefs.useDocuments)
                    Button(L("Read a file"), systemImage: "doc.badge.plus") { file = true }.disabled(active)
                    if active {
                        HStack {
                            ProgressView().controlSize(.small);
                            Text(progress).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                } else {
                    Toggle(L("Use cross-chat memory"), isOn: $app.prefs.useMemory)
                    if app.prefs.useMemory {
                        Picker(L("Memory model"), selection: $app.prefs.memoryModel) {
                            Text(L("None")).tag(String?.none)
                            ForEach(app.prefs.ordered(.chat)) { s in Text(s.title).tag(Optional(s.id)) }
                        }
                        Toggle(L("Suggest and save durable facts"), isOn: $app.prefs.autoRemember).disabled(
                            app.prefs.memoryModel == nil)
                    }
                }
                Button(L(documents ? "New document" : "New note"), systemImage: "plus") { item = Recall(text: "") }
            } footer: {
                Text(
                    L(
                        documents
                            ? "Files are parsed on this device. Save the extracted text to let enabled chats search it. Review the preview for missing pages."
                            : "Only selected notes can enter model requests. Automatic memory sends recent user messages to the chosen model. Private chats never use these notes."
                    ))
            }
            Section {
                TextField(L("Search"), text: $question)
                if records.isEmpty { Text(L("Nothing saved yet.")).foregroundStyle(.secondary) }
                ForEach(
                    records.filter {
                        question.isEmpty || $0.text.localizedCaseInsensitiveContains(question)
                            || $0.title.localizedCaseInsensitiveContains(question)
                    }
                ) { v in
                    HStack {
                        Button {
                            item = v
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                if !v.title.isEmpty { Text(v.title).font(.headline).lineLimit(1) }
                                Text(v.text).lineLimit(4).foregroundStyle(.secondary)
                                if v.pinned { Label(L("Pinned"), systemImage: "pin.fill").font(.caption) }
                                if !v.scope.isEmpty {
                                    Label(
                                        app.conversations.first(where: { $0.id == v.scope })?.title
                                            ?? L("One chat only"), systemImage: "bubble.left"
                                    )
                                    .font(.caption).lineLimit(1)
                                }
                                if let end = v.expiresAt {
                                    Text(L(end <= Date() ? "Expired" : "Expires") + " · " + end.formatted())
                                        .font(.caption).foregroundStyle(
                                            end <= Date() ? Color.orange : Color.secondary)
                                }
                                if !v.enabled { Text(L("Disabled")).font(.caption) }
                            }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain)
                        Button(role: .destructive) {
                            remove = v
                        } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless).accessibilityLabel(L("Delete"))
                    }
                }
            }
        }.formStyle(.grouped)
            .fileImporter(isPresented: $file, allowedContentTypes: [.item]) { res in
                guard case .success(let url) = res else { return }
                Task {
                    active = true; progress = L("Reading locally") + " · " + url.lastPathComponent
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() }; active = false }
                    do {
                        let text = try await DocumentReader.read(url)
                        item = Recall(title: url.lastPathComponent, text: text)
                    } catch { app.fail(error) }
                }
            }
            .sheet(item: $item) { i in RecallEditor(item: i, documents: documents) }
            .alert(
                L("Delete this entry?"),
                isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove
            ) { record in
                Button(L("Delete"), role: .destructive) { Task { await app.forget(record, document: documents) } }
                Button(L("Cancel"), role: .cancel) {}
            }
    }
}
struct RecallEditor: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State var item: Recall
    let documents: Bool
    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Title"), text: $item.title)
                Toggle(L("Enabled"), isOn: $item.enabled)
                if !documents { Toggle(L("Prioritize this note"), isOn: $item.pinned) }
                Picker(L("Use in"), selection: $item.scope) {
                    Text(L("All chats")).tag("")
                    if !item.scope.isEmpty && !app.conversations.contains(where: { $0.id == item.scope }) {
                        Text(L("Unavailable chat")).tag(item.scope)
                    }
                    ForEach(app.conversations.filter { !$0.privateMode }) { row in
                        Text(row.title).lineLimit(1).tag(row.id)
                    }
                }
                Toggle(
                    L("Set an expiration"),
                    isOn: Binding(
                        get: { item.expiresAt != nil },
                        set: { on in
                            item.expiresAt = on ? Date().addingTimeInterval(24 * 3600) : nil
                        }))
                if item.expiresAt != nil {
                    DatePicker(
                        L("Expires"),
                        selection: Binding(get: { item.expiresAt ?? .now }, set: { item.expiresAt = $0 }))
                    Text(
                        L(
                            "After this time the entry stays visible but is excluded from new requests, even if pinned."
                        )
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
                TextField(
                    L("Tags, separated by commas"),
                    text: Binding(
                        get: { item.tags.joined(separator: ",") },
                        set: { item.tags = $0.components(separatedBy: ",") }))
                TextEditor(text: $item.text).font(.body).frame(minHeight: 240)
                Text("\(item.text.utf8.count) / \(documents ? 65536:8192) " + L("bytes")).font(.caption)
                    .foregroundStyle(.secondary)
                ShareLink(item: item.text) { Label(L("Share"), systemImage: "square.and.arrow.up") }
            }.formStyle(.grouped).navigationTitle(L(documents ? "Document" : "Memory"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Save")) {
                            item.updated = ClockStamp.now
                            item.tags = item.tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter {
                                !$0.isEmpty
                            }
                            Task {
                                await app.addRecall(item, document: documents); dismiss()
                            }
                        }.disabled(
                            item.text.isEmpty || item.tags.count > 64
                                || item.text.utf8.count > (documents ? 65536 : 8192))
                    }
                }
        }
        #if os(macOS)
            .frame(width: 590, height: 570)
        #endif
    }
}

struct InstructionsPage: View {
    @Environment(Session.self) var app
    @State private var newItem = CustomInstruction(name: "", text: "")
    var body: some View {
        @Bindable var app = app
        Form {
            Section(L("All chats")) {
                TextEditor(text: $app.prefs.customPrompt).frame(minHeight: 90)
            }
            Section(L("This chat")) {
                TextEditor(text: $app.current.instructions).frame(minHeight: 85)
                if !app.current.checkpoint.isEmpty {
                    Text(L("Checkpoint")).font(.headline)
                    TextEditor(text: $app.current.checkpoint).frame(minHeight: 90)
                    Button(L("Remove checkpoint"), role: .destructive) { app.current.checkpoint = "" }
                }
            }
            Section(L("Skills")) {
                ForEach($app.prefs.skills) { $item in
                    DisclosureGroup {
                        TextField(L("Name"), text: $item.name)
                        TextEditor(text: $item.text).frame(minHeight: 100)
                        Button(L("Delete"), role: .destructive) {
                            let id = item.id; app.prefs.skills.removeAll { $0.id == id }
                        }
                    } label: {
                        Toggle(item.name, isOn: $item.enabled)
                    }
                }
                TextField(L("New skill"), text: $newItem.name)
                TextField(L("Instructions"), text: $newItem.text, axis: .vertical).lineLimit(2...6)
                Button(L("Add skill")) {
                    app.prefs.skills.append(newItem); newItem = CustomInstruction(name: "", text: "")
                }
                .disabled(newItem.name.isEmpty || newItem.text.isEmpty)
            }
        }.formStyle(.grouped)
            .onDisappear {
                let t = app.current; if !app.messages.isEmpty { Task { await app.persist(t) } }
            }
    }
}

struct TransferFile: FileDocument {
    static var readableContentTypes: [UTType] {
        [.plainText, .json, .html, UTType(filenameExtension: "md") ?? .plainText]
    }
    let data: Data
    init(_ s: String) { data = Data(s.utf8) }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ExportPage: View {
    @Environment(Session.self) var app
    @State private var format = "md"
    @State private var content = ""
    @State private var export = false
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Picker(L("Format"), selection: $format) {
                Text("Markdown").tag("md"); Text(L("Plain text")).tag("txt"); Text("JSON").tag("json")
            }
            .pickerStyle(.segmented)
            ScrollView {
                Text(verbatim: content).font(.system(.callout, design: .monospaced)).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading
                ).padding(15)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(
                .primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
            HStack {
                Button(L("Copy"), systemImage: "doc.on.doc") { Platform.copy(content) }
                ShareLink(item: content) { Label(L("Share"), systemImage: "square.and.arrow.up") }
                Spacer()
                Button(L("Save file")) { export = true }.buttonStyle(.borderedProminent)
            }
        }.padding(20).task(id: format) { do { content = try await app.exported(format) } catch { app.fail(error) } }
            .fileExporter(
                isPresented: $export, document: TransferFile(content),
                contentType: UTType(filenameExtension: format) ?? .plainText, defaultFilename: "Vey." + format
            ) { result in
                if case .failure(let error) = result { app.fail(error) }
            }
    }
}
