// SPDX-License-Identifier: MIT
import SwiftUI

/// References carry no note text. Resolve against the current notebook when the
/// reader opens this sheet. Do not expose notes that have since changed scope.
struct IncludedNotes: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    let thread: String
    let reply: String
    let references: [InitialNote]

    private struct Edit: Identifiable {
        let note: Recall
        let here: Bool
        var id: String { note.id }
    }

    @State private var records = [String: Recall]()
    @State private var ignored = Set<String>()
    @State private var loading = true
    @State private var changing = false
    @State private var editing: Edit?
    @State private var corrections = Set<String>()
    @State private var originals = [String: String]()
    @State private var review: NoteCorrectionReview?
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
                } footer: {
                    Text(L("Ignoring a note affects future lookups here and in new branches. Earlier messages may still quote it."))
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
        .task(id: [app.notebookRevision, app.noteUseRevision, app.syncVersion, refresh]) { await load() }
        .onChange(of: app.current.id) { _, _ in close() }
        .onChange(of: scene) { _, value in if value == .background { close() } }
        .sheet(item: $editing) { edit in
            IncludedNoteEdit(original: edit.note, correcting: edit.here ? edit.note.text : nil) { edited in
                if edit.here { return try await correct(edit.note, to: edited) }
                return try await apply(edit.note, to: edited)
            }
        }
        .modifier(NoteCorrectionPrompt(review: $review, problem: $problem))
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
        if item.scope.isEmpty {
            Text(L("Editing or disabling this shared note affects all chats that use it."))
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Label(L("Only this chat can use this note."), systemImage: "bubble.left")
                .font(.caption).foregroundStyle(.secondary)
        }
        if !item.enabled { Text(L("Disabled")).font(.caption).foregroundStyle(.secondary) }
        if let end = item.expiresAt, end <= Date() {
            Text(L("Expired")).font(.caption).foregroundStyle(.orange)
        }
        let excluded = ignored.contains(item.id)
        let linked = corrections.contains(item.id)
        if !excluded, !changed, item.scope.isEmpty, item.available(in: thread), app.current.deviceOnly != true {
            Button {
                editing = Edit(note: item, here: true)
            } label: {
                Label(L("Correct for this chat only"), systemImage: "bubble.left.and.text.bubble.right")
            }
            .disabled(!app.canChangeChatNoteUse)
            .accessibilityIdentifier("correct-included-note-here")
        }
        if let source = originals[item.id], item.scope == thread {
            Button {
                Task { await reviewSource(item, source: source) }
            } label: {
                Label(L("Review this chat’s correction"), systemImage: "arrow.uturn.backward")
            }
            .disabled(!app.canChangeChatNoteUse)
            .accessibilityIdentifier("review-current-note-correction")
        }
        if excluded || item.available(in: thread) {
            Button {
                Task { await toggleUse(item, excluded: excluded) }
            } label: {
                Label(L(linked ? "Review this chat’s correction" : excluded ? "Allow in this chat" : "Don’t use in this chat"),
                      systemImage: excluded ? "arrow.uturn.backward" : "minus.circle")
            }
            .disabled(!app.canChangeChatNoteUse)
            .accessibilityIdentifier(excluded ? "allow-included-note" : "ignore-included-note")
        }
        HStack(spacing: 16) {
            Button(L("Edit")) { editing = Edit(note: item, here: false) }.accessibilityIdentifier("edit-included-note")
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
        ignored.removeAll()
        corrections.removeAll()
        originals.removeAll()
        review = nil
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
            let local = try await app.store.noteChoices(in: thread)
            for entry in references.prefix(64) {
                try Task.checkCancellation()
                next[entry.id] = try await app.store.referencedNote(entry.id, in: thread)
            }
            try Task.checkCancellation()
            guard available else { close(); return }
            records = next
            ignored = local.ignored
            corrections = local.corrections
            originals = local.originals
        } catch {
            guard !Task.isCancelled else { return }
            records.removeAll()
            problem = describe(error)
        }
        loading = false
    }
    private func reviewSource(_ item: Recall, source: String) async {
        guard available, !changing, !loading, records[item.id] == item, originals[item.id] == source else { return }
        changing = true
        defer { changing = false }
        do {
            let decision = try await app.store.reviewOriginal(for: item, originalID: source, in: thread)
            guard available, !Task.isCancelled, records[item.id] == item, originals[item.id] == source else { return }
            review = decision
            if decision == nil {
                refresh &+= 1
                problem = L("The note changed elsewhere. Review the current version and try again.")
            }
        } catch { if available { problem = describe(error) } }
    }

    private func toggleUse(_ item: Recall, excluded: Bool) async {
        guard available, !changing, !loading, records[item.id] == item,
            ignored.contains(item.id) == excluded else { return }
        changing = true
        defer { changing = false; refresh &+= 1 }
        do {
            if excluded, corrections.contains(item.id) {
                let decision = try await app.store.reviewCorrection(item, in: thread)
                guard available, !Task.isCancelled else { return }
                review = decision
                if decision == nil { problem = L("The note changed elsewhere. Review the current version and try again.") }
                return
            }
            let applied = try await app.changeChatNoteUse(item, ignored: !excluded, thread: thread)
            if !applied && available {
                problem = L("The note changed elsewhere. Review the current version and try again.")
            }
        } catch { if available { problem = describe(error) } }
    }
    private func correct(_ source: Recall, to draft: Recall) async throws -> Bool {
        guard available, !changing, records[source.id] == source, !ignored.contains(source.id) else { return false }
        changing = true
        defer { changing = false; refresh &+= 1 }
        let changed = try await app.correctChatNote(
            source, thread: thread, reply: reply, title: draft.title, text: draft.text)
        await app.refreshNotebook()
        return changed
    }
    private func change(_ item: Recall, to replacement: Recall?) async {
        do {
            if try await !apply(item, to: replacement) {
                problem = L("The note changed elsewhere. Review the current version and try again.")
            }
        } catch { problem = describe(error) }
    }
    private func apply(_ item: Recall, to replacement: Recall?) async throws -> Bool {
        guard available, !changing else { return false }
        changing = true
        defer { changing = false; refresh &+= 1 }
        let saved = try await app.store.changeReferencedNote(item, in: thread, to: replacement)
        await app.refreshNotebook()
        return saved
    }
}

