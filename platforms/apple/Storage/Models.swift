import Foundation

enum ClockStamp {
    static var now: Int { Int(Date().timeIntervalSince1970 * 1000) }
}
func uuid() -> String { UUID().uuidString.lowercased() }

struct Conversation: Identifiable, Codable, Hashable, Sendable {
    var id = uuid()
    var title: String
    var updated = ClockStamp.now
    var pinned = false
    var archived = false
    var privateMode = false
    var parentThread: String?
    var rootMessage: String?
    var instructions = ""
    var modelID: String?
    var reviewNextModel: Bool?
    /// Local routing metadata. Nearby and portable formats project chat text only.
    var chatRecipientRevision: String?
    /// Sticky after the first local turn, including branches and app restarts.
    var deviceOnly: Bool?
    var tags: [String] = []
    var checkpoint = ""
    var folder = ""
}
struct Message: Codable, Identifiable, Equatable, Sendable {
    var id = uuid()
    var role: String
    var text: String
    var time = ClockStamp.now
    var sender: String?
    var filename: String?
    var contentType: String?
    var reference: String?
    var attachmentExcerpt: String?
    var notes: [String] = []
    var complete = true
    var usage: String?
    var imageLocal: String?
    var starred = false
    // Local references only. Previous builds omit this optional field.
    var initialNotes: [InitialNote]?
    // Local-only provenance. A transferred passage is visible chat history,
    // but cannot act as a fresh typed instruction for the following message.
    var importedHistory: Bool?
    // Written only from this device's completed, bound delivery receipt.
    // No failure code, destination, search terms or remote evidence is stored here.
    var searchWithoutPage: Bool?
    var showsPageNotice: Bool {
        searchWithoutPage == true && role == "assistant" && complete && !text.isEmpty &&
            importedHistory != true && imageLocal == nil && reference == nil && contentType == nil &&
            filename == nil && attachmentExcerpt == nil && initialNotes?.isEmpty != false
    }
    var date: Date { Date(timeIntervalSince1970: Double(time) / 1000) }
    var portableCopy: Message {
        var result = self
        result.initialNotes = nil
        result.importedHistory = nil
        result.searchWithoutPage = nil
        return result
    }
    var promptText: String {
        if let attachmentExcerpt, !attachmentExcerpt.isEmpty {
            return text + "\n\n<attachment>\n" + attachmentExcerpt + "\n</attachment>"
        }
        return text
    }
}

/// The initial request records the identity and revision of a note, never its contents.
/// No attempt is made to infer which context the assistant relied on.
struct InitialNote: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let updated: Int
    static func valid(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 128 && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                || $0 == 45 || $0 == 46 || $0 == 95
        }
    }
    static func selection(
        _ ids: [String], from candidates: [Recall], thread: String, privateMode: Bool
    ) -> [Self] {
        guard !privateMode, !thread.isEmpty else { return [] }
        var seen = Set<String>()
        return ids.prefix(64).compactMap { key in
            guard valid(key), seen.insert(key).inserted,
                let item = candidates.first(where: { $0.id == key }),
                item.enabled, item.scope.isEmpty || item.scope == thread
            else { return nil }
            return Self(id: key, updated: item.updated)
        }
    }
}
/// One explicit edit, owned by the open form. A reopened note has no undo
/// token. Renaming a note cannot silently rewrite or resend its body.
struct NoteTitleDraft {
    private(set) var inserted: String?

    static func prefix(title: String, text: String) -> String? {
        guard !title.isEmpty, !text.isEmpty, text.utf8.count <= 8192,
              !title.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control || $0 == "\u{2028}" || $0 == "\u{2029}"
              }) else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 1024,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let first = text.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespacesAndNewlines)
        let heading = "[" + name + "]"
        guard first != name, first != heading, text.utf8.count + heading.utf8.count + 1 <= 8192
        else { return nil }
        return heading + "\n"
    }

    func canUndo(_ text: String) -> Bool {
        guard let inserted else { return false }
        return text.utf8.starts(with: inserted.utf8)
    }
    mutating func observe(_ text: String) {
        if inserted != nil && !canUndo(text) { inserted = nil }
    }
    mutating func edit(title: String, text: String) -> String? {
        if let previous = inserted {
            defer { inserted = nil }
            guard canUndo(text) else { return nil }
            return String(decoding: text.utf8.dropFirst(previous.utf8.count), as: UTF8.self)
        }
        guard let header = Self.prefix(title: title, text: text) else { return nil }
        inserted = header
        return header + text
    }
}

struct Recall: Codable, Identifiable, Equatable, Sendable {
    var id = uuid()
    var title: String = ""
    var text: String
    var updated = ClockStamp.now
    var pinned = false
    var enabled = true
    var tags = [String]()
    var source: String?
    var scope = ""
    var expiresAt: Date?
    func available(in threadID: String, at time: Date = .now) -> Bool {
        guard enabled, scope.isEmpty || scope == threadID else { return false }
        return expiresAt.map { $0 > time } ?? true
    }
}
struct SavedTask: Identifiable, Codable, Equatable, Sendable {
    var id = uuid()
    var text: String
    var date: Date
    var repeatDaily = false
    var done = false
}
struct Timeline: Sendable {
    var page: [Message]
    var more: Bool
}
struct HistoryHit: Identifiable, Sendable {
    let id, threadID, title, prefix, match, suffix: String
    var text: String { prefix + match + suffix }
}
/// A transient preview, never conversation history or a model input.
struct HistoryInspection: Hashable, Sendable {
    struct Row: Identifiable, Hashable, Sendable {
        let id, role, prefix, match, suffix: String
        let time: Int
        let complete, notice: Bool
    }
    let id, threadID, title: String
    let rows: [Row]
}
struct HistoryCursor: Equatable, Sendable {
    let id: String
    let order: Int
}
struct HistoryPage: Sendable {
    let hits: [HistoryHit]
    let next: HistoryCursor?
}

struct Stored: Codable, Sendable {
    let kind: String
    let id: String
    var parent: String
    var stamp: Int
    var origin: String
    var order: Int
    var deleted: Bool
    var data: Data
}
