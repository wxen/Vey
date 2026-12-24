// SPDX-License-Identifier: MIT
import Foundation

struct ModelHistory: Sendable {
    var rows: [Message]
    var truncated = false
    var anchors: [EarlierPassage] = []
    var limited = false
}
struct EarlierPassage: Codable, Sendable {
    let id: String
    let updated: Int
    let text: String
}
extension LocalStore {
    func recent(thread: String, endingAt: String, budget: Int, includeEarlier: Bool, query: String) throws
        -> ModelHistory
    {
        let bytes = max(32_768, min(1_048_576, min(budget, 262_144) * 4))
        let data = try request(["op": "window", "parent": thread, "id": endingAt, "limit": 512, "bytes": bytes])
        let records = data.objects("records")
        let rows = try records.map { try Encode.read(Message.self, $0.object("data")) }
        var result = ModelHistory(rows: rows, truncated: data.flag("more"))
        guard includeEarlier, result.truncated, let first = records.first, !query.isEmpty else { return result }
        let matches = try earlier(thread: thread, before: first.integer("order"), query: query)
        result.anchors = matches.0
        result.limited = matches.1
        return result
    }
    func earlier(thread: String, before: Int, query: String) throws -> ([EarlierPassage], Bool) {
        let hints = try Native.agent(["op": "topic", "query": query.prefixString(1500), "topics": [Object]()])
        let terms = hints["keywords"] as? [String] ?? []
        guard !terms.isEmpty, before > 0 else { return ([], false) }
        let raw = try request(["op": "earlier", "parent": thread, "before": before, "terms": terms])
        let ranked = try Native.agent([
            "op": "retrieve", "query": query.prefixString(1500), "memory_limit": 3,
            "memory_mode": "precise", "memories": raw.objects("records"),
        ])
        let anchors = try ranked.objects("records").map { try Encode.read(EarlierPassage.self, $0) }
            .sorted { $0.updated < $1.updated }
        return (anchors, raw.flag("limited"))
    }
}

enum HistoryNotes {
    static let checkpointID = "vey.context.checkpoint"
    static let passageID = "vey.context.earlier"
    static func clipped(_ value: String, bytes: Int) -> String {
        let data = value.utf8
        if data.count <= bytes { return value }
        var edge = data.index(data.startIndex, offsetBy: max(0, bytes - 3))
        while edge > data.startIndex && data[edge] & 0xc0 == 0x80 { edge = data.index(before: edge) }
        return String(decoding: data[..<edge], as: UTF8.self) + "…"
    }
    static func passages(_ history: ModelHistory, checkpoint: String, budget: Int) -> [Object] {
        guard history.truncated else { return [] }
        let cap = min(3000, max(380, budget / 5))
        var values = [Object]()
        let text = checkpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            values.append([
                "id": checkpointID, "pinned": true, "updated": 1,
                "text": "Earlier checkpoint for this chat. Later corrections supersede this summary.\n"
                    + clipped(text, bytes: cap),
            ])
        }
        if !history.anchors.isEmpty {
            let each = max(100, (cap - 96) / history.anchors.count)
            let list = history.anchors.enumerated().map { index, entry in
                "(\(index+1)) " + clipped(entry.text, bytes: each)
            }
            let message =
                "Earlier user excerpts from this chat, oldest first. Use only relevant facts. Recent corrections take precedence."
            values.append([
                "id": passageID, "pinned": true, "updated": 2,
                "text": message + "\n" + list.joined(separator: "\n"),
            ])
        }
        return values
    }
}

struct RecallWindow: Sendable {
    var items = [Recall]()
    var hasEligibleRecords = false
    var limited = false
}

typealias EvidenceValidation = @Sendable () async throws -> Void

/// In-memory provenance for records already quoted in the request or used by a worker.
/// Keep both revisions if a tool read a changed record during this turn.
struct RequestEvidence: Sendable {
    var memories = [Recall]()
    var documents = [Recall]()

    mutating func append(_ other: Self) {
        for item in other.memories where !memories.contains(item) { memories.append(item) }
        for item in other.documents where !documents.contains(item) { documents.append(item) }
    }

    func validation(in store: LocalStore, thread: String) -> EvidenceValidation? {
        guard !memories.isEmpty || !documents.isEmpty else { return nil }
        return { try await store.validateEvidence(self, in: thread) }
    }
}

extension LocalStore {
    fileprivate func validateEvidence(_ snapshot: RequestEvidence, in thread: String) throws {
        for (kind, items) in [("memory", snapshot.memories), ("document", snapshot.documents)] {
            for item in items {
                try Task.checkCancellation()
                guard InitialNote.valid(item.id), InitialNote.valid(thread) else {
                    throw VeyFault.native("memory_changed")
                }
                let page = try request(["op": "list", "kind": kind, "id": item.id, "limit": 1])
                guard let row = page.objects("records").first, row.string("id") == item.id,
                    try Encode.read(Recall.self, row.object("data")) == item
                else { throw VeyFault.native("memory_changed") }
            }
        }
        let now = Date()
        guard snapshot.memories.allSatisfy({ $0.available(in: thread, at: now) }),
            snapshot.documents.allSatisfy({ $0.available(in: thread, at: now) })
        else { throw VeyFault.native("memory_changed") }
    }

    /// A UI page must not decide which notes a later question can use.
    func matching(_ documents: Bool, query: String, thread: String, at time: Date = .now) throws -> RecallWindow {
        let hint = try Native.agent(["op": "topic", "query": query.prefixString(1500), "topics": [Object]()])
        let terms = hint["keywords"] as? [String] ?? []
        let packet = try request([
            "op": "recall", "kind": documents ? "document" : "memory", "parent": thread,
            "terms": terms, "reference_seconds": time.timeIntervalSinceReferenceDate,
        ])
        let rows = try packet.objects("records").map { try Encode.read(Recall.self, $0) }
            .filter { $0.available(in: thread, at: time) }
        return RecallWindow(
            items: rows, hasEligibleRecords: packet.integer("eligible") > 0,
            limited: packet.flag("limited"))
    }
}
