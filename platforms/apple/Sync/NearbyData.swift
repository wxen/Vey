// SPDX-License-Identifier: MIT
import Foundation

/// Both devices explicitly select scopes. Only IDs and counts are sent with
/// the initial offer. A grant is tied to a single, authenticated connection.
struct NearbySelection: Sendable, Equatable {
    var chat: String?
    var notes: Set<String> = []
    var appearance = false
    var live = false
    var empty: Bool { chat == nil && notes.isEmpty && !appearance }
}

struct NearbyOffer: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    let chat: String?
    let messageCount: Int
    let noteIDs: [String]
    let appearance: Bool
    let live: Bool

    func validate() throws {
        if let chat { try NearbyRules.id(chat) }
        guard chat != nil || !noteIDs.isEmpty || appearance,
            chat == nil ? messageCount == 0 : (1...NearbyRules.messageLimit).contains(messageCount),
            noteIDs.count <= NearbyRules.noteLimit, Set(noteIDs).count == noteIDs.count,
            !live || (chat != nil && noteIDs.isEmpty && !appearance)
        else {
            throw NearbyFault.malformed
        }
        for id in noteIDs { try NearbyRules.id(id) }
    }
}

struct NearbyGrant: Codable, Sendable, Equatable {
    var chat = false
    var notes = false
    var appearance = false
    var copy = false
    var live = false
    var empty: Bool { !chat && !notes && !appearance }

    func validate(against offer: NearbyOffer) throws {
        try offer.validate()
        guard !empty, !chat || offer.chat != nil, !notes || !offer.noteIDs.isEmpty,
            !appearance || offer.appearance, !live || (chat && offer.live && !copy)
        else {
            throw NearbyFault.restricted
        }
    }
}

/// No model settings, links, files, endpoint IDs or permissions are transferable.
struct NearbyAppearance: Codable, Sendable, Equatable {
    let theme: ChatTheme
    let enterToSend: Bool
    let showSuggestions: Bool
    let depth: Int

    init(_ p: Preferences) {
        theme = p.theme
        enterToSend = p.enterToSend
        showSuggestions = p.showSuggestions
        depth = min(max(p.depth, 0), 4)
    }
    func apply(to prefs: inout Preferences) throws {
        guard (0...4).contains(depth) else { throw NearbyFault.malformed }
        prefs.theme = theme
        prefs.enterToSend = enterToSend
        prefs.showSuggestions = showSuggestions
        prefs.depth = depth
    }
}

struct NearbyMessage: Codable, Sendable, Equatable {
    var id: String
    var stamp: Int
    let time: Int
    let role: String
    let text: String
    let starred: Bool
}

struct NearbyChat: Codable, Sendable, Equatable {
    var id: String
    let title: String
    let updated: Int
    let stamp: Int
    var messages: [NearbyMessage]
}

struct NearbyNote: Codable, Sendable, Equatable {
    var id: String
    let title: String
    let text: String
    let updated: Int
    let stamp: Int
}

struct NearbyArchive: Codable, Sendable, Equatable {
    var chat: NearbyChat?
    var notes: [NearbyNote] = []
    var appearance: NearbyAppearance?

    func offer(live: Bool) throws -> NearbyOffer {
        let result = NearbyOffer(
            chat: chat?.id, messageCount: chat?.messages.count ?? 0,
            noteIDs: notes.map(\.id), appearance: appearance != nil, live: live)
        try result.validate()
        return result
    }

    func selected(_ grant: NearbyGrant) -> NearbyArchive {
        NearbyArchive(
            chat: grant.chat ? chat : nil, notes: grant.notes ? notes : [],
            appearance: grant.appearance ? appearance : nil)
    }

    func validate(_ offer: NearbyOffer, _ grant: NearbyGrant, delta: Bool) throws {
        try grant.validate(against: offer)
        guard !delta || grant.live, chat?.id == (grant.chat ? offer.chat : nil),
            notes.map(\.id) == (grant.notes ? offer.noteIDs : []),
            (appearance != nil) == grant.appearance
        else { throw NearbyFault.restricted }
        if let chat {
            guard chat.messages.count <= NearbyRules.messageLimit,
                delta || chat.messages.count == offer.messageCount,
                Set(chat.messages.map(\.id)).count == chat.messages.count
            else {
                throw NearbyFault.malformed
            }
            try NearbyRules.text(chat.title, bytes: 1024)
            try NearbyRules.stamp(chat.updated)
            try NearbyRules.stamp(chat.stamp)
            for item in chat.messages {
                try NearbyRules.id(item.id)
                try NearbyRules.stamp(item.time)
                try NearbyRules.stamp(item.stamp)
                try NearbyRules.text(item.text, bytes: 131_072)
                guard item.role == "user" || item.role == "assistant" else { throw NearbyFault.restricted }
            }
        }
        for item in notes {
            try NearbyRules.text(item.title, bytes: 1024)
            try NearbyRules.text(item.text, bytes: 16_384)
            try NearbyRules.stamp(item.stamp)
            try NearbyRules.stamp(item.updated)
        }
        if let appearance, !(0...4).contains(appearance.depth) { throw NearbyFault.malformed }
        guard try JSONEncoder().encode(self).count < NearbyChannel.maximum - 1024 else {
            throw NearbyFault.tooLarge
        }
    }

