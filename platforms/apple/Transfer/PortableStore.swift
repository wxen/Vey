// SPDX-License-Identifier: MIT
import Foundation

extension PortablePacket.Appearance {
    init(_ prefs: Preferences) {
        self.init(
            theme: prefs.theme.appearance.rawValue,
            glass: prefs.theme.surface == .glass, size: max(14, min(24, Int(prefs.theme.textSize.rounded()))))
    }

    func apply(_ prefs: inout Preferences) throws {
        guard let mode = ChatTheme.Appearance(rawValue: theme), (14...24).contains(size) else {
            throw PortableFault.unsupported
        }
        prefs.theme.appearance = mode
        prefs.theme.surface = glass ? .glass : .flat
        prefs.theme.textSize = Double(size)
    }
}

struct PortableSelection: Equatable, Sendable {
    var chatID: String?
    var noteIDs = Set<String>()
    var appearance: PortablePacket.Appearance?
    var empty: Bool { chatID == nil && noteIDs.isEmpty && appearance == nil }
}

struct PortableReceipt: Sendable {
    let chatID: String?
    let noteIDs: [String]
}

extension LocalStore {
    /// Re-read from the store for the review and again before encryption. A stale
    /// selection, changed contents or expired entry requires another review.
    func portableExport(_ selection: PortableSelection, at date: Date = .now) throws -> PortablePacket {
        guard !selection.empty, selection.noteIDs.count <= 64 else { throw PortableFault.empty }
        func row(_ kind: String, id: String) throws -> Object {
            guard
                let item = try request(["op": "list", "kind": kind, "id": id, "limit": 1]).objects("records").first,
                item.string("id") == id, !item.flag("deleted"), item.object("data").string("id") == id
            else { throw PortableFault.changed }
            return item.object("data")
        }
        var result = PortablePacket()
        if let id = selection.chatID {
            let thread = try Encode.read(Conversation.self, row("thread", id: id))
            guard !thread.privateMode, thread.deviceOnly != true else { throw PortableFault.unsupported }
            let page = try request(["op": "list", "kind": "message", "parent": id, "limit": 501, "ascending": true])
            let rows = page.objects("records")
            guard !page.flag("more"), rows.count <= 500 else { throw PortableFault.tooLarge }
            let visible = try rows.compactMap { item -> PortablePacket.Message? in
                let record = try Encode.read(Message.self, item.object("data"))
                guard record.id == item.string("id"), item.string("parent") == id else {
                    throw PortableFault.malformed
                }
                guard record.complete, record.role == "user" || record.role == "assistant",
                    !record.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return nil }
                return PortablePacket.Message(role: record.role, text: record.text)
            }
            guard visible.contains(where: { $0.role == "user" }) else { throw PortableFault.empty }
            result.chat = .init(title: thread.title, messages: visible)
        }
        for id in selection.noteIDs.sorted() {
            let note = try Encode.read(Recall.self, row("memory", id: id))
            guard note.scope.isEmpty, note.available(in: "", at: date) else { throw PortableFault.changed }
            result.notes.append(.init(title: note.title, text: note.text))
        }
        result.appearance = selection.appearance
        _ = try result.encoded()
        return result
    }

    func portableSeal(_ selection: PortableSelection, reviewed: PortablePacket) throws -> PortableEnvelope.Sealed {
        let latest = try portableExport(selection)
        guard latest == reviewed else { throw PortableFault.changed }
        return try PortableEnvelope.seal(latest)
    }

    /// Import as new local records in one SQLite transaction. This never assigns a
    /// current conversation, model, action or permission. Imported notes start disabled.
    func portableImport(_ packet: PortablePacket) throws -> PortableReceipt {
        _ = try packet.encoded()
        let now = ClockStamp.now
        var rows = [Object]()
        func append<T: Encodable>(_ kind: String, id: String, parent: String = "", order: Int, data: T) throws {
            rows.append([
                "kind": kind, "id": id, "parent": parent, "stamp": now,
                "origin": origin, "order": order, "data": try Encode.object(data),
            ])
        }
        var importedID: String?, notes = [String]()
        if let chat = packet.chat {
            let thread = Conversation(title: chat.title.isEmpty ? L("Imported chat") : chat.title, updated: now)
            try append("thread", id: thread.id, order: now, data: thread)
            importedID = thread.id
            let first = now - chat.messages.count
            for (i, entry) in chat.messages.enumerated() {
                let message = Message(role: entry.role, text: entry.text, time: first + i, importedHistory: true)
                try append("message", id: message.id, parent: thread.id, order: message.time, data: message)
            }
        }
        for (i, entry) in packet.notes.enumerated() {
            let note = Recall(title: entry.title, text: entry.text, updated: now - i, enabled: false)
            try append("memory", id: note.id, order: note.updated, data: note)
            notes.append(note.id)
        }
        if !rows.isEmpty { _ = try request(["op": "write", "records": rows]) }
        return PortableReceipt(chatID: importedID, noteIDs: notes)
    }
}
