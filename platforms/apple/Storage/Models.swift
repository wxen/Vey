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
    var date: Date { Date(timeIntervalSince1970: Double(time) / 1000) }
    var promptText: String {
        if let attachmentExcerpt, !attachmentExcerpt.isEmpty {
            return text + "\n\n<attachment>\n" + attachmentExcerpt + "\n</attachment>"
        }
        return text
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
    var id: String
    var threadID: String
    var text: String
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
