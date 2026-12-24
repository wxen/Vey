// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers

struct PortablePage: View {
    @Environment(Session.self) private var app
    @Environment(\.scenePhase) private var scene
    @State private var receiving = false
    @State private var includeTheme = false
    @State private var chatID: String?
    @State private var noteIDs = Set<String>()
    @State private var preview: PortablePacket?
    @State private var chooseChat = false
    @State private var chosenNotes = Set<Int>()
    @State private var chooseTheme = false
    @State private var operation: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var showSave = false
    @State private var showOpen = false
    @State private var file: PortableAccess?
    @State private var entered = ""
    @State private var sealed: PortableEnvelope.Sealed?
    @State private var finished = false
    @State private var failure: String?
    @State private var copied = false

    init(incoming: PortableAccess? = nil) {
        _file = State(initialValue: incoming)
        _receiving = State(initialValue: incoming != nil)
    }

    private var selection: PortableSelection {
        PortableSelection(chatID: chatID, noteIDs: noteIDs, appearance: includeTheme ? .init(app.prefs) : nil)
    }
    private var busy: Bool { operation != nil || app.running || app.preparing }

    var body: some View {
        Form {
            if finished {
                confirmation
            } else if let preview {
                review(preview)
            } else {
                Section {
                    Picker(L("Encrypted transfer"), selection: $receiving) {
                        Text(L("Send a copy")).tag(false)
                        Text(L("Receive a copy")).tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                } footer: {
                    Text(
                        L(
                            "Use a file to move selected text and appearance between devices. Nothing is sent to a model."
                        ))
                }
                if receiving { openSection } else { selectionSection }
            }
            if operation != nil { ProgressView().controlSize(.small) }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Encrypted transfer"))
        .disabled(busy)
        .onAppear { app.incomingTransfer = nil }
        .onChange(of: receiving) { _, _ in clear() }
        .onChange(of: scene) { _, state in
            if state == .background && !showSave && !showOpen {
                if receiving && preview == nil && operation == nil { entered = "" } else { clear() }
            }
        }
        .onDisappear { if !showSave && !showOpen { clear() } }
        .fileImporter(isPresented: $showOpen, allowedContentTypes: [.veyTransfer]) { result in
            guard case .success(let url) = result else { return }
            do {
                file = try PortableAccess(url)
                failure = nil
            } catch {
                file = nil
                failure = L("Check the file and its separate transfer key.")
            }
        }
        .fileExporter(
            isPresented: $showSave,
            document: sealed.map { PortableFile($0.compact) },
            contentType: .veyTransfer, defaultFilename: "Vey.veytransfer"
        ) { result in
            switch result {
            case .success:
                preview = nil
                finished = true
            case .failure:
                sealed = nil
                failure = L("The encrypted file could not be saved.")
            }
        }
    }

    @ViewBuilder private var selectionSection: some View {
        Section {
            Picker(L("Conversation"), selection: $chatID) {
                Text(L("None")).tag(String?.none)
                ForEach(app.conversations.filter { !$0.privateMode && $0.deviceOnly != true }) { row in
                    Text(verbatim: row.title).lineLimit(1).tag(Optional(row.id))
                }
            }
            DisclosureGroup {
                NotebookRows(store: app.store, documents: false, revision: app.notebookRevision, unscoped: true) {
                    item in
                    Toggle(
                        isOn: Binding(
                            get: { noteIDs.contains(item.id) },
                            set: { on in if on { noteIDs.insert(item.id) } else { noteIDs.remove(item.id) } }
                        )
                    ) {
                        Text(verbatim: item.title.isEmpty ? item.text : item.title).lineLimit(2)
                    }.disabled((!item.available(in: "") || noteIDs.count >= 64) && !noteIDs.contains(item.id))
                }
            } label: {
                LabeledContent(L("Saved memories"), value: String(noteIDs.count))
            }
            Toggle(L("Light or dark mode, glass and text size"), isOn: $includeTheme).accessibilityIdentifier(
                "transfer-appearance")
        } footer: {
            Text(
                L(
                    "Only completed text is copied. Attached files, private chats, credentials and instructions stay here."
                ))
        }
        Section {
            Button(L("Review selection"), systemImage: "list.bullet.rectangle") { prepare() }
                .disabled(selection.empty)
                .accessibilityIdentifier("transfer-review")
        } footer: {
            Text(
                L("Choose one conversation of up to 500 messages and up to 64 notes. The combined limit is 1 MiB."))
        }
    }

    @ViewBuilder private var openSection: some View {
        Section {
            Button(L("Choose encrypted file"), systemImage: "doc.badge.plus") { showOpen = true }
            if let file { Text(verbatim: file.url.lastPathComponent).font(.caption).lineLimit(2) }
            SecureField(L("Transfer key"), text: $entered)
                .privacySensitive()
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                .accessibilityIdentifier("transfer-key")
            if !entered.isEmpty && !PortableEnvelope.acceptsKey(entered) {
                Text(L("Use the full 43-character transfer key.")).font(.caption).foregroundStyle(.secondary)
            }
            Button(L("Unlock and review")) { unlock() }
                .accessibilityIdentifier("transfer-unlock")
                .disabled(file == nil || !PortableEnvelope.acceptsKey(entered))
        } footer: {
            Text(L("Use the separate key from the sender. Unlocking a file does not import it."))
        }
    }

    @ViewBuilder private func review(_ value: PortablePacket) -> some View {
        if let chat = value.chat {
            Section {
                if receiving { Toggle(L("Import this chat as a copy"), isOn: $chooseChat) }
                DisclosureGroup {
                    ForEach(chat.messages.indices, id: \.self) { idx in
                        let message = chat.messages[idx]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(message.role == "user" ? L("You") : "Vey").font(.caption).foregroundStyle(
                                .secondary)
                            Text(verbatim: message.text).font(.callout)
                        }
                    }
                } label: {
                    LabeledContent(
                        chat.title.isEmpty ? L("Conversation") : chat.title, value: String(chat.messages.count))
                }
            }
        }
        if !value.notes.isEmpty {
            Section {
                ForEach(value.notes.indices, id: \.self) { i in
                    let note = value.notes[i]
                    let label = VStack(alignment: .leading, spacing: 6) {
                        if !note.title.isEmpty { Text(verbatim: note.title).font(.headline) }
                        Text(verbatim: note.text).font(.callout)
                    }
                    if receiving {
                        Toggle(
                            isOn: Binding(
                                get: { chosenNotes.contains(i) },
                                set: { on in if on { chosenNotes.insert(i) } else { chosenNotes.remove(i) } }
                            )
                        ) { label }
                    } else {
                        label
                    }
                }
            } header: {
                Text(L("Saved memories"))
            } footer: {
                Text(L("Imported notes start disabled. Enable them individually in Memory."))
            }
        }
        if let appearance = value.appearance {
            Section {
                if receiving { Toggle(L("Apply appearance"), isOn: $chooseTheme) }
                LabeledContent(L("Appearance"), value: L(appearance.theme.capitalized))
                LabeledContent(L("Liquid Glass"), value: appearance.glass ? L("On") : L("Off"))
                LabeledContent(L("Text size"), value: String(appearance.size))
            }
        }
        Section {
            if receiving {
                Button(L("Import selection")) { receive(value) }
                    .disabled(!chooseChat && chosenNotes.isEmpty && !chooseTheme)
                    .accessibilityIdentifier("transfer-import")
            } else {
                Button(L("Save encrypted file"), systemImage: "lock.doc") { encrypt(value) }
                    .accessibilityIdentifier("transfer-save")
            }
            Button(L("Cancel"), role: .cancel) { clear() }.accessibilityIdentifier("transfer-cancel")
        } footer: {
            Text(
                L(
                    "Review the visible text for sensitive details. A recipient with the file and key can keep a copy."
                ))
        }
    }

    @ViewBuilder private var confirmation: some View {
        if let sealed {
            Section {
                Label(L("Encrypted file saved"), systemImage: "checkmark.circle")
                Text(verbatim: sealed.key).font(.system(.callout, design: .monospaced))
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true).privacySensitive()
                Button(copied ? L("Key copied") : L("Copy transfer key"), systemImage: "doc.on.doc") {
                    copyKey(sealed.key)
                    copied = true
                }
            } footer: {
                Text(
                    L(
                        "Keep the key separate from this file. Save it now. Vey cannot recover it when you leave this page."
                    ))
            }
        } else {
            Section {
                Label(L("Import complete"), systemImage: "checkmark.circle")
                Text(L("Find imported chats in Library and disabled notes in Memory.")).foregroundStyle(.secondary)
            }
        }
        Button(L("Finish")) { clear() }.accessibilityIdentifier("transfer-finish")
    }

