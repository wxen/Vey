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

/// Only the local status line gets web milestones. No addresses, queries or source text.
enum WebProgress: Equatable, Sendable {
    case searching, opening(resultCount: Int?)
    case results(Int, shortened: Bool), page(shortened: Bool), unread

    func caption(style: String, visible: Bool) -> String {
        guard visible else { return L("Working on your request") }
        let brief = style == "native"
        func countLabel(_ count: Int) -> String {
            count == 1 ? L("1 web result") : String(format: L("%ld web results"), count)
        }
        switch self {
        case .searching: return L("Searching the web")
        case .opening(let count):
            guard let count else { return L("Opening a web page") }
            let action = L("Opening a search result")
            return brief ? action : countLabel(count) + " · " + action
        case .results(let count, let shortened):
            guard count > 0 else { return L("The search found no matches.") }
            if brief { return countLabel(count) }
            return countLabel(count) + " · " +
                (shortened ? L("Some search excerpts were shortened.") : L("Reviewing search results"))
        case .page(let shortened):
            if shortened { return L("Only part of the page was received.") }
            return brief ? L("Page text received") : L("Reviewing page text")
        case .unread: return L("No page text was returned.")
        }
    }
}

/// Exists only within one assistant batch. Data preserves the submitted UTF-8
/// spelling even if Swift would consider two strings canonically equivalent.
enum DeliveredWebKey: Hashable, Sendable {
    case search(service: String, query: Data)
    case page(service: String, reference: String?, url: Data)

    static let receipt = #"{"status":"already_returned","message":"Shared in this batch. No new data."}"#
}

/// Concurrent tool jobs exchange immutable values. Create the JSON
/// dictionary only on the receiving side when preparing the next request.
struct ToolDelivery: Sendable {
    let id: String
    let name: String
    let content: String
    let outcome: ToolOutcome
    let evidence: RequestEvidence
    let web: WebProgress?
    // Only the built-in reader can set this. Never infer provenance from the returned text.
    var localPageURL: String? = nil
    // This bit is set at dispatch, never by the provider or its result.
    var automaticPublicRead = false
    // Set only by the host at the execution boundary after validation.
    var enteredHandler = false
    // A negative answer to this proposal on this device, independent of
    // an unsupported name, provider refusal or OS permission failure.
    var approvalMissing = false
    // Set only when the local allowance rejects a verified search before dispatch.
    var blockedSearchAtLimit = false
    // Local metadata only. Never put the lookup key in messages or diagnostics.
    var deliveredWebKey: DeliveredWebKey? = nil
    // Only the local dispatch path can set this. A response body is never proof.
    var coalescedWeb = false

    var message: Object {
        ["role": "tool", "tool_call_id": id, "name": name, "content": content]
    }
}

/// A new tool round supersedes its predecessor. A streamed answer supersedes any caption.
struct ActivityReview: Sendable {
    let id = uuid()
    private let outcomes: [ToolOutcome]
    private let web: WebProgress?

    init(_ outcomes: [ToolOutcome], web: WebProgress? = nil) {
        self.outcomes = Array(outcomes.prefix(24))
        // Never describe a mixed batch by whichever tool happened to finish last.
        self.web = outcomes.count == 1 ? web : nil
    }