    func changes(since previous: NearbyRevision?) -> NearbyArchive? {
        guard let chat else { return nil }
        let changed = chat.messages.filter { previous?.messages[$0.id] != $0.stamp }
        guard !changed.isEmpty || previous?.stamp != chat.stamp else { return nil }
        var updated = chat
        updated.messages = changed
        return NearbyArchive(chat: updated)
    }
}

struct NearbyRevision: Sendable {
    let stamp: Int
    let messages: [String: Int]

    init(_ chat: NearbyChat) {
        stamp = chat.stamp
        messages = Dictionary(chat.messages.map { ($0.id, $0.stamp) }, uniquingKeysWith: max)
    }
}

enum NearbyPacket: Codable, Sendable {
    case trust(Bool)
    case confirm
    case offer(NearbyOffer)
    case accept(UUID, NearbyGrant)
    case content(UUID, NearbyArchive, Bool)
    case receipt(UUID, Int)
    case decline(UUID)
    case pause(UUID)
}

enum NearbyRules {
    static let messageLimit = 500
    static let noteLimit = 64
    // Best-effort screening of free-form text complements the strict field
    // allowlist. The sender must review their own selected messages and notes.
    private static let credential = try? NSRegularExpression(
        pattern:
            #"(?i)(?:https?://[^\s/@]{1,1024}@|\b(?:api[_ -]?key|auth(?:orization)?|password|secret|access[_ -]?token)\s*[:=]\s*\S+|\bbearer\s+\S+|-----BEGIN [^\r\n]*PRIVATE KEY-----|\b(?:sk[-_]|gh[pours]_|github_pat_|AIza|xox[baprs]-)[A-Za-z0-9_-]{12,}|[A-Za-z0-9_+/=-]{32,})"#
    )
    static func text(_ value: String, bytes: Int) throws {
        guard value.utf8.count <= bytes else { throw NearbyFault.tooLarge }
        guard !value.contains("\0"), let credential,
            credential.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) == nil
        else {
            throw NearbyFault.restricted
        }
    }
    static func id(_ id: String) throws {
        guard let parsed = UUID(uuidString: id), parsed.uuidString.lowercased() == id else {
            throw NearbyFault.malformed
        }
    }
    static func stamp(_ value: Int) throws {
        guard value > 0, value <= ClockStamp.now + 300_000 else { throw NearbyFault.malformed }
    }
}

struct NearbyImport: Sendable {
    let changed: Int
    let threadID: String?
}

extension LocalStore {
    private func nearbyRow(_ kind: String, _ id: String) throws -> Object? {
        try request(["op": "list", "kind": kind, "id": id, "limit": 1, "deleted": true]).objects("records")
            .first
    }

    private func nearbyTimeline(_ id: String) throws -> [Object] {
        let result = try request([
            "op": "list", "kind": "message", "parent": id,
            "limit": NearbyRules.messageLimit + 1, "ascending": true,
        ])
        let rows = result.objects("records")
        guard !result.flag("more"), rows.count <= NearbyRules.messageLimit else { throw NearbyFault.tooLarge }
        return rows
    }

    private func shareable(_ m: Message) -> Bool {
        m.filename == nil && m.contentType == nil && m.reference == nil
            && m.imageLocal == nil && m.attachmentExcerpt == nil
    }

    func nearbyExport(_ selection: NearbySelection, appearance: NearbyAppearance?) throws -> NearbyArchive {
        guard !selection.empty, selection.notes.count <= NearbyRules.noteLimit else {
            throw NearbyFault.restricted
        }
        var content = NearbyArchive()
        if let id = selection.chat {
            try NearbyRules.id(id)
            guard let row = try nearbyRow("thread", id), !row.flag("deleted") else {
                throw NearbyFault.stopped
            }
            let conversation = try Encode.read(Conversation.self, row.object("data"))
            guard !conversation.privateMode, conversation.deviceOnly != true, conversation.id == id else { throw NearbyFault.restricted }
            var messages: [NearbyMessage] = []
            var size = 0
            for entry in try nearbyTimeline(id) {
                let m = try Encode.read(Message.self, entry.object("data"))
                guard shareable(m), m.id == entry.string("id") else { throw NearbyFault.restricted }
                if !m.complete || m.text.isEmpty { continue }
                size += m.text.utf8.count
                guard size < NearbyChannel.maximum else { throw NearbyFault.tooLarge }
                messages.append(
                    NearbyMessage(
                        id: m.id, stamp: entry.integer("stamp"),
                        time: m.time, role: m.role, text: m.text, starred: m.starred))
            }
            guard !messages.isEmpty else { throw NearbyFault.incomplete }
            content.chat = NearbyChat(
                id: id, title: conversation.title, updated: conversation.updated,
                stamp: row.integer("stamp"), messages: messages)
        }
        for id in selection.notes.sorted() {
            try NearbyRules.id(id)
            guard let row = try nearbyRow("memory", id), !row.flag("deleted") else {
                throw NearbyFault.stopped
            }
            let note = try Encode.read(Recall.self, row.object("data"))
            guard note.id == id, note.scope.isEmpty else { throw NearbyFault.restricted }
            content.notes.append(
                NearbyNote(
                    id: id, title: note.title, text: note.text,
                    updated: note.updated, stamp: row.integer("stamp")))
        }
        if selection.appearance { content.appearance = appearance }
        let offer = try content.offer(live: selection.live)
        try content.validate(
            offer,
            NearbyGrant(
                chat: selection.chat != nil, notes: !selection.notes.isEmpty,
                appearance: selection.appearance, live: selection.live), delta: false)
        return content
    }

