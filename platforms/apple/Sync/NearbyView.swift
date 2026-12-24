// SPDX-License-Identifier: MIT
import SwiftUI

@MainActor
struct NearbyView: View {
    @Environment(Session.self) private var session
    @State private var hub = NearbyHub.shared
    @State private var chat = ""
    @State private var notes = Set<String>()
    @State private var appearance = false
    @State private var live = false
    @State private var grant = NearbyGrant()
    @State private var removing: NearbyPin?
    @State private var renaming: NearbyPin?
    @State private var nickname = ""

    private var selection: NearbySelection {
        NearbySelection(chat: chat.isEmpty ? nil : chat, notes: notes, appearance: appearance, live: live)
    }

    var body: some View {
        Form {
            Section {
                Toggle(
                    L("Nearby sharing"),
                    isOn: Binding(
                        get: { hub.active },
                        set: { enabled in
                            if enabled { hub.start(session) } else { hub.stop() }
                        }))
                if hub.active {
                    LabeledContent(L("This device")) { Text(verbatim: hub.localName).monospacedDigit() }
                }
                if !hub.status.isEmpty {
                    Label(
                        hub.status,
                        systemImage: hub.verified ? "lock.shield.fill" : "dot.radiowaves.left.and.right"
                    )
                    .foregroundStyle(.secondary)
                }
                if !hub.issue.isEmpty { Text(verbatim: hub.issue).foregroundStyle(.red) }
                if let count = hub.changed {
                    LabeledContent(L("Records changed"), value: String(count))
                }
            } footer: {
                Text(
                    L(
                        "Open Nearby on both devices. Discovery and live updates work while Vey is in the foreground."
                    ))
            }
            if hub.active && !hub.verified { pairing }
            if hub.active && hub.verified {
                connected
                if let proposal = hub.reviewing { review(proposal) }
                if hub.receivingLive {
                    Section(L("Receiving live updates")) {
                        Button(L("Stop receiving"), role: .destructive) { hub.stopReceiving() }
                    }
                }
                sharing
            }
            trusted
        }
        .formStyle(.grouped)
        .navigationTitle(L("Nearby devices"))
        .onAppear { hub.loadPins() }
        .onChange(of: hub.reviewing?.id, initial: true) { _, _ in grant = NearbyGrant() }
        .onChange(of: hub.active) { _, enabled in
            if !enabled {
                chat = ""
                notes = []
                appearance = false
                live = false
            }
        }
        .alert(
            L("Device name"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { pin in
            TextField(L("Device name"), text: $nickname)
            Button(L("Save")) { hub.rename(pin, as: nickname) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L("This name is stored only on this device."))
        }
        .confirmationDialog(
            L("Forget this device?"),
            isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible,
            presenting: removing
        ) { pin in
            Button(L("Forget device"), role: .destructive) { hub.forget(pin) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L("Sharing will stop. Existing local copies stay on this device."))
        }
    }

    @ViewBuilder private var pairing: some View {
        if let name = hub.invitationName {
            Section(L("Connection request")) {
                Text(verbatim: name)
                Button(L("Compare codes")) { hub.answerInvitation(true) }
                Button(L("Decline"), role: .destructive) { hub.answerInvitation(false) }
            }
        } else if let code = hub.comparison {
            Section {
                if let peer = hub.selectedPeer { Text(verbatim: NearbyHub.friendly(peer)) }
                Text(verbatim: code)
                    .font(.system(size: 35, weight: .semibold, design: .rounded)).monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityLabel(Text(verbatim: code.map { String($0) }.joined(separator: " ")))
                Button(L("The codes match")) { hub.confirm() }
                    .buttonStyle(.borderedProminent)
                Button(L("The codes differ"), role: .destructive) { hub.stop() }
            } footer: {
                Text(
                    L(
                        "Check every digit on both screens before continuing. Never send this code in a message."
                    ))
            }
        } else if let peer = hub.selectedPeer {
            Section {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(verbatim: NearbyHub.friendly(peer))
                }
                Button(L("Cancel"), role: .cancel) { hub.stop() }
            }
        } else {
            Section(L("Available devices")) {
                if hub.peers.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(L("Searching nearby"))
                    }
                }
                ForEach(hub.peers, id: \.self) { peer in
                    Button {
                        hub.connect(peer)
                    } label: {
                        Label(NearbyHub.friendly(peer), systemImage: "iphone.and.arrow.forward")
                    }
                }
            }
        }
    }

    @ViewBuilder private var connected: some View {
        Section {
            if let peer = hub.selectedPeer {
                LabeledContent(L("Connected to")) { Text(verbatim: NearbyHub.friendly(peer)) }
            }
            LabeledContent(L("Device fingerprint")) {
                Text(verbatim: hub.peerID).font(.system(.caption, design: .monospaced))
            }
            Button(L("Disconnect"), role: .destructive) { hub.stop() }
        }
    }

    @ViewBuilder private func review(_ offer: NearbyOffer) -> some View {
        Section {
            if offer.chat != nil {
                Toggle(isOn: $grant.chat) {
                    LabeledContent(L("Chat messages"), value: String(offer.messageCount))
                }
                .onChange(of: grant.chat) { _, value in if !value { grant.live = false } }
            }
            if !offer.noteIDs.isEmpty {
                Toggle(isOn: $grant.notes) {
                    LabeledContent(L("Saved memories"), value: String(offer.noteIDs.count))
                }
            }
            if offer.appearance {
                Toggle(L("Appearance and writing preferences"), isOn: $grant.appearance)
            }
            if grant.chat || grant.notes {
                Picker(L("Import mode"), selection: $grant.copy) {
                    Text(L("Merge by record ID")).tag(false)
                    Text(L("Import a copy")).tag(true)
                }
                .onChange(of: grant.copy) { _, value in if value { grant.live = false } }
            }
            if offer.live && grant.chat && !grant.copy {
                Toggle(L("Receive new messages while connected"), isOn: $grant.live)
            }
            Button(L("Accept selected items")) { hub.accept(grant) }
                .disabled(grant.empty)
            Button(L("Decline"), role: .destructive) { hub.stopReceiving() }
        } header: {
            Text(L("Review incoming items"))
        } footer: {
            Text(
                L(
                    "Merge keeps newer records. Imported memories start disabled. Review them before enabling recall."
                ))
        }
    }

    @ViewBuilder private var sharing: some View {
        if hub.outgoing != nil || hub.busy {
            Section(hub.sendingLive ? L("Sending live updates") : L("Outgoing transfer")) {
                if let id = hub.outgoing?.chat,
                    let thread = session.conversations.first(where: { $0.id == id })
                {
                    Text(verbatim: thread.title).lineLimit(2)
                }
                Button(L("Stop sharing"), role: .destructive) { hub.stopSending() }
            }
        } else {
            Section {
                Picker(L("Text conversation"), selection: $chat) {
                    Text(L("No chat")).tag("")
                    ForEach(session.conversations.filter { !$0.privateMode && $0.deviceOnly != true }) { thread in
                        Text(verbatim: String(thread.title.prefix(60))).tag(thread.id)
                    }
                }
                .onChange(of: chat) { _, value in if value.isEmpty { live = false } }
                if !chat.isEmpty {
                    Toggle(L("Send live updates for this chat"), isOn: $live)
                        .onChange(of: live) { _, value in
                            if value {
                                notes = []
                                appearance = false
                            }
                        }
                }
                if !live {
                    DisclosureGroup {
                        NotebookRows(
                            store: session.store, documents: false, revision: session.notebookRevision,
                            unscoped: true
                        ) { item in
                            Toggle(
                                isOn: Binding(
                                    get: { notes.contains(item.id) },
                                    set: { on in
                                        if on { notes.insert(item.id) } else { notes.remove(item.id) }
                                    })
                            ) {
                                Text(verbatim: String(item.text.prefix(120))).lineLimit(3)
                            }
                            .disabled(notes.count >= NearbyRules.noteLimit && !notes.contains(item.id))
                        }
                    } label: {
                        LabeledContent(L("Saved memories"), value: String(notes.count))
                    }
                    Toggle(L("Appearance and writing preferences"), isOn: $appearance)
                    if appearance {
                        Text(L("Includes the theme, reasoning level, suggestions and Enter to send."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button(L("Offer selected items")) { hub.offer(selection) }
                    .disabled(selection.empty)
            } header: {
                Text(L("Send to this device"))
            } footer: {
                Text(
                    L(
                        "Review the selected text for secrets. Private chats, attachments, keys, network settings and instructions stay here. Live updates do not propagate deletions."
                    ))
            }
        }
    }

    @ViewBuilder private var trusted: some View {
        if !hub.known.isEmpty {
            Section {
                ForEach(hub.known) { device in
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: device.label)
                            Text(verbatim: device.shortID).font(.system(.caption, design: .monospaced))
                            Text(device.lastSeen, style: .date).font(.caption).foregroundStyle(.secondary)
                            Text(L("Transfers") + " · " + String(device.transfers))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Rename")) {
                            nickname = device.label
                            renaming = device
                        }
                        .buttonStyle(.borderless)
                        Button(L("Forget"), role: .destructive) { removing = device }
                            .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text(L("Trusted devices"))
            } footer: {
                Text(L("Paired devices can reconnect without a new code. Each transfer needs approval."))
            }
        }
    }
}
