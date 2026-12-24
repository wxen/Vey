// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI

private enum LocalInbox {
    static let bridge = MessageBridge(databaseFile: {
        try Home.directory().appendingPathComponent("inbox.sqlite")
    })

    static func describeError(_ error: Error) -> String {
        switch error as? VeyFault {
        case .native("encrypted_room"): return L("This Matrix room is encrypted. No message was sent.")
        case .native("room_unverified"): return L("Could not verify this room’s encryption settings.")
        case .native("invalid_thread"), .native("invalid_timestamp"):
            return L("Check the topic or thread identifier.")
        case .native("invalid_room"), .native("invalid_number"):
            return L("Check the room or channel ID in Services.")
        case .native("invalid_credential"): return L("Check the messaging token in Services.")
        case .native("text_limit"): return L("This message exceeds the channel’s text limit.")
        case .native("invalid_state"), .native("stale_lease"), .native("stale_revision"):
            return L("The inbox changed. Review the latest status before continuing.")
        case .native("provider_error"):
            return L("The messaging service rejected the request. Check its permissions.")
        case .native("storage_full"): return L("Could not open local storage. Check available space.")
        default: return describe(error)
        }
    }
}

private struct InboxDraft {
    var room = ""
    var thread = ""
    var text = ""
}

private struct MessageReview: Identifiable {
    enum Mode { case send, cancel, close, record }
    let id = UUID()
    let service: Service
    let item: BridgeItem?
    let draft: InboxDraft
    let mode: Mode

    var duplicateRisk: Bool { mode == .send && item?.state == "uncertain" }

    var title: String {
        switch mode {
        case .send: return duplicateRisk ? L("Review a possible duplicate") : L("Review and send")
        case .cancel: return L("Cancel queued message")
        case .close: return L("Close without resending")
        case .record: return L("Record delivery")
        }
    }

    var action: String {
        switch mode {
        case .send: return duplicateRisk ? L("Send again despite duplicate risk") : L("Send")
        case .cancel: return L("Cancel queued message")
        case .close: return L("Close without resending")
        case .record: return L("Save receipt")
        }
    }
}

