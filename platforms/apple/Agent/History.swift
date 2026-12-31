// SPDX-License-Identifier: MIT
import Foundation
import CryptoKit

struct ModelHistory: Sendable {
    var rows: [Message]
    var truncated = false
    var anchors: [EarlierPassage] = []
    var limited = false

    /// Bound temporary conversations as well. The newest turn is retained even
    /// when a single message exceeds the history read target.
    static func bounded(_ all: [Message], budget: Int) -> Self {
        let bytes = max(1_048_576, min(5_242_880, max(1024, min(1_048_576, budget)) * 5))
        var used = 0
        var start = all.count
        for item in all.suffix(12_288).reversed() {
            let cost = item.text.utf8.count + (item.attachmentExcerpt?.utf8.count ?? 0) + 128
            if start < all.count && used + cost > bytes { break }
            start -= 1
            used += cost
        }
        guard start > 0 else { return Self(rows: all) }
        return Self(rows: Array(all[start...]), truncated: true)
    }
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
        let safe = max(1024, min(budget, ContextSize.maximumInput))
        let extended = safe > 262_144
        // The UTF-8 payload and the model's token budget are separate ceilings.
        let bytes = extended ? min(5 * 1_048_576, safe * 5) : max(32_768, safe * 4)
        let page = try messageWindow(thread: thread, endingAt: endingAt, extended: extended, bytes: bytes)
        guard page.ok else { throw VeyFault.native(page.error ?? "bad_request") }
        guard let records = page.records, let more = page.more else { throw VeyFault.malformed }
        let rows = records.map(\.data)
        var result = ModelHistory(rows: rows, truncated: more)
        guard includeEarlier, result.truncated, let first = records.first, !query.isEmpty else { return result }
        let matches = try earlier(thread: thread, before: first.order, query: query)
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
    var suggestions = Set<String>()
    var limited = false
}

/// A written subject can fall outside the SDK's twelve sorted hints on a long question.
/// Corroborate the literal in document bodies, never in tags or titles alone.
private struct SharedSubject {
    let text: String
    let boundary: NSRegularExpression
    static let names = try? NSRegularExpression(
        pattern: #"[「『《“"]([\p{L}]{2,24}(?: [\p{L}]{2,20})?)[」』》”"]|(?<![ァ-ヺー])([ァ-ヺー]{3,24})(?![ァ-ヺー])|(?<![a-zA-Z0-9_-])([A-Z][a-z]{4,31})(?![a-zA-Z0-9_-])"#)

    // A shared section heading is weak evidence, including Markdown and CJK headings.
    static func heading(_ literal: String) -> NSRegularExpression? {
        try? NSRegularExpression(
            pattern: #"(?m)^[^\p{L}\p{N}\r\n]{0,16}\#(literal)\h*(?:[:：|｜–—-]|$)"#, options: .caseInsensitive)
    }

    static let dates: Set<String> = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return Set(calendar.weekdaySymbols + calendar.monthSymbols)
    }()

    func occurs(in body: String) -> Bool {
        boundary.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)) != nil
    }

    static func find(in query: String, terms: [String], rows: [Recall]) -> Self? {
        guard let names, terms.count == 12, (2..<8).contains(rows.count) else { return nil }
        let bodies = Set(rows.map { $0.text.prefixString(4096) })
        guard bodies.count >= 2 else { return nil }
        // Formatting, revision numbers and appended export text are weak corroboration.
        let wording = bodies.map { $0.lowercased().filter(\.isLetter) }
        guard let longest = wording.max(by: { $0.utf8.count < $1.utf8.count }),
            wording.contains(where: { !longest.contains($0) }) else { return nil }
        let range = NSRange(query.startIndex..., in: query)
        for match in names.matches(in: query, range: range).prefix(8) {
            guard let group = (1...3).first(where: { match.range(at: $0).location != NSNotFound }),
                let span = Range(match.range(at: group), in: query)
            else { continue }
            let name = String(query[span]), folded = query[span].lowercased()
            guard name.utf8.count <= 96, !dates.contains(name),
                !terms.contains(where: { $0.utf8.count >= 2 && folded.contains($0) }) else { continue }
            let literal = NSRegularExpression.escapedPattern(for: name)
            let kana = group == 2 || name.range(of: #"^[ァ-ヺー]+$"#, options: .regularExpression) != nil
            let chars = kana ? "ァ-ヺー" : #"\p{Latin}\p{M}0-9_-"#
            guard let boundary = try? NSRegularExpression(
                pattern: "(?<![\(chars)])\(literal)(?![\(chars)])", options: .caseInsensitive)
            else { continue }
            let hint = Self(text: name, boundary: boundary)
            guard bodies.allSatisfy({ hint.occurs(in: $0) }), let label = heading(literal),
                bodies.contains(where: { label.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) == nil })
            else { continue }
            return hint
        }
        return nil
    }
}

