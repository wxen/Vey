import SwiftUI
import UniformTypeIdentifiers

struct LibraryPage: View {
    @Environment(Session.self) var app
    @State private var query: String
    init(query: String = "") { _query = State(initialValue: query) }
    @State private var onlyFavorites = false
    @State private var inspection: HistoryInspection?
    @Environment(\.scenePhase) private var scene
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var matches: [Conversation] {
        let key = term
        return app.conversations.filter {
            key.isEmpty || $0.title.localizedCaseInsensitiveContains(key)
                || $0.tags.contains { $0.localizedCaseInsensitiveContains(key) }
        }
    }
    var body: some View {
        List {
            Section {
                TextField(L("Search titles and messages"), text: $query)
                    .accessibilityIdentifier("saved-message-query")
                Toggle(L("Starred messages"), isOn: $onlyFavorites)
                Destination(.documents)
                Destination(.memory)
            }
            if onlyFavorites || !term.isEmpty {
                let filter = HistoryFilter(term: term, starred: onlyFavorites)
                HistoryResults(filter: filter, inspection: $inspection).id(filter)
            }
            if !onlyFavorites {
                let chats = matches
                if !chats.isEmpty {
                    Section(L("Chats")) {
                        ForEach(chats) { t in
                            LibraryLink(chat: t, messageID: nil, preview: Text(t.tags.joined(separator: " · ")))
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $inspection) { page in HistoryPreview(page: page, starred: onlyFavorites) }
        .onChange(of: scene) { _, phase in if phase == .background { inspection = nil } }
    }
}

/// A small local excerpt keeps the search page, live chat and draft intact.
private struct HistoryPreview: View {
    @Environment(Session.self) private var app
    let page: HistoryInspection
    let starred: Bool
    @State private var going = false
    @State private var unavailable = false

    private func open(_ message: String?) {
        let thread = Conversation(id: page.threadID, title: page.title)
        app.openFromLibrary(thread, message: message)
    }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section(L("Conversation excerpt")) {
                    ForEach(page.rows) { row in
                        let selected = row.id == page.id
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(L(row.role == "user" ? "You" : row.role == "assistant" ? "Assistant" : "Message"))
                                if selected { Text(L("Selected message")).fontWeight(.medium) }
                                Spacer()
                                Text(Date(timeIntervalSince1970: Double(row.time) / 1000),
                                     format: .dateTime.year().month().day().hour().minute())
                            }.font(.caption).foregroundStyle(.secondary)
                            if !row.complete { Text(L("Incomplete")).font(.caption).foregroundStyle(.secondary) }
                            if row.notice {
                                Text(L("This search returned results. The page reader returned no usable text."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if row.prefix.isEmpty && row.match.isEmpty && row.suffix.isEmpty {
                                Text(L("No saved message text")).foregroundStyle(.secondary)
                            } else {
                                markedHistoryText(row.prefix, row.match, row.suffix)
                                    .textSelection(.enabled).lineSpacing(3)
                            }
                        }.padding(.vertical, 5).id(row.id)
                    }
                }
                Section {
                    Button(L("Open chat")) { open(nil) }
                        .disabled(going)
                        .accessibilityIdentifier("saved-message-open")
                    Button(L("Show this message in chat")) { going = true }
                        .disabled(going)
                        .accessibilityIdentifier("saved-message-focus")
                } footer: {
                    Text(L("Going to this message loads all newer messages. In long chats this can take time."))
                }
            }
            .onAppear { scroll.scrollTo(page.id, anchor: UnitPoint(x: 0.5, y: 0.25)) }
        }
        .privacySensitive()
        .navigationTitle(page.title.isEmpty ? L("Untitled") : page.title)
        .alert(L("This saved message changed or is no longer available."), isPresented: $unavailable) {
            Button(L("OK"), role: .cancel) {}
        }
        .task(id: going) {
            guard going, let target = page.rows.first(where: { $0.id == page.id }) else { return }
            defer { going = false }
            // A removal while the excerpt was open must not trigger a walk
            // through a long conversation for a message that no longer exists.
            let hit = HistoryHit(id: page.id, threadID: page.threadID, title: page.title,
                                 prefix: "", match: target.match, suffix: "")
            let source = app.navigationSource
            do {
                _ = try await app.store.historyInspection(hit, starred: starred)
                if !Task.isCancelled, app.navigationSource == source { open(page.id) }
            } catch {
                if !Task.isCancelled { unavailable = true }
            }
        }
    }
}

private func markedHistoryText(_ prefix: String, _ value: String, _ suffix: String) -> Text {
    var text = AttributedString(prefix)
    var match = AttributedString(value)
    match.foregroundColor = .primary
    match.backgroundColor = Color.primary.opacity(0.08)
    match.underlineStyle = .single
    text += match
    text += AttributedString(suffix)
    return Text(text)
}

private struct HistoryFilter: Hashable {
    let term: String
    let starred: Bool
}

/// The view identity includes the query and star filter. Changing either
/// retires all previous excerpts and cancels the pending page.
private struct HistoryResults: View {
    @Environment(Session.self) private var app
    let filter: HistoryFilter
    @Binding var inspection: HistoryInspection?
    @Environment(\.scenePhase) private var scene
    private struct Selection {
        let id = UUID()
        let hit: HistoryHit
        let source: Session.NavigationSource
    }
    @State private var pending: Selection?
    @State private var unavailable = false
    @State private var hits = [HistoryHit]()
    @State private var next: HistoryCursor?
    @State private var step = 0
    @State private var loading = true
    @State private var problem: String?

    private func preview(_ hit: HistoryHit) -> Text {
        func line(_ value: String) -> String {
            value.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
        }
        return markedHistoryText(line(hit.prefix), line(hit.match), line(hit.suffix))
    }
    var body: some View {
        Section(L(filter.starred ? "Starred messages" : "Messages")) {
            ForEach(hits) { hit in
                // Navigation reopens the real thread and rechecks its state.
                let thread = Conversation(id: hit.threadID, title: hit.title)
                LibraryLink(chat: thread, messageID: hit.id, preview: preview(hit), inspect: {
                    pending = Selection(hit: hit, source: app.navigationSource)
                })
            }
            if loading {
                ProgressView().accessibilityLabel(L("Searching saved messages"))
            } else if let problem {
                Text(problem).foregroundStyle(.secondary)
                if filter.term.utf8.count <= 1024 {
                    Button(L("Try again")) { loading = true; step += 1 }
                }
            } else if next != nil {
                Button(L("Search earlier messages")) { loading = true; step += 1 }
                    .accessibilityIdentifier("saved-message-more")
            } else if hits.isEmpty {
                Text(L("No matching entries")).foregroundStyle(.secondary)
            }
        }
        .alert(L("This saved message changed or is no longer available."), isPresented: $unavailable) {
            Button(L("OK"), role: .cancel) {}
        }
        .onChange(of: scene) { _, phase in if phase == .background { pending = nil } }
        .task(id: pending?.id) {
            guard let selection = pending else { return }
            defer { if pending?.id == selection.id { pending = nil } }
            let hit = selection.hit
            do {
                let preview = try await app.store.historyInspection(hit, starred: filter.starred)
                guard !Task.isCancelled, scene != .background, pending?.id == selection.id, app.panel == .library,
                      selection.source == app.navigationSource, !app.navigationPending else { return }
                if let preview { inspection = preview }
                else { app.openFromLibrary(Conversation(id: hit.threadID, title: hit.title), message: hit.id) }
            } catch {
                if !Task.isCancelled, pending?.id == selection.id { unavailable = true }
            }
        }
        .task(id: step) {
            guard loading else { return }
            do {
                problem = nil
                if !filter.term.isEmpty && step == 0 { try await Task.sleep(for: .milliseconds(210)) }
                let page = try await app.store.historyPage(filter.term, starred: filter.starred, after: next)
                try Task.checkCancellation()
                var used = Set(hits.map(\.id))
                hits += page.hits.filter { used.insert($0.id).inserted }
                next = page.next
            } catch {
                guard !Task.isCancelled else { return }
                problem = filter.term.utf8.count > 1024 ? L("Try a shorter search phrase.") : describe(error)
            }
            loading = false
        }
    }
}

private struct LibraryLink: View {
    @Environment(Session.self) private var app
    let chat: Conversation
    let messageID: String?
    let preview: Text
    var inspect: (() -> Void)? = nil
    var body: some View {
        Button {
            if let inspect { inspect() }
            else { app.openFromLibrary(chat, message: messageID) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(chat.title.isEmpty ? L("Untitled") : chat.title).lineLimit(1).font(.headline)
                if messageID != nil || !chat.tags.isEmpty {
                    preview.lineLimit(3).foregroundStyle(.secondary).privacySensitive()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Notebook: View {
    @Environment(Session.self) var app
    let documents: Bool
    private struct Draft: Identifiable {
        let item: Recall
        let existing: Bool
        var id: String { item.id }
    }
    private struct NoteScope: Equatable {
        let thread: String
        let notebook: Int
        let changes: Int
    }
    @State private var exclusions = Set<String>()
    @State private var corrections = Set<String>()
    @State private var originals = [String: String]()
    @State private var correctionReview: NoteCorrectionReview?
    @State private var loadedScope: NoteScope?
    private var scope: NoteScope? {
        guard !documents, app.canOwnChatNoteChoices else { return nil }
        return NoteScope(thread: app.current.id, notebook: app.notebookRevision, changes: app.noteUseRevision)
    }
    private func loadExclusions() async {
        loadedScope = nil
        exclusions.removeAll()
        corrections.removeAll()
        originals.removeAll()
        guard let target = scope else { return }
        do {
            let ids = try await app.store.noteChoices(in: target.thread)
            guard !Task.isCancelled, target == scope else { return }
            exclusions = ids.ignored
            corrections = ids.corrections
            originals = ids.originals
            loadedScope = target
        } catch {
            if !Task.isCancelled && target == scope { problem = describe(error) }
        }
    }
    private func restore(_ note: Recall, in target: NoteScope) async {
        guard !active, scope == target, loadedScope == target,
            exclusions.contains(note.id) || (originals[note.id] != nil && note.scope == target.thread),
            note.scope.isEmpty || note.scope == target.thread else { return }
        active = true
        defer { active = false }
        do {
            if corrections.contains(note.id) || (originals[note.id] != nil && !exclusions.contains(note.id)) {
                let decision: NoteCorrectionReview?
                if let source = originals[note.id], note.scope == target.thread {
                    decision = try await app.store.reviewOriginal(for: note, originalID: source, in: target.thread)
                } else {
                    decision = try await app.store.reviewCorrection(note, in: target.thread)
                }
                guard !Task.isCancelled, scope == target else { return }
                correctionReview = decision
                if decision == nil { problem = L("The note changed elsewhere. Review the current version and try again.") }
                return
            }
            let changed = try await app.changeChatNoteUse(note, ignored: false, thread: target.thread)
            if !changed && app.current.id == target.thread {
                problem = L("The note changed elsewhere. Review the current version and try again.")
            }
        } catch { if app.current.id == target.thread { problem = describe(error) } }
    }
    @State private var draft: Draft?
    @State private var file = false
    @State private var progress = ""
    @State private var active = false
    @State private var remove: Recall?
    @State private var problem: String?
    var body: some View {
        @Bindable var app = app
        // Read both values in the view that owns the asynchronous lookup.
        // A lazy notebook row must not capture the pre-load empty state.
        let target = scope
        let local = loadedScope == target ? target : nil
        let muted = exclusions
        let linked = corrections
        let replacements = originals
        Form {
            Section {
                if documents {
                    Toggle(L("Use knowledge in chats"), isOn: $app.prefs.useDocuments)
                        .accessibilityIdentifier("enable-knowledge")
                    Button(L("Read a file"), systemImage: "doc.badge.plus") { file = true }.disabled(active)
                    if active {
                        HStack {
                            ProgressView().controlSize(.small);
                            Text(progress).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                } else {
                    Toggle(L("Use cross-chat memory"), isOn: $app.prefs.useMemory)
                        .accessibilityIdentifier("enable-notebook")
                    if app.prefs.useMemory {
                        Picker(L("Memory model"), selection: $app.prefs.memoryModel) {
                            Text(L("None")).tag(String?.none)
                            ForEach(app.prefs.ordered(.chat)) { s in Text(s.title).tag(Optional(s.id)) }
                        }
                        Toggle(L("Suggest and save durable facts"), isOn: $app.prefs.autoRemember).disabled(
                            app.prefs.memoryModel == nil)
                    }
                }
                Button(L(documents ? "New document" : "New note"), systemImage: "plus") {
                    draft = Draft(item: Recall(text: ""), existing: false)
                }.disabled(active).accessibilityIdentifier("new-notebook-entry")
            } footer: {
                Text(
                    L(
                        documents
                            ? "Files are parsed on this device. Save the extracted text to let enabled chats search it. Review the preview for missing pages."
                            : "Automatic memory can send your current message to the selected model after a completed reply. Temporary chats skip saved notes."
                    ))
            }
            Section {
                NotebookRows(store: app.store, documents: documents, revision: app.notebookRevision) { v in
                    let ignoredHere = local.flatMap {
                        muted.contains(v.id) && (v.scope.isEmpty || v.scope == $0.thread) ? $0 : nil
                    }
                    let actionSize: CGFloat = Platform.desktop ? 30 : 44
                    HStack(spacing: 6) {
                        Button {
                            draft = Draft(item: v, existing: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                if !v.title.isEmpty { Text(v.title).font(.headline).lineLimit(1) }
                                Text(v.text).lineLimit(4).foregroundStyle(.secondary)
                                if v.pinned { Label(L("Pinned"), systemImage: "pin.fill").font(.caption) }
                                if !v.scope.isEmpty {
                                    Label(
                                        app.conversations.first(where: { !$0.privateMode && $0.id == v.scope })?
                                            .title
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
                                if ignoredHere != nil {
                                    Text(L("Ignored in this chat")).font(.caption).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain).disabled(active)
                        if let local, ignoredHere != nil || (v.scope == local.thread && replacements[v.id] != nil) {
                            let linkedEntry = linked.contains(v.id) || (ignoredHere == nil && replacements[v.id] != nil)
                            let label = L(linkedEntry ? "Review this chat’s correction" : "Allow in this chat")
                            Button {
                                Task { await restore(v, in: local) }
                            } label: {
                                Image(systemName: "arrow.uturn.backward.circle")
                                    .frame(width: actionSize, height: actionSize).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(active || !app.canChangeChatNoteUse)
                            .help(label)
                            .accessibilityLabel(label)
                            .accessibilityIdentifier("restore-notebook-entry")
                        }
                        Button(role: .destructive) {
                            remove = v
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: actionSize, height: actionSize).contentShape(Rectangle())
                        }.buttonStyle(.borderless).disabled(active).accessibilityLabel(L("Delete"))
                    }
                }
            }
        }.formStyle(.grouped)
            .task(id: target) { await loadExclusions() }
            .fileImporter(isPresented: $file, allowedContentTypes: [.item]) { res in
                guard case .success(let url) = res else { return }
                active = true
                Task {
                    progress = L("Reading locally") + " · " + url.lastPathComponent
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() }; active = false }
                    do {
                        let text = try await DocumentReader.read(url)
                        draft = Draft(item: Recall(title: url.lastPathComponent, text: text), existing: false)
                    } catch { app.fail(error) }
                }
            }
            .modifier(NoteCorrectionPrompt(review: $correctionReview, problem: $problem))
            .sheet(item: $draft) { entry in
                RecallEditor(
                    item: entry.item, documents: documents, original: entry.existing ? entry.item : nil)
            }
            .alert(
                L("Delete this entry?"),
                isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove
            ) { record in
                Button(L("Delete"), role: .destructive) {
                    Task {
                        do {
                            if try await !app.changeRecall(record, document: documents, to: nil) {
                                problem = L(
                                    "This entry changed or was deleted elsewhere. Review the list before deleting it."
                                )
                            }
                        } catch { problem = describe(error) }
                    }
                }
                Button(L("Cancel"), role: .cancel) {}
            }
            .alert(
                L(documents ? "Document" : "Memory"),
                isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
            ) {
                Button(L("Done")) { problem = nil }
            } message: {
                Text(problem ?? "")
            }
    }
}
struct NoteTitleAction: View {
    let title: String
    @Binding var text: String
    @State private var draft = NoteTitleDraft()

    private var mayInsert: Bool {
        NoteTitleDraft.prefix(title: title, text: text) != nil &&
            !TransferMarker.contains(title) && !TransferMarker.contains(text)
    }

    var body: some View {
        let undo = draft.canUndo(text)
        let available = undo || mayInsert
        VStack(alignment: .leading, spacing: 6) {
            Button {
                guard draft.canUndo(text) || mayInsert else { return }
                if let next = draft.edit(title: title, text: text) { text = next }
            } label: {
                Label(undo ? L("Undo title insertion") : L("Add title to note text"),
                      systemImage: undo ? "arrow.uturn.backward" : "text.badge.plus")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderless)
            .disabled(!available)
            .accessibilityIdentifier("note-title-insertion")
            if available {
                Text(L("The copied title becomes part of the note text the model can receive. Renaming the note later will not update the copy."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: text) { _, latest in draft.observe(latest) }
    }
}

struct RecallEditor: View {
    @Environment(Session.self) var app
    @State var item: Recall
    let documents: Bool
    let original: Recall?
    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Title"), text: $item.title).accessibilityIdentifier("notebook-title")
                Toggle(L("Enabled"), isOn: $item.enabled)
                if !documents { Toggle(L("Prioritize this note"), isOn: $item.pinned) }
                Picker(L("Use in"), selection: $item.scope) {
                    Text(L("All chats")).tag("")
                    if !item.scope.isEmpty
                        && !app.conversations.contains(where: { !$0.privateMode && $0.id == item.scope })
                    {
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
                TextEditor(text: $item.text).font(.body).frame(minHeight: 240).accessibilityIdentifier(
                    "notebook-body")
                Text("\(item.text.utf8.count) / \(documents ? 65536:8192) " + L("bytes")).font(.caption)
                    .foregroundStyle(.secondary)
                if !documents { NoteTitleAction(title: item.title, text: $item.text) }
                ShareLink(item: item.text) { Label(L("Share"), systemImage: "square.and.arrow.up") }
            }.formStyle(.grouped).navigationTitle(L(documents ? "Document" : "Memory"))
                .modifier(
                    RecallEditorActions(
                        item: item, identifier: "save-notebook-entry",
                        valid: !item.text.isEmpty && item.tags.count <= 64
                            && item.text.utf8.count <= (documents ? 65536 : 8192)
                    ) { value in
                        var next = value
                        next.tags = value.tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter {
                            !$0.isEmpty
                        }
                        return try await app.changeRecall(original, document: documents, to: next)
                    }
                )
        }
        #if os(macOS)
            .frame(width: 590, height: 570)
        #endif
    }
}

/// Keep the editable copy and its original snapshot alive until the store
/// confirms the change. A conflict requires a fresh review before editing again.
struct RecallEditorActions: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let item: Recall
    let identifier: String
    let valid: Bool
    let save: (Recall) async throws -> Bool
    @State private var saving = false
    @State private var conflict = false
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .disabled(saving)
            .interactiveDismissDisabled(saving || problem != nil)
            .safeAreaInset(edge: .top) {
                if let problem {
                    HStack {
                        Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Button(L("Copy")) {
                            Platform.copy(item.title.isEmpty ? item.text : item.title + "\n\n" + item.text)
                        }
                    }.padding().background(.bar)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        guard !saving, !conflict else { return }
                        saving = true
                        let draft = item
                        Task {
                            defer { saving = false }
                            do {
                                guard try await save(draft) else {
                                    conflict = true
                                    problem = L(
                                        "This entry changed or was deleted elsewhere. Your changes weren’t saved. Copy anything you want to keep before closing the editor."
                                    )
                                    return
                                }
                                dismiss()
                            } catch { problem = describe(error) }
                        }
                    }.disabled(saving || conflict || !valid).accessibilityIdentifier(identifier)
                }
            }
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

// One selection owns the preview and all three outgoing actions. A picker
// round trip (md → json → md) must not re-enable the first Markdown document.
@MainActor @Observable
final class ExportPreview {
    struct Request: Equatable {
        let source: Session.ExportSource?
        let format: String
        let selection: UUID
    }
    struct Document: Identifiable {
        let id: UUID
        let request: Request
        let text: String
        var filename: String { "Vey." + request.format }
        var type: UTType { UTType(filenameExtension: request.format) ?? .plainText }
    }

    private(set) var format = "md"
    private var selection = UUID()
    private var ticket: UUID?
    private var ready: Document?
    private(set) var failed: Request?

    func request(in app: Session) -> Request {
        Request(source: app.panel == .export ? app.exportSource : nil, format: format, selection: selection)
    }

    func reset() {
        selection = UUID()
        ticket = nil
        ready = nil
        failed = nil
    }

    func select(_ value: String) {
        guard value != format else { return }
        format = value
        reset()
    }

    func document(in app: Session) -> Document? {
        guard let ready, ready.request == request(in: app) else { return nil }
        return ready
    }

    func load(_ request: Request, in app: Session) async {
        guard !Task.isCancelled, request == self.request(in: app), ready?.request != request else { return }
        let id = UUID()
        ticket = id
        ready = nil
        failed = nil
        guard request.source != nil else { return }
        do {
            let text = try await app.exported(request.format)
            guard !Task.isCancelled, ticket == id, request == self.request(in: app) else { return }
            ready = Document(id: id, request: request, text: text)
        } catch {
            guard !Task.isCancelled, ticket == id, request == self.request(in: app) else { return }
            failed = request
            if !(error is CancellationError) { app.fail(error) }
        }
    }

    // The system can ask for bytes after the share sheet or file picker opens.
    // Keep only the ticket here so a retired transfer cannot retain the chat.
    func transfer(_ document: Document, in app: Session, sharing: Bool = false) -> ChatExportItem {
        let id = document.id
        return ChatExportItem(type: sharing ? .utf8PlainText : document.type) { [weak self, weak app] in
            try Task.checkCancellation()
            guard let app, let current = self?.document(in: app), current.id == id else { throw CancellationError() }
            return current.text
        }
    }
}

struct ChatExportItem: Transferable {
    let type: UTType
    let read: @MainActor @Sendable () throws -> String
    private static let markdown = UTType(filenameExtension: "md") ?? .plainText

    @MainActor func copy() {
        if let text = try? read() { Platform.copy(text) }
    }

    func bytes() async throws -> Data {
        let data = Data(try await read().utf8)
        // A long transcript may finish encoding after a change of selection.
        _ = try await read()
        return data
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .utf8PlainText) { try await $0.bytes() }
            .exportingCondition { $0.type == .utf8PlainText }
        DataRepresentation(exportedContentType: .plainText) { try await $0.bytes() }
            .exportingCondition { $0.type == .plainText }
        DataRepresentation(exportedContentType: .json) { try await $0.bytes() }
            .exportingCondition { $0.type == .json }
        DataRepresentation(exportedContentType: markdown) { try await $0.bytes() }
            .exportingCondition { $0.type == markdown && markdown != .plainText }
    }
}

struct ExportPage: View {
    @Environment(Session.self) var app
    @State private var preview = ExportPreview()

    var body: some View {
        let request = preview.request(in: app)
        let document = preview.document(in: app)
        VStack(alignment: .leading, spacing: 15) {
            Picker(L("Format"), selection: Binding(get: { preview.format }, set: { preview.select($0) })) {
                Text("Markdown").tag("md"); Text(L("Plain text")).tag("txt"); Text("JSON").tag("json")
            }
            .pickerStyle(.segmented)
            ScrollView {
                if let document {
                    Text(verbatim: document.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(15).id(document.id)
                } else if preview.failed == request {
                    Button(L("Try again")) { preview.reset() }.padding(15)
                } else {
                    ProgressView(L("Preparing…")).padding(15)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(
                .primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
            ExportActions(preview: preview, document: document).id(document?.id)
        }
        .padding(20)
        .task(id: request) { await preview.load(request, in: app) }
        // A system picker can cover the page while it still owns a valid
        // transfer. Workspace clears or changes the panel on actual dismissal.
        .onChange(of: app.panel) { _, panel in if panel != .export { preview.reset() } }
        .onDisappear { if app.panel != .export { preview.reset() } }
    }
}

private struct ExportActions: View {
    @Environment(Session.self) var app
    let preview: ExportPreview
    let document: ExportPreview.Document?
    @State private var saving = false

    var body: some View {
        let file = document.map { preview.transfer($0, in: app) }
        HStack {
            Button(L("Copy"), systemImage: "doc.on.doc") { file?.copy() }
            if let document {
                ShareLink(item: preview.transfer(document, in: app, sharing: true),
                          preview: SharePreview(Text(verbatim: document.filename))) {
                    Label(L("Share"), systemImage: "square.and.arrow.up")
                }
            } else {
                Button(L("Share"), systemImage: "square.and.arrow.up") {}
            }
            Spacer()
            Button(L("Save file")) {
                if let document, preview.document(in: app)?.id == document.id { saving = true }
            }.buttonStyle(.borderedProminent)
        }
        .disabled(document == nil)
        .fileExporter(isPresented: $saving, item: file, contentTypes: [file?.type ?? .plainText],
                      defaultFilename: document?.filename) { result in
            if case .failure(let error) = result, let document, preview.document(in: app)?.id == document.id,
               !(error is CancellationError) { app.fail(error) }
        }
    }
}
