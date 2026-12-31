// SPDX-License-Identifier: MIT
struct InitialNote: Equatable, Sendable, Codable {
    let id: String
    let updated: Int
}

func L(_ key: String) -> String { key }

@MainActor final class History {
    struct Read {
        let thread: String
        let result: CheckedContinuation<[Message], Error>
    }
    var pending = [Read]()
    var finished = 0
    // Intentionally return after cancellation and in any order.
    func transcript(_ id: String) async throws -> [Message] {
        defer { finished += 1 }
        return try await withCheckedThrowingContinuation { pending.append(Read(thread: id, result: $0)) }
    }
}

@MainActor @Observable final class Session {
    enum Panel { case export, library }
    var panel: Panel? = .export
    struct Preferences { var language = "en" }
    let store = History()
    var prefs = Preferences()
    var current = Conversation(title: "First")
    var composerEpoch = uuid()
    var messages = [Message]()
    var navigationPending = false
    var failures = 0
    var showing = true
    func fail(_ error: Error) { failures += 1 }
}

@MainActor enum Platform {
    static var copied = [String]()
    static func copy(_ value: String) { copied.append(value) }
}

// Inject observable state into the real page without exposing test hooks in the app.
extension ExportPage {
    init(observing preview: ExportPreview) { _preview = State(initialValue: preview) }
}