    @MainActor private func copyKey(_ code: String) {
        #if os(iOS)
            UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: code]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
        #else
            let board = NSPasteboard.general
            board.clearContents()
            let item = NSPasteboardItem()
            item.setString(code, forType: .string)
            item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
            board.writeObjects([item])
            let version = board.changeCount
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(60))
                if NSPasteboard.general.changeCount == version { NSPasteboard.general.clearContents() }
            }
        #endif
    }

    private func clear() {
        generation = UUID()
        operation?.cancel()
        operation = nil
        preview = nil
        entered = ""
        file = nil
        sealed = nil
        noteIDs.removeAll()
        chosenNotes.removeAll()
        includeTheme = false
        chatID = nil
        chooseChat = false
        chooseTheme = false
        finished = false
        copied = false
        failure = nil
    }

    private func perform(_ work: @escaping @MainActor (UUID) async throws -> Void) {
        guard !busy else { return }
        failure = nil
        let token = generation
        operation = Task { @MainActor in
            defer { if token == generation { operation = nil } }
            do { try await work(token) } catch {
                guard !Task.isCancelled, token == generation else { return }
                switch error {
                case PortableFault.changed: failure = L("The selection changed. Review it again.")
                case PortableFault.tooLarge: failure = L("This transfer is too large. Choose fewer items.")
                case PortableFault.secret:
                    failure = L("This selection may contain credentials. Remove sensitive content before sharing.")
                case PortableFault.openFailed: failure = L("Check the file and its separate transfer key.")
                case PortableFault.empty: failure = L("Choose a completed chat, active notes or appearance.")
                default: failure = L("Could not complete the transfer.")
                }
            }
        }
    }

    private func prepare() {
        let chosen = selection
        perform { id in
            let packet = try await app.store.portableExport(chosen)
            guard generation == id, selection == chosen else { throw PortableFault.changed }
            preview = packet
        }
    }

    private func encrypt(_ reviewed: PortablePacket) {
        let chosen = selection
        perform { id in
            let output = try await app.store.portableSeal(chosen, reviewed: reviewed)
            guard generation == id, selection == chosen else { throw PortableFault.changed }
            sealed = output
            showSave = true
        }
    }

    private func unlock() {
        guard let lease = file else { return }
        let secret = entered
        entered = ""
        perform { id in
            let result = try await PortableFile.decode(lease, key: secret)
            guard generation == id else { return }
            preview = result
            file = nil
        }
    }

    private func receive(_ reviewed: PortablePacket) {
        let notes = reviewed.notes.enumerated().compactMap { chosenNotes.contains($0.offset) ? $0.element : nil }
        let packet = PortablePacket(
            notes: notes, chat: chooseChat ? reviewed.chat : nil,
            appearance: chooseTheme ? reviewed.appearance : nil)
        perform { id in
            try Task.checkCancellation()
            guard generation == id, preview == reviewed, !packet.empty, !app.running else {
                throw PortableFault.changed
            }
            _ = try await app.store.portableImport(packet)
            await app.refresh()
            guard generation == id else { return }
            if let theme = packet.appearance {
                var prefs = app.prefs
                do {
                    try theme.apply(&prefs)
                    try app.update(prefs)
                } catch {
                    preview = nil
                    if !notes.isEmpty || packet.chat != nil {
                        finished = true
                        failure = L("The text was imported, but appearance could not be saved.")
                        return
                    }
                    throw error
                }
            }
            preview = nil
            finished = true
        }
    }
}