/// Created only by the current attachment review. Never part of a saved
/// prompt, automatic memory input or reusable permission.
struct ReplyCorrection: Sendable {
    let reply: String
    let reference: InitialNote
    let note: Recall
    let service: Service
}

typealias EvidenceValidation = @Sendable () async throws -> Void

/// In-memory provenance for records already quoted in the request or used by a worker.
/// Keep both revisions if a tool read a changed record during this turn.
struct RequestEvidence: Sendable {
    var correction: ReplyCorrection?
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
    // A prior receipt may name the original or the local correction.
    // Only the unmodified pair can be offered for one reply.
    func correction(for reference: InitialNote, in thread: String) throws -> Recall? {
        guard InitialNote.valid(reference.id), InitialNote.valid(thread) else { return nil }
        let choices = try noteChoices(in: thread)
        guard let link = choices.originals.first(where: { $0.key == reference.id || $0.value == reference.id }),
              let note = try referencedNote(link.key, in: thread),
              let pair = try reviewOriginal(for: note, originalID: link.value, in: thread), pair.restore,
              reference.updated == (note.id == reference.id ? note.updated : pair.original.updated)
        else { return nil }
        return note
    }

    fileprivate func validateEvidence(_ snapshot: RequestEvidence, in thread: String) throws {
        if let chosen = snapshot.correction {
            guard snapshot.memories.contains(chosen.note),
                  try correction(for: chosen.reference, in: thread) == chosen.note
            else { throw VeyFault.native("memory_changed") }
        }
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
        // Check the device's latest chat choices after the payload reads.
        // This also covers tool results retained for a continuation or retry.
        if !snapshot.memories.isEmpty {
            let ignored = try ignoredNotes(in: thread)
            guard ignored.isDisjoint(with: snapshot.memories.lazy.map(\.id)) else {
                throw VeyFault.native("memory_changed")
            }
        }
        let now = Date()
        guard snapshot.memories.allSatisfy({ $0.available(in: thread, at: now) }),
            snapshot.documents.allSatisfy({ $0.available(in: thread, at: now) })
        else { throw VeyFault.native("memory_changed") }
    }

    /// A UI page must not decide which notes a later question can use.
    func matching(
        _ documents: Bool, query: String, thread: String, at time: Date = .now, offerRelated: Bool = false
    ) throws -> RecallWindow {
        let question = query.prefixString(1500)
        let hint = try Native.agent(["op": "topic", "query": question, "topics": [Object]()])
        let terms = hint["keywords"] as? [String] ?? []
        var requestData: Object = [
            "op": "recall", "kind": documents ? "document" : "memory", "parent": thread,
            "terms": terms, "reference_seconds": time.timeIntervalSinceReferenceDate,
        ]
        func available(_ packet: Object) throws -> [Recall] {
            try packet.objects("records").map { try Encode.read(Recall.self, $0) }
                .filter { $0.available(in: thread, at: time) }
        }
        let packet = try request(requestData)
        var result = RecallWindow(items: try available(packet), hasEligibleRecords: packet.integer("eligible") > 0,
                                  limited: packet.flag("limited"))
        let rows = result.items
        if offerRelated, documents, !result.limited, packet.integer("eligible") > rows.count,
            let name = SharedSubject.find(in: question, terms: terms, rows: rows)
        {
            // Keep the initial order, hard IDs and the original combined record budget.
            requestData["terms"] = terms + [name.text]
            let widened = try request(requestData)
            result.limited = widened.flag("limited")
            // A subject that overflows the eight research passages may be shared boilerplate.
            if !result.limited, widened.objects("records").count <= 8 {
                let pool = try available(widened)
                let existing = Set(rows.map(\.id))
                if rows.allSatisfy({ pool.contains($0) }) {
                    let extra = pool.filter { !existing.contains($0.id) && name.occurs(in: $0.text) }
                    result.suggestions = Set(extra.map(\.id))
                    result.items += extra
                }
            }
        }
        return result
    }
}