    /// Received data can only append/merge visible records. Deletions, hidden
    /// fields, service bindings, tasks and instructions are not transferable.
    func nearbyImport(
        _ content: NearbyArchive, offer: NearbyOffer, grant: NearbyGrant, delta: Bool,
        peerKey: Data
    ) throws -> NearbyImport {
        try Task.checkCancellation()
        guard peerKey.count == 32 else { throw NearbyFault.untrusted }
        try content.validate(offer, grant, delta: delta)
        let sender = NearbyIdentity.fingerprint(peerKey)
        var rows = [Object]()
        func add<T: Encodable>(
            _ kind: String, _ id: String, _ parent: String, _ stamp: Int, _ order: Int, _ data: T
        ) throws {
            rows.append([
                "kind": kind, "id": id, "parent": parent, "stamp": stamp, "origin": sender,
                "order": order, "data": try Encode.object(data),
            ])
        }
        var importedID: String?
        if let chat = content.chat {
            let id = grant.copy ? uuid() : chat.id
            importedID = id
            var thread = Conversation(id: id, title: chat.title, updated: chat.updated)
            var existingMessages: [String: Message] = [:]
            if let old = try nearbyRow("thread", id) {
                guard !old.flag("deleted") else { throw NearbyFault.collision }
                let local = try Encode.read(Conversation.self, old.object("data"))
                guard !local.privateMode, local.deviceOnly != true else { throw NearbyFault.restricted }
                thread = local
                if old.integer("stamp") <= chat.stamp { thread.title = chat.title }
                thread.updated = max(thread.updated, chat.updated)
                for entry in try nearbyTimeline(id) {
                    let value = try Encode.read(Message.self, entry.object("data"))
                    guard shareable(value) else { throw NearbyFault.restricted }
                    existingMessages[value.id] = value
                }
            } else if delta {
                throw NearbyFault.stopped
            }
            // A delta is bounded independently and in the context of its
            // destination. Do not let a succession of valid deltas grow an
            // imported chat beyond the same limit used by the sender.
            let combinedCount =
                existingMessages.count
                + chat.messages.filter { existingMessages[$0.id] == nil }.count
            guard combinedCount <= NearbyRules.messageLimit else { throw NearbyFault.tooLarge }
            try add("thread", id, "", chat.stamp, thread.updated, thread)
            for item in chat.messages {
                // Received text is history. A star update keeps the existing row's local provenance.
                var message = Message(
                    id: grant.copy ? uuid() : item.id, role: item.role,
                    text: item.text, time: item.time, starred: item.starred, importedHistory: true)
                if let old = existingMessages[message.id] {
                    guard old.time == item.time, old.text == item.text, old.role == item.role else {
                        throw NearbyFault.collision
                    }
                    message = old
                    message.starred = item.starred
                }
                try add("message", message.id, id, item.stamp, item.time, message)
            }
        }
        for item in content.notes {
            let id = grant.copy ? uuid() : item.id
            var note = Recall(
                id: id, title: item.title, text: item.text, updated: item.updated, enabled: false)
            if let row = try nearbyRow("memory", id) {
                guard !row.flag("deleted") else { throw NearbyFault.collision }
                let old = try Encode.read(Recall.self, row.object("data"))
                guard old.scope.isEmpty else { throw NearbyFault.restricted }
                note = old
                note.title = item.title
                note.text = item.text
                note.updated = item.updated
                if old.text != item.text { note.enabled = false }
            }
            try add("memory", id, "", item.stamp, item.updated, note)
        }
        try Task.checkCancellation()
        let changed = rows.isEmpty ? 0 : try request(["op": "merge", "records": rows]).integer("changed")
        return NearbyImport(changed: changed, threadID: importedID)
    }
}