private struct IncludedNoteEdit: View {
    @State var original: Recall
    let correcting: String?
    let save: (Recall) async throws -> Bool
    var body: some View {
        NavigationStack {
            Form {
                if correcting != nil {
                    Text(L("This chat will ignore the original and can use a separate note with the same expiration. The original stays unchanged in other chats."))
                    Text(L("Earlier replies may still quote the original. New branches inherit only the exclusion."))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(L("Pins and tags stay with the original note."))
                        .font(.caption).foregroundStyle(.secondary)
                } else if original.scope.isEmpty {
                    Text(L("Editing this note changes it for all chats.")).font(.callout).foregroundStyle(.secondary)
                }
                TextField(L("Title"), text: $original.title)
                    .accessibilityIdentifier("included-note-title")
                TextEditor(text: $original.text).frame(minHeight: 170)
                    .accessibilityIdentifier("included-note-body")
                Text("\(original.text.utf8.count) / 8192 " + L("bytes")).font(.caption)
                NoteTitleAction(title: original.title, text: $original.text)
            }
            .privacySensitive()
            .formStyle(.grouped)
            .navigationTitle(L(correcting == nil ? "Edit" : "Correct for this chat only"))
            .modifier(
                RecallEditorActions(
                    item: original, identifier: correcting == nil ? "save-included-note" : "save-local-correction",
                    valid: original.text != correcting && original.title.utf8.count <= 1024 && original.text.utf8.count <= 8192
                        && !original.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    save: save)
            )
        }
        #if os(macOS)
            .frame(width: 500, height: correcting == nil ? 390 : 510)
        #endif
    }
}

/// Both restoration surfaces must confirm the same operation. A stale pair
/// can only be unlinked, leaving the original excluded until manually allowed.
struct NoteCorrectionPrompt: ViewModifier {
    @Environment(Session.self) private var app
    @Environment(\.scenePhase) private var scene
    @Binding var review: NoteCorrectionReview?
    @Binding var problem: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: app.current.id) { _, _ in review = nil }
            .onChange(of: scene) { _, phase in if phase == .background { review = nil } }
            .alert(
                L(review?.restore == true ? "Use the original note again?" : "Manage these notes separately?"),
                isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } }), presenting: review
            ) { choice in
                Button(L(choice.restore ? "Restore original" : "Unlink notes")) {
                    Task {
                        do {
                            let saved = try await app.finishChatCorrection(choice)
                            await app.refreshNotebook()
                            if !saved && app.current.id == choice.thread {
                                problem = L("The note changed elsewhere. Review the current version and try again.")
                            }
                        } catch {
                            if app.current.id == choice.thread { problem = describe(error) }
                        }
                    }
                }.accessibilityIdentifier(choice.restore ? "restore-note-correction" : "unlink-note-correction")
                Button(L("Cancel"), role: .cancel) {}
            } message: { choice in
                if choice.restore {
                    Text(verbatim: choice.originalPreview + "\n\n" +
                        L("This disables the correction and allows the original in this chat. Other chats and earlier replies stay unchanged."))
                } else {
                    Text(L("One of the notes changed or is no longer available. Unlinking keeps the original ignored and leaves both entries unchanged. Manage them separately in Memory."))
                }
            }
    }
}