private struct MessageReviewSheet: View {
    let review: MessageReview
    let confirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var receipt = ""
    private var cleanReceipt: String { receipt.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool {
        review.mode != .record
            || (!cleanReceipt.isEmpty && cleanReceipt.utf8.count <= 512
                && !cleanReceipt.contains(where: { $0.isWhitespace }))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(L("Account"), value: review.service.title)
                    LabeledContent(L("Server"), value: URL(string: review.service.baseURL)?.host ?? "")
                    LabeledContent(L("Room or channel ID"), value: review.draft.room)
                    if !review.draft.thread.isEmpty {
                        LabeledContent(L("Topic or thread ID"), value: review.draft.thread)
                    }
                }
                Section(L("Message")) { Text(review.draft.text).textSelection(.enabled) }
                if review.mode == .record {
                    Section {
                        TextField(L("Receipt ID"), text: $receipt).autocorrectionDisabled()
                            #if os(iOS)
                                .textInputAutocapitalization(.never)
                            #endif
                    } footer: {
                        Text(
                            L(
                                "Use the ID from the original channel after verifying delivery. This only updates the local record."
                            ))
                    }
                }
                Section {
                    if review.duplicateRisk {
                        Label(
                            L("The first attempt may have arrived. Check the channel before resending."),
                            systemImage: "exclamationmark.triangle"
                        ).foregroundStyle(.orange)
                    } else if review.mode == .close {
                        Text(L("This closes the local record. It cannot recall a delivered message."))
                    }
                    Button(
                        review.action, role: review.duplicateRisk || review.mode == .cancel ? .destructive : nil
                    ) {
                        confirm(cleanReceipt)
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier("im-confirm")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(review.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, idealWidth: 520, minHeight: 410, idealHeight: 540)
        #endif
    }
}

@MainActor
struct MessagingPage: View {
    @Environment(Session.self) private var app
    @State private var selection = ""
    @State private var draft = InboxDraft()
    @State private var drafts = [String: InboxDraft]()
    @State private var items = [BridgeItem]()
    @State private var hasOlder = false
    @State private var outgoingOnly = false
    @State private var busy = false
    @State private var review: MessageReview?
    @State private var status = ""
    private var services: [Service] { app.prefs.ordered(.im) }
    private var selected: Service? { services.first { $0.id == selection } }
    private var cleanDraft: InboxDraft {
        InboxDraft(
            room: draft.room.trimmingCharacters(in: .whitespacesAndNewlines),
            thread: draft.thread.trimmingCharacters(in: .whitespacesAndNewlines), text: draft.text)
    }

    var body: some View {
        Form {
            accounts
            if let service = selected {
                composer(service)
                if busy || !status.isEmpty {
                    Section {
                        if busy { ProgressView().controlSize(.small) }
                        if !status.isEmpty { Text(status).font(.callout) }
                    }
                }
                Section {
                    Picker(L("Local messages"), selection: $outgoingOnly) {
                        Text(L("All")).tag(false)
                        Text(L("Outbox")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(busy)
                    if items.isEmpty {
                        Label(L("No local messages yet"), systemImage: "tray").foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        messageRow(item, service: service)
                    }
                    if hasOlder {
                        Button(L("Load older messages")) { Task { await load(service, append: true) } }
                            .disabled(busy)
                    }
                } header: {
                    HStack {
                        Text(service.title)
                        Spacer()
                        Button(L("Refresh local status"), systemImage: "arrow.clockwise") {
                            Task { await load(service) }
                        }.labelStyle(.iconOnly).disabled(busy)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: services.map(\.id), initial: true) { _, accounts in
            if !accounts.contains(selection) { selection = accounts.first ?? "" }
        }
        .onChange(of: selection) { old, value in
            if !old.isEmpty { drafts[old] = draft }
            let room = selected?.provider == "slack" ? selected?.model ?? "" : ""
            draft = drafts[value] ?? InboxDraft(room: room)
            items = []
            hasOlder = false
            status = ""
            review = nil
        }
        .onChange(of: outgoingOnly) {
            items = []
            hasOlder = false
        }
        .task(id: selection + (outgoingOnly ? "/out" : "/all")) {
            if let service = selected { await load(service) }
        }
        .sheet(item: $review) { action in
            MessageReviewSheet(review: action) { receipt in
                guard !busy, selected == action.service else {
                    review = nil
                    status = L("The account changed. Review the destination again.")
                    return
                }
                review = nil
                busy = true
                Task { await perform(action, receipt: receipt) }
            }
        }
    }

    private var accounts: some View {
        Section {
            Destination(.services)
            if services.isEmpty {
                Text(L("Add a Telegram bot, Slack app or Matrix connection in Services."))
                    .foregroundStyle(.secondary)
            } else {
                Picker(L("Account"), selection: $selection) {
                    ForEach(services) { service in Text(service.title).tag(service.id) }
                }.disabled(busy)
                Button(L("Fetch messages"), systemImage: "arrow.down.circle") {
                    guard let selected, !busy else { return }
                    busy = true
                    Task { await receive(selected) }
                }.disabled(busy).accessibilityIdentifier("im-fetch")
            }
        } footer: {
            Text(
                L(
                    "Messages stay in a separate local inbox. Vey never replies automatically. Only unencrypted Matrix rooms are supported."
                ))
        }
    }

    private func composer(_ service: Service) -> some View {
        Section(L("Outgoing message")) {
            TextField(L("Room or channel ID"), text: $draft.room).autocorrectionDisabled()
                .accessibilityIdentifier("im-room")
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            TextField(L("Topic or thread ID (optional)"), text: $draft.thread).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            TextField(L("Message"), text: $draft.text, axis: .vertical)
                .lineLimit(1...6).accessibilityIdentifier("im-text")
            Button(L("Review and send"), systemImage: "paperplane") {
                review = MessageReview(service: service, item: nil, draft: cleanDraft, mode: .send)
            }
            .disabled(
                cleanDraft.room.isEmpty || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .accessibilityIdentifier("im-review")
        }.disabled(busy)
    }

    private func messageRow(_ item: BridgeItem, service: Service) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: item.incoming ? "arrow.down.left" : "arrow.up.right")
                    .accessibilityLabel(item.incoming ? L("Received") : L("Outgoing message"))
                Text([item.sender, item.room].filter { !$0.isEmpty }.joined(separator: " · "))
                    .lineLimit(2)
                Spacer()
                Text(item.date, format: .dateTime.month().day().hour().minute())
            }.font(.caption).foregroundStyle(.secondary)
            Text(item.text).textSelection(.enabled)
            if !item.thread.isEmpty {
                Text(L("Topic or thread ID") + " · " + item.thread)
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Label(stateTitle(item.state), systemImage: stateIcon(item.state))
                    .font(.caption).foregroundStyle(stateColor(item.state))
                if item.state == "retry" && item.dueDate > Date.now {
                    Text(item.dueDate, style: .time).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if item.state == "unread" {
                    Button(L("Mark as read")) { markRead(item, service: service) }
                } else if ["pending", "retry", "failed"].contains(item.state) && item.error != "encrypted_room"
                {
                    Button(L("Review delivery")) { reviewItem(item, service, .send) }
                }
                Menu {
                    Button(L("Copy"), systemImage: "doc.on.doc") { Platform.copy(item.text) }
                    Button(L("Use room"), systemImage: "arrowshape.turn.up.left") {
                        draft.room = item.room
                        draft.thread = item.thread
                    }
                    if service.provider != "telegram" && !item.remoteID.isEmpty {
                        Button(L("Reply in thread"), systemImage: "text.bubble") {
                            draft.room = item.room
                            draft.thread = item.thread.isEmpty ? item.remoteID : item.thread
                        }
                    }
                    if !item.remoteID.isEmpty {
                        Button(L("Copy receipt ID"), systemImage: "number") { Platform.copy(item.remoteID) }
                    }
                    if item.state == "uncertain" {
                        Button(L("Record delivery")) { reviewItem(item, service, .record) }
                        Button(L("Close without resending")) { reviewItem(item, service, .close) }
                        Button(L("Review a possible duplicate")) { reviewItem(item, service, .send) }
                    }
                    if ["pending", "retry", "leased"].contains(item.state) {
                        Button(L("Cancel queued message"), role: .destructive) {
                            reviewItem(item, service, .cancel)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.body).frame(minWidth: 28, minHeight: 28)
                }
                .accessibilityLabel(L("Message actions"))
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .font(.callout).buttonStyle(.borderless).disabled(busy)
            if item.state == "uncertain" {
                Text(
                    L(
                        "Check the channel before choosing a delivery action. Later messages in this room will wait."
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
            } else if item.error == "rejected" {
                Text(L("Check the account permissions and destination before retrying."))
                    .font(.caption).foregroundStyle(.secondary)
            } else if item.error == "encrypted_room" {
                Text(L("This Matrix room is encrypted. No message was sent."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4)
    }

    private func reviewItem(_ item: BridgeItem, _ service: Service, _ mode: MessageReview.Mode) {
        let pending = InboxDraft(room: item.room, thread: item.thread, text: item.text)
        review = MessageReview(service: service, item: item, draft: pending, mode: mode)
    }

    private func stateTitle(_ state: String) -> String {
        switch state {
        case "read": return L("Read locally")
        case "unread": return L("Unread")
        case "pending": return L("Queued")
        case "retry": return L("Waiting to retry")
        case "leased", "sending": return L("Sending")
        case "sent": return L("Sent")
        case "failed": return L("Delivery failed")
        case "uncertain": return L("Delivery unconfirmed")
        case "cancelled": return L("Closed")
        default: return L("Unknown status")
        }
    }

    private func stateIcon(_ state: String) -> String {
        switch state {
        case "unread": return "envelope.fill"
        case "read": return "envelope.open"
        case "sent": return "checkmark.circle"
        case "failed", "uncertain": return "exclamationmark.triangle"
        case "cancelled": return "circle.slash"
        default: return "clock"
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "failed", "uncertain": return .orange
        case "unread": return .accentColor
        case "sent": return .green
        default: return .secondary
        }
    }

    private func load(_ service: Service, append: Bool = false) async {
        let account = InboxAccount(id: service.id, provider: service.provider)
        let before = append ? items.last?.row : nil
        do {
            let filter = outgoingOnly
            let page = try await LocalInbox.bridge.list(account, before: before, outgoingOnly: filter)
            guard !Task.isCancelled, selected?.id == service.id, filter == outgoingOnly else { return }
            if append {
                guard items.last?.row == before else { return }
                items.append(contentsOf: page.items)
            } else {
                items = page.items
            }
            hasOlder = page.more
        } catch {
            if selected?.id == service.id { status = LocalInbox.describeError(error) }
        }
    }

    private func markRead(_ item: BridgeItem, service: Service) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let changed = try await LocalInbox.bridge.update(item, action: .read)
                if selected?.id == service.id, let i = items.firstIndex(where: { $0.id == item.id }) {
                    items[i] = changed
                }
            } catch { status = LocalInbox.describeError(error) }
        }
    }

    private func receive(_ service: Service) async {
        defer { busy = false }
        do {
            let result = try await LocalInbox.bridge.receive(app.prefs.route(service))
            guard selected?.id == service.id else { return }
            status = L("New messages") + " · " + String(result.inserted)
            if result.more { status += "\n" + L("More history is available. Fetch again to continue.") }
            if result.hasGaps { status += "\n" + L("The server returned a partial timeline.") }
        } catch { status = LocalInbox.describeError(error) }
        await load(service)
    }

    private func perform(_ action: MessageReview, receipt: String) async {
        defer { busy = false }
        let service = action.service
        do {
            guard selected == service else { throw VeyFault.config }
            if action.mode == .send {
                let route = try app.prefs.route(service)
                let item: BridgeItem
                if let existing = action.item {
                    item = existing
                } else {
                    item = try await LocalInbox.bridge.enqueue(
                        InboxAccount(route),
                        id: action.id.uuidString.lowercased(), room: action.draft.room,
                        thread: action.draft.thread, text: action.draft.text)
                    // The durable queue now owns the message. A network failure must not
                    // put it back into the composer under a second ID.
                    if selected == service { draft.text = "" }
                }
                let result = try await LocalInbox.bridge.deliver(
                    item, route: route,
                    confirmDuplicateRisk: action.duplicateRisk)
                switch result {
                case .waiting:
                    status = L(
                        "Queued. Wait for the channel cooldown or resolve an earlier message, then review delivery."
                    )
                case .updated(let latest):
                    status = stateTitle(latest.state)
                }
            } else if let item = action.item {
                let update: InboxAction
                switch action.mode {
                case .record: update = .recordReceipt(receipt)
                case .close: update = .closeUncertain
                default: update = .cancel
                }
                let result = try await LocalInbox.bridge.update(item, action: update)
                status = stateTitle(result.state)
            }
        } catch { status = LocalInbox.describeError(error) }
        await load(service)
    }
}
