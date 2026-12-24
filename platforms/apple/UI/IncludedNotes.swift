// SPDX-License-Identifier: MIT
import SwiftUI

/// References carry no note text. Resolve against the current notebook when the
/// reader opens this sheet. Do not expose notes that have since changed scope.
struct IncludedNotes: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    let thread: String
    let references: [InitialNote]

    @State private var records = [String: Recall]()
    @State private var loading = true
    @State private var changing = false
    @State private var editing: Recall?
    @State private var deleting: Recall?
    @State private var problem: String?
    @State private var refresh = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        L(
                            "These notes were included in the initial request. This list shows their current contents. A later tool lookup can return other notes."
                        ))
                    Text(L("Editing a note affects future requests. Existing messages can still contain its text."))
                }.font(.callout).foregroundStyle(.secondary)
                if loading {
                    ProgressView()
                } else {
                    ForEach(references.prefix(64)) { reference in
                        Section {
                            if let item = records[reference.id] {
                                entry(item, changed: item.updated != reference.updated)
                            } else {
                                Label(L("Deleted or no longer available to this chat"), systemImage: "minus.circle")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("included-note-unavailable")
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .privacySensitive()
            .disabled(changing)
            .navigationTitle(L("Saved notes included"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }.accessibilityIdentifier("close-included-notes")
                }
            }
        }
        #if os(macOS)
            .frame(width: 540, height: 540)
        #endif
        .task(id: [app.notebookRevision, app.syncVersion, refresh]) { await load() }
        .onChange(of: app.current.id) { _, _ in close() }
        .onChange(of: scene) { _, value in if value == .background { close() } }
        .sheet(item: $editing) { original in
            IncludedNoteEdit(original: original) { edited in await change(original, to: edited) }
        }
        .alert(
            L("Delete this entry?"),
            isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { item in
            Button(L("Delete"), role: .destructive) { Task { await change(item, to: nil) } }
            Button(L("Cancel"), role: .cancel) {}
        }
        .alert(
            L("Memory"),
            isPresented: Binding(
                get: { problem != nil },
                set: { if !$0 { problem = nil } })
        ) {
            Button(L("Done")) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }
    @ViewBuilder
    private func entry(_ item: Recall, changed: Bool) -> some View {
        Text(verbatim: item.title.isEmpty ? L("Untitled note") : item.title).font(.headline)
        if changed { Label(L("Changed since this reply"), systemImage: "pencil").font(.caption) }
        Text(verbatim: item.text).textSelection(.enabled)
        if !item.enabled { Text(L("Disabled")).font(.caption).foregroundStyle(.secondary) }
        if let end = item.expiresAt, end <= Date() {
            Text(L("Expired")).font(.caption).foregroundStyle(.orange)
        }
        HStack(spacing: 16) {
            Button(L("Edit")) { editing = item }.accessibilityIdentifier("edit-included-note")
            if item.enabled {
                Button(L("Disable")) {
                    var disabled = item
                    disabled.enabled = false
                    Task { await change(item, to: disabled) }
                }.accessibilityIdentifier("disable-included-note")
            }
            Spacer()
            Button(L("Delete"), role: .destructive) { deleting = item }
                .accessibilityIdentifier("delete-included-note")
        }.buttonStyle(.borderless)
    }
    private func close() {
        records.removeAll()
        editing = nil
        deleting = nil
        dismiss()
    }
    private var available: Bool { app.current.id == thread && !app.current.privateMode }
    private func load() async {
        guard available else { close(); return }
        loading = true
        var next = [String: Recall]()
        do {
            for entry in references.prefix(64) {
                try Task.checkCancellation()
                next[entry.id] = try await app.store.referencedNote(entry.id, in: thread)
            }
            try Task.checkCancellation()
            guard available else { close(); return }
            records = next
        } catch {
            guard !Task.isCancelled else { return }
            records.removeAll()
            problem = describe(error)
        }
        loading = false
    }
    private func change(_ item: Recall, to replacement: Recall?) async {
        guard available, !changing else { return }
        changing = true
        defer { changing = false; refresh &+= 1 }
        do {
            let saved = try await app.store.changeReferencedNote(item, in: thread, to: replacement)
            guard saved else {
                problem = L("The note changed elsewhere. Review the current version and try again.")
                return
            }
            app.notebookRevision &+= 1
            app.notebookCounts = try await app.store.notebookCounts()
        } catch { problem = describe(error) }
    }
}

private struct IncludedNoteEdit: View {
    @Environment(\.dismiss) private var dismiss
    @State var original: Recall
    let save: (Recall) async -> Void
    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Title"), text: $original.title)
                    .accessibilityIdentifier("included-note-title")
                TextEditor(text: $original.text).frame(minHeight: 170)
                    .accessibilityIdentifier("included-note-body")
                Text("\(original.text.utf8.count) / 8192 " + L("bytes")).font(.caption)
            }
            .privacySensitive()
            .formStyle(.grouped)
            .navigationTitle(L("Edit"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        let next = original
                        dismiss()
                        Task { await save(next) }
                    }
                    .disabled(
                        original.title.utf8.count > 1024 || original.text.utf8.count > 8192
                            || original.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .accessibilityIdentifier("save-included-note")
                }
            }
        }
        #if os(macOS)
            .frame(width: 480, height: 350)
        #endif
    }
}
