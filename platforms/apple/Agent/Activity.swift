// SPDX-License-Identifier: MIT
import Foundation

/// Only these public outcomes can be sent to a separate description service.
/// Model content, file names, raw tool results and names from remote catalogs never enter the report.
enum ToolOutcome: Equatable, Sendable {
    case completed, matches(Int), empty, declined, unavailable, duplicate

    static func found(_ count: Int) -> Self { count > 0 ? .matches(count) : .empty }

    var summary: String {
        switch self {
        case .completed: L("The tool returned a result.")
        case .matches(let count): L("Matches found") + " · \(count)"
        case .empty: L("The search found no matches.")
        case .declined: L("The tool was not allowed to run.")
        case .unavailable: L("The tool did not return a usable result.")
        case .duplicate: L("This call had already been handled.")
        }
    }

    var failed: Bool { self == .declined || self == .unavailable || self == .duplicate }
}

/// Concurrent tool jobs exchange immutable values. Create the JSON
/// dictionary only on the receiving side when preparing the next request.
struct ToolDelivery: Sendable {
    let id: String
    let name: String
    let content: String
    let outcome: ToolOutcome
    let evidence: RequestEvidence

    var message: Object {
        ["role": "tool", "tool_call_id": id, "name": name, "content": content]
    }
}

/// A new tool round supersedes its predecessor. A streamed answer supersedes any caption.
struct ActivityReview: Sendable {
    let id = uuid()
    private let outcomes: [ToolOutcome]

    init(_ outcomes: [ToolOutcome]) {
        self.outcomes = Array(outcomes.prefix(24))
    }

    var summary: String {
        if let only = outcomes.first, outcomes.count == 1 { return only.summary }
        let used = outcomes.filter { !$0.failed && $0 != .empty }.count
        return L("Tools with results") + " · \(used)/\(outcomes.count)"
    }

    func request(locale: String) throws -> Object {
        let results = [
            [
                "type": outcomes.allSatisfy(\.failed) ? "error" : "result",
                "label": L("Tool activity"), "summary": summary,
            ],
            ["type": "start", "label": L("Reading tool results")],
        ]
        return try Native.agent(["op": "progress", "events": results, "locale": locale])
    }

    /// Do not start a second request when the main response arrives quickly. This task is
    /// never awaited by the main model and remains cancellable during an in-flight transfer.
    func describeWhenNeeded(
        delay: Duration = .milliseconds(600),
        _ describe: @escaping @Sendable (ActivityReview) async throws -> String,
        events: @escaping EventSink
    ) -> Task<Void, Never> {
        Task(priority: .utility) {
            do {
                try await Task.sleep(for: delay)
                try Task.checkCancellation()
                let text = try await describe(self)
                try Task.checkCancellation()
                let caption = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !caption.isEmpty, caption.count <= 300 else { return }
                await events(.caption(id, caption))
            } catch {
                // The local progress caption remains visible when the optional service fails.
            }
        }
    }
}

struct ActivityCursor: Sendable {
    private var active: String?
    mutating func begin(_ review: ActivityReview) { active = review.id }
    mutating func clear() { active = nil }
    func accepts(_ id: String) -> Bool { active == id }
}