/// Ephemeral revision binding for a hand-picked library. Do not serialize it with the chat,
/// route approvals, exports or device state. A timestamp alone does not identify an edit.
struct ResearchDocument: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    private let revision: Data

    init(_ record: Recall) throws {
        guard InitialNote.valid(record.id) else { throw VeyFault.malformed }
        id = record.id
        let clean = record.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        title = clean.isEmpty ? L("Untitled") : clean.prefixString(256)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        revision = Data(SHA256.hash(data: try encoder.encode(record)))
    }
}

struct ResearchCandidate: Identifiable, Sendable {
    let document: ResearchDocument
    let preview: String
    let related: Bool
    let pinned: Bool
    var id: String { document.id }
}

struct ResearchMatches: Sendable {
    var candidates = [ResearchCandidate]()
    var limited = false
}

extension LocalStore {
    /// Expanded retrieval is confined to a user-opened local chooser. It is never
    /// used by the automatic chat path, the document tool or a research dispatch.
    func researchMatches(query: String, thread: String) throws -> ResearchMatches {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, InitialNote.valid(thread) else { throw VeyFault.config }
        let window = try matching(true, query: text, thread: thread, offerRelated: true)
        var result = ResearchMatches(limited: window.limited)
        for row in window.items where row.available(in: thread) {
            try Task.checkCancellation()
            guard let snippet = try Research.passages([row], question: text, attachedID: nil, scope: thread).first
            else { continue }
            result.candidates.append(ResearchCandidate(
                document: try ResearchDocument(row), preview: snippet.1, related: window.suggestions.contains(row.id),
                pinned: row.pinned))
        }
        return result
    }

    func reviewDocuments(
        _ selected: [ResearchDocument], thread: String, draft: String, attachment: String?,
        plan: ResearchPlan, budget: Int
    ) throws {
        let chosen = try selectedDocuments(selected, thread: thread)
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let question = trimmed.isEmpty ? L("Describe the attached file.") : trimmed
        var files = [Recall]()
        if let attachment, !attachment.isEmpty { files.append(Recall(text: attachment)) }
        _ = try Research.localInputs(
            documents: files + chosen.items, question: question, attachedID: files.first?.id, scope: thread,
            attachmentCount: files.count, selected: selected, jobs: plan.jobs(question: question), budget: budget)
    }

    /// A stale selection must never revert to automatic retrieval. Read only the
    /// chosen records and require the complete version displayed in the chooser.
    func selectedDocuments(_ selected: [ResearchDocument], thread: String) throws -> RecallWindow {
        guard InitialNote.valid(thread), (1...8).contains(selected.count),
            selected.count == Set(selected.map(\.id)).count
        else { throw VeyFault.config }
        var items = [Recall]()
        for ref in selected {
            try Task.checkCancellation()
            let page = try request(["op": "list", "kind": "document", "id": ref.id, "limit": 1])
            guard let row = page.objects("records").first, row.string("id") == ref.id,
                let value = try? Encode.read(Recall.self, row.object("data")),
                value.available(in: thread), try ResearchDocument(value) == ref
            else { throw VeyFault.native("memory_changed") }
            items.append(value)
        }
        return RecallWindow(items: items, hasEligibleRecords: !items.isEmpty)
    }
}