    func caption(style: String, visible: Bool) -> String {
        guard visible else { return L("Working on your request") }
        if let web { return web.caption(style: style, visible: visible) }
        let reading = L("Reading tool results")
        return style == "native" ? reading : summary + " " + reading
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

/// The per-turn details include tool continuations and research workers. Suppress a total
/// if even one contributing request omitted that field. A reported zero remains a zero.
struct TurnUsage: Sendable {
    private(set) var count = 0
    private var pairedReports = 0
    private(set) var input: Int? = 0
    private(set) var output: Int? = 0
    private(set) var cached: Int? = 0

    private(set) var writes: Int? = 0
    private(set) var ordinary: Int? = 0
    private(set) var write30m: Int? = 0
    private(set) var write12h: Int? = 0

    mutating func add(_ value: ReportedUsage) {
        add(input: value.input, output: value.output, cached: value.cached,
            writes: value.writes, ordinary: value.ordinary, write30m: value.write30m, write12h: value.write12h)
    }
    mutating func add(input: Int?, output: Int?, cached: Int?, writes: Int? = nil, ordinary: Int? = nil,
                      write30m: Int? = nil, write12h: Int? = nil) {
        func sum(_ current: Int?, _ part: Int?) -> Int? {
            guard let current, let part, part >= 0 else { return nil }
            let (total, overflow) = current.addingReportingOverflow(part)
            return overflow ? nil : total
        }
        count += 1
        if let input, let cached, cached >= 0, cached <= input { pairedReports += 1 }
        self.input = sum(self.input, input)
        self.output = sum(self.output, output)
        self.cached = sum(self.cached, cached)
        self.writes = sum(self.writes, writes)
        self.ordinary = sum(self.ordinary, ordinary)
        self.write30m = sum(self.write30m, write30m)
        self.write12h = sum(self.write12h, write12h)
    }

    var summary: String? {
        guard count > 0 else { return nil }
        let unknown = L("Not reported")
        let partial = pairedReports > 0 && pairedReports < count
        let coverage = L("Requests reporting both input and cache reads") + " \(pairedReports)/\(count)"
        if input == nil && output == nil && cached == nil {
            return L("Tokens") + " · " + unknown + (partial ? "\n" + coverage : "")
        }
        let up = input.map(String.init) ?? "—"
        let down = output.map(String.init) ?? "—"
        var read = cached.map(String.init) ?? unknown
        if pairedReports == count, let cached, let input, input > 0, cached <= input {
            let rate = 100 * Double(cached) / Double(input)
            let percent: String
            if cached == 0 { percent = "0" }
            else if cached == input { percent = "100" }
            else if rate < 0.1 { percent = "<0.1" }
            else if rate > 99.9 { percent = ">99.9" }
            else { percent = String(format: "%.1f", rate) }
            read += " (\(percent)%)"
        }
        var lines = ["↑ \(up)  ↓ \(down)  " + L("Cached") + " " + read]
        if partial {
            lines.append(coverage)
        } else if pairedReports == count, let cached, let input, input > 0, cached <= input {
            // Cache writes, when present, are part of this difference.
            lines.append(L("Input not read from cache") + " " + String(input - cached))
        }
        if let writes {
            var write = L("Cache writes") + " " + String(writes)
            if writes > 0, let write30m, let write12h {
                write += " · " + L("30 min writes") + " " + String(write30m)
                    + " · " + L("12 h writes") + " " + String(write12h)
            }
            lines.append(write)
        }
        if let ordinary { lines.append(L("Ordinary input") + " " + String(ordinary)) }
        return lines.joined(separator: "\n")
    }
}

extension ChatTiming {
    /// Milestones are cumulative. Connection time can include TLS. Do not sum these fields.
    var details: String {
        var marks = [L("Request milestones (ms)")]
        func mark(_ name: String, _ n: Int?) {
            if let n { marks.append(name + " \(n)") }
        }
        mark(L("Request ready"), requestReadyMS)
        if let last = attempts.last {
            mark(L("Resumed"), last.resumed.map { WireTiming.ms(began, $0) })
            mark(L("Response headers"), last.headers.map { WireTiming.ms(began, $0) })
            mark(L("First body bytes"), last.firstBody.map { WireTiming.ms(began, $0) })
        }
        mark(L("First event"), firstEventMS)
        mark(L("First text"), firstTextMS)
        mark(L("First completed tool call"), firstToolMS)
        mark(L("Total time"), elapsedMS)
        for (i, item) in attempts.enumerated() {
            marks.append(L("Transport intervals (ms)") + (attempts.count > 1 ? " #\(i + 1)" : ""))
            mark(L("Queue"), item.queuedMS)
            mark(L("Validation"), item.validationMS)
            if let t = item.transaction {
                marks.append(t.reused ? L("Reused connection") : L("New connection"))
                if t.proxied { marks.append(L("Proxy")) }
                mark("DNS", t.dnsMS)
                mark(L("Connection"), t.connectMS)
                mark("TLS", t.tlsMS)
                mark(L("Upload"), t.uploadMS)
                mark(L("Response wait"), t.waitMS)
            } else {
                marks.append(L("Connection") + " · " + L("Not reported"))
            }
        }
        return marks.joined(separator: " · ")
    }
}
