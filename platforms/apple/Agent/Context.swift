// SPDX-License-Identifier: MIT
import Foundation

/// All accounting is per user turn. A limit permits work, it never asks a
/// model to keep generating after the answer is complete.
struct SustainedTurn: Sendable {
    let provider: String
    let model: String
    let standard: Bool
    let window: Int
    let normal: Int
    let fixed: Int
    let limit: Int
    let minutes: Int
    let rounds: Int
    let requested: String
    var start = ContinuousClock.now
    private(set) var requests = 0
    private(set) var resumes = 0
    private(set) var spent = 0
    private(set) var calls = 0
    private(set) var batches = 0
    private(set) var known = true

    init?(_ prefs: Preferences?, service: Service, ordinary: Int, override: Int) {
        guard let prefs, prefs.longTokenLimit > 0, service.kind == .chat, !service.isLocalChat else { return nil }
        provider = service.provider
        model = service.model
        switch service.provider {
        case "anthropic": standard = ["https://api.anthropic.com", "https://api.anthropic.com/v1"].contains(service.baseURL)
        case "openai", "openai-responses": standard = service.baseURL == "https://api.openai.com/v1"
        case "deepseek": standard = Service.isDeepSeekRoot(service.baseURL)
        default: standard = false
        }
        window = service.totalWindow
        normal = ordinary
        fixed = override
        limit = prefs.longTokenLimit
        minutes = prefs.longMinuteLimit
        rounds = prefs.longRoundLimit
        requested = prefs.effort
    }

    struct Step: Sendable {
        let output: Int
        let effort: String
        let timeLeft: Double
        let allowTools: Bool
        let callLimit: Int
    }

    func next(resuming: Bool, now: ContinuousClock.Instant = .now) throws -> Step {
        guard known else { throw VeyFault.native("sustained_usage") }
        let elapsed = start.duration(to: now).components
        let milliseconds = max(0, Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000))
        let plan = try Native.agent([
            "op": "turn_budget", "total": limit, "minutes": minutes, "rounds": rounds,
            "provider": provider, "model": model, "standard": standard, "window": window,
            "normal_output": normal, "custom_output": fixed, "effort": requested, "spent": spent,
            "elapsed_ms": milliseconds, "requests": requests, "batches": batches, "resumes": resumes,
            "resuming": resuming, "calls": calls,
        ])
        guard plan.string("action") == "request" else {
            switch plan.string("reason") {
            case "time_limit": throw VeyFault.native("sustained_timeout")
            case "resume_limit": throw VeyFault.native("sustained_resume_limit")
            default: throw VeyFault.native("sustained_budget")
            }
        }
        let output = plan.integer("max_tokens")
        guard output > 0, output <= limit - spent, plan.integer("remaining_ms") > 0,
              !plan.string("effort").isEmpty, plan.integer("call_limit") > 0 else { throw VeyFault.malformed }
        return Step(output: output, effort: plan.string("effort"),
                    timeLeft: Double(plan.integer("remaining_ms")) / 1000,
                    allowTools: plan.flag("allow_tools"), callLimit: plan.integer("call_limit"))
    }

    func requireFollowUp(now: ContinuousClock.Instant = .now) throws {
        let step = try next(resuming: false, now: now)
        guard step.timeLeft >= 1 else { throw VeyFault.native("sustained_timeout") }
    }

    mutating func reserve(calls pending: Int) throws {
        guard pending > 0, pending <= 128 - calls else { throw VeyFault.native("limit") }
        calls += pending
        batches += 1
    }

    mutating func record(output: Int?, resumed: Bool) {
        requests += 1
        if resumed { resumes += 1 }
        guard let output, output > 0 else { known = false; return }
        // One provider request can include more than one server sampling step.
        spent += min(output, limit - spent)
    }
}


/// The window belongs to the service. The user's input budget applies to this
/// client. The wire output cap is computed separately and never exceeds a small
/// window's spare room unless the user supplied an explicit override.
struct ModelCapacity: Sendable {
    let service: Service
    let maximumOutput: Int
    let reserved: Int
    let sustained: SustainedTurn?

    private static func customOutput(_ params: Object) -> Int {
        let controlled = ["max_tokens", "max_completion_tokens", "max_output_tokens"].compactMap { key in
            params[key] as? Int
        } + [params.object("generationConfig").integer("maxOutputTokens")]
        return controlled.max() ?? 0
    }

    // Avoid discovery and its network work if the binding output cap
    // cannot leave room for any tool result in this turn.
    static func canStartTools(_ service: Service, preferences: Preferences) throws -> Bool {
        guard preferences.longTokenLimit > 0, !service.isLocalChat, !service.extra.isEmpty else { return true }
        let fixed = customOutput(try Native.object(Data(service.extra.utf8)))
        guard fixed > 0, let turn = SustainedTurn(preferences, service: service, ordinary: 8192, override: fixed)
        else { return true }
        return try turn.next(resuming: false).allowTools
    }

    init(_ service: Service, depth: String, schemas: [Object] = [], preferences: Preferences? = nil) throws {
        self.service = service
        let window = service.totalWindow
        let normal = service.ordinaryOutputLimit(at: depth)
        let extend = !service.isLocalChat && (preferences?.longTokenLimit ?? 0) > 0
        guard window > 0 || extend else {
            maximumOutput = normal
            reserved = normal
            sustained = nil
            return
        }
        let params: Object = service.extra.isEmpty ? [:] : try Native.object(Data(service.extra.utf8))
        let profile = SustainedTurn(preferences, service: service, ordinary: normal, override: Self.customOutput(params))
        let first = try profile?.next(resuming: false)
        maximumOutput = first?.output ?? normal
        sustained = profile
        var input: Object = [
            "op": "request", "provider": service.provider, "baseURL": service.baseURL, "model": service.model,
            "messages": [["role": "user", "content": "Preview"]], "apiKey": "", "params": params,
            "maxTokens": maximumOutput, "effort": first?.effort ?? depth, "stream": service.stream, "allowLocalHTTP": true,
        ]
        if service.useTools && !schemas.isEmpty { input["tools"] = schemas }
        let packet = try Native.provider(input)
        if let issue = packet["compatibilityIssue"] as? String { throw VeyFault.native(issue) }
        let body = packet.object("body")
        let fields = [body.integer("max_tokens"), body.integer("max_completion_tokens"),
                      body.integer("max_output_tokens"), body.object("generationConfig").integer("maxOutputTokens")]
        let largest = fields.max() ?? 0
        // A custom Chat gateway can receive two aliases. Reserve for the larger one.
        if let first, largest > first.output { throw VeyFault.native("sustained_budget") }
        reserved = largest > 0 ? largest : maximumOutput
    }

    var settings: Object { ["id": service.id, "window": service.totalWindow, "reserve": reserved] }
    func available(_ input: Int) -> Int {
        let total = service.totalWindow
        return total == 0 ? input : min(input, max(0, total - reserved))
    }
}

/// Only the configuration and the locally estimated size travel across the
/// routing decision. No automatic recipient change is allowed mid-tool loop.
struct ContextPlan: Sendable {
    let current: ModelCapacity
    let chosen: ModelCapacity
    let estimate: Int
    let input: Int
    let overhead: Int
    let triggeredByServer: Bool

    var switched: Bool { current.service.id != chosen.service.id }

    static func toolAllowance(_ tools: [Object]) throws -> Int {
        guard !tools.isEmpty else { return 0 }
        // Include a conservative allowance for schema wrappers. Actual tokenization varies.
        return try Native.json(tools).utf8.count / 2 + 16 * tools.count
    }

    static func alternatives(
        _ routes: [Service], primary: ModelCapacity, depth: String, preferences: Preferences,
        turn: UserTurn, schemas: [Object]
    ) -> [ModelCapacity] {
        let first = primary.service
        guard preferences.canRouteLonger, first.totalWindow > 0,
            !turn.research, turn.image == nil, turn.conversation.deviceOnly != true, !first.isLocalChat
        else { return [] }
        var seen = Set([first.id])
        return routes.dropFirst().prefix(255).compactMap { candidate in
            guard candidate.kind == .chat, candidate.enabled, !candidate.isLocalChat,
                candidate.longerCandidate != false, seen.insert(candidate.id).inserted,
                candidate.totalWindow > first.totalWindow,
                candidate.baseURL != first.baseURL || candidate.model != first.model,
                !preferences.enabledTools || candidate.useTools == first.useTools,
                let validated = try? candidate.validated(),
                (try? preferences.checkBinding(validated)) != nil,
                candidate.proxyID == nil || preferences.proxies.contains(where: { $0.id == candidate.proxyID })
            else { return nil }
            return try? ModelCapacity(validated, depth: depth, schemas: schemas, preferences: preferences)
        }
    }

    static func decide(
        preferences: Preferences, routes: [Service], turn: UserTurn, messages: [Object],
        instructions: String, schemas: [Object], availableTools: [String] = [], memories: [Object],
        wholeTurnIndices: [Int] = [], allow: Permission
    ) async throws -> ContextPlan? {
        guard let first = routes.first else { throw VeyFault.noProvider }
        let depth = try Native.agent([
            "op": "depth", "query": messages.last?.string("content") ?? turn.query, "depth": preferences.effort, "research": turn.runsAnalyses,
        ]).string("depth")
        let current = try ModelCapacity(first, depth: depth, schemas: schemas, preferences: preferences)
        let budget = preferences.boundedInput
        let overhead = try toolAllowance(schemas)
        var selected = current
        var estimate = 0
        let ceiling = current.available(budget)
        if ceiling < budget && preferences.canRouteLonger {
            let options = [current] + alternatives(routes, primary: current, depth: depth, preferences: preferences, turn: turn, schemas: schemas)
            if options.count > 1 {
                var query: Object = [
                    "op": "context_route", "budget": budget, "messages": messages,
                    "depth": depth, "instructions": instructions, "research": turn.runsAnalyses,
                    "available_tools": availableTools, "stable_prefix": true,
                    "instruction_profile": first.instructionProfile, "link_sources": !turn.research,
                    "description": preferences.description, "tools": !schemas.isEmpty,
                    "overhead": overhead, "route_longer": true, "routes": options.map(\.settings),
                ]
                if !memories.isEmpty && !turn.conversation.privateMode {
                    // Ask the same allocator which notes would actually be included at
                    // the user ceiling. Never charge the entire notebook to this turn.
                    var projection = query
                    projection["op"] = "prepare"
                    projection["budget"] = max(128, budget - overhead)
                    projection["scope"] = turn.conversation.id
                    projection["memories"] = memories
                    if !wholeTurnIndices.isEmpty { projection["whole_turn_indices"] = wholeTurnIndices }
                    let selectedInput = try Native.agent(projection)
                    query.removeValue(forKey: "messages")
                    query["estimated"] = selectedInput.integer("omitted_messages") == 0
                        ? selectedInput.integer("estimated_tokens") : max(0, budget - overhead)
                }
                let decision = try Native.agent(query)
                let index = decision.integer("index")
                guard options.indices.contains(index), decision.string("id") == options[index].service.id else {
                    throw VeyFault.malformed
                }
                selected = options[index]
                estimate = decision.integer("estimated")
            }
        }
        let input = selected.available(budget) - overhead
        guard input >= 128 else { throw VeyFault.native("context_reserve") }
        let plan = ContextPlan(current: current, chosen: selected, estimate: estimate, input: input,
                               overhead: overhead, triggeredByServer: false)
        if plan.switched {
            try await plan.confirm(preferences, noteSearch: availableTools.contains("memory_search"), allow: allow)
        }
        return plan
    }

    static func afterLimit(
        preferences: Preferences, routes: [Service], turn: UserTurn, depth: String,
        used: Int, overhead: Int, schemas: [Object], noteSearch: Bool, allow: Permission
    ) async throws -> ContextPlan? {
        guard let first = routes.first, preferences.canRouteLonger, first.totalWindow > 0 else { return nil }
        let current = try ModelCapacity(first, depth: depth, schemas: schemas, preferences: preferences)
        let options = alternatives(routes, primary: current, depth: depth, preferences: preferences, turn: turn, schemas: schemas)
        let budget = preferences.boundedInput
        guard let next = options.first(where: { $0.available(budget) >= used + overhead }) else { return nil }
        let plan = ContextPlan(current: current, chosen: next, estimate: used + overhead,
                               input: next.available(budget) - overhead, overhead: overhead, triggeredByServer: true)
        try await plan.confirm(preferences, noteSearch: noteSearch, allow: allow)
        return plan
    }

    private func confirm(_ prefs: Preferences, noteSearch: Bool, allow: Permission) async throws {
        try Task.checkCancellation()
        let item = chosen.service
        let url = URL(string: item.baseURL)
        let host = (url?.host ?? L("Unavailable")) + (url?.port.map { ":" + String($0) } ?? "")
        let profile = prefs.proxies.first { $0.id == item.proxyID }
        guard item.proxyID == nil || profile != nil else { throw NetworkFault.invalidProxy }
        var destination = [item.title]
        if item.model != item.title { destination.append(item.model) }
        destination += [host, profile?.name ?? L("Direct")]
        if profile != nil && item.directOnProxyAuth { destination.append(L("Direct requests can disclose your source IP.")) }
        var fields = [
            triggeredByServer ? L("The current provider rejected the input length. No output or tool call has started.")
                : L("This history would be shortened on the selected model."),
            current.service.title + " · " + current.service.model,
            L("Current window") + " · " + current.service.totalWindow.formatted(),
            L("Estimated input") + " · " + estimate.formatted(),
            L("New window") + " · " + item.totalWindow.formatted(),
            L("Reserved output") + " · " + chosen.reserved.formatted(),
            L("Input budget for this turn") + " · " + input.formatted(),
            L("This service can receive your message, conversation history, enabled notes and tool results. A longer request may cost more. The default model stays the same."),
        ]
        if noteSearch { fields.append(Decision.noteSearchDisclosure) }
        try Task.checkCancellation()
        let approved = await allow(Decision(name: L("Long context"), destination: destination.joined(separator: " · "),
                                            preview: fields.joined(separator: "\n"), capacityChange: true))
        try Task.checkCancellation()
        guard approved else { throw CancellationError() }
    }
}

/// A pending assistant response and its ordered results form an indivisible
/// provider exchange. Only the new batch can be reduced, using its local provenance.
/// The caller has already charged previous messages, schemas and wire-only data.
struct FollowUpBatch {
    // Both searches execute and produce independent outcomes. This local
    // evidence is discarded with this assistant batch.
    private struct NotePair {
        static let receipt = "Same saved note as the preceding result in this pair. Count one source."
        let scope: String
        private var first: Recall?
        private(set) var repeated = false

        init?(_ pending: [Object], bench: ToolBench) {
            guard pending.count == 2, !bench.privateMode, !bench.researchTurn, !bench.externalContext,
                  bench.cacheableChat, !bench.alternateAccount, bench.prefs.useMemory, !bench.prefs.confirmEveryTime,
                  bench.evidence.documents.isEmpty,
                  bench.bindings.object("memory_search")["source"] as? String == "",
                  pending[0].string("id") != pending[1].string("id"),
                  pending.allSatisfy({ call in
                      let args = call.object("arguments")
                      return call.string("name") == "memory_search" && bench.canBegin(call)
                          && !call.string("id").isEmpty && args.count == 1
                          && (1...2048).contains(args.string("query").utf8.count)
                  }) else { return nil }
            scope = bench.scope
        }

        mutating func record(_ result: ToolDelivery, at offset: Int) {
            guard result.name == "memory_search", result.enteredHandler, !result.approvalMissing,
                  result.outcome == .matches(1), result.evidence.documents.isEmpty,
                  result.evidence.memories.count == 1, let item = result.evidence.memories.first,
                  item.available(in: scope), (128...8192).contains(item.text.utf8.count),
                  result.content.utf8.elementsEqual(item.text.utf8) else { return }
            if offset == 0 { first = item }
            else if let first, first == item, first.text.utf8.elementsEqual(item.text.utf8) { repeated = true }
        }
    }
    private var notePair: NotePair?

    /// A batch of local reads of the same explicitly attached text. Keep
    /// this out of remote, mixed and saved-library batches, even when an
    /// external method has the same name as the built-in lookup.
    private struct Attachment {
        let file: Recall
        let queries: [String]

        init?(_ id: String?, pending: [Object], bench: ToolBench) {
            guard let id, !id.isEmpty, !bench.privateMode, !bench.researchTurn, !bench.prefs.useDocuments,
                  bench.attachmentCount == 1, bench.documents.count == 1,
                  let source = bench.documents.first, source.id == id,
                  source.text.utf8.count <= 48 * 1024, source.title.utf8.count <= 1024,
                  pending.count <= 24, pending.allSatisfy({ call in
                      let args = call.object("arguments")
                      return call.string("name") == "document_find" && bench.canBegin(call)
                          && args.count == 1 && (1...1024).contains(args.string("query").utf8.count)
                  }) else { return nil }
            file = source
            queries = pending.map { $0.object("arguments").string("query") }
        }

        struct Passage {
            let span: NSRange
            let hit: NSRange

            // Split only at whole characters, keeping every match. The SDK
            // can match scalars inside a grapheme. Keep that passage whole.
            func excerpt(_ source: NSString, radius: Int) -> (text: String, shortened: Bool) {
                let text = source.substring(with: span)
                let local = NSRange(location: hit.location - span.location, length: hit.length)
                guard let match = Range(local, in: text) else { return (text, false) }
                let a = text[..<match.lowerBound].suffix(radius).startIndex
                let b = text[match.upperBound...].prefix(radius).endIndex
                if a == text.startIndex && b == text.endIndex { return (text, false) }
                let before = a == text.startIndex ? "" : "…"
                let after = b == text.endIndex ? "" : "…"
                return (before + text[a..<b] + after, true)
            }
        }
        typealias Lookup = (index: Int, passages: [Passage])

        /// Never bridge a gap or collapse identical text at different offsets.
        /// Merged spans keep the entire region from the first hit to the last.
        private func groups(_ spans: [Passage]) -> [Passage] {
            var groups = [Passage]()
            for item in spans.sorted(by: { $0.span.location < $1.span.location }) {
                if let last = groups.last, item.span.location < NSMaxRange(last.span) {
                    groups[groups.count - 1] = Passage(span: NSUnionRange(last.span, item.span),
                                                       hit: NSUnionRange(last.hit, item.hit))
                } else { groups.append(item) }
            }
            return groups
        }

        /// Only on overflow, ask the in-process matcher for offsets in the
        /// immutable source. All returned passages must reconstruct
        /// the exact receipt before any shortening is allowed.
        func fit(_ batch: [Object], capacity: Int) throws -> (messages: [Object], charge: Int, shortened: Bool) {
            let header = "[\(file.title)]\n"
            let source = file.text as NSString
            var hits = [Lookup]()
            for (offset, query) in queries.enumerated() {
                try Task.checkCancellation()
                let index = offset + 1
                let raw = batch[index].string("content")
                if raw == "No matching passages." { continue }
                let result = try Native.tools([
                    "op": "local", "name": "document_find", "anchor_matches": true,
                    "ranges_only": true, "include_match": true, "max_bytes": 3000,
                    "arguments": ["query": query, "text": file.text, "limit": 3] as Object,
                ])
                let rows = result.objects("ranges")
                guard (1...3).contains(rows.count) else { throw VeyFault.native("context_followup") }
                var pieces = [Passage]()
                // Keyword hits may be ranked in a different order from the file.
                var spans = [NSRange]()
                for row in rows {
                    let a = row.integer("start"), b = row.integer("end")
                    let p = row.integer("match_start"), q = row.integer("match_end")
                    guard 0 <= a, a <= p, p < q, q <= b, b <= source.length else {
                        throw VeyFault.native("context_followup")
                    }
                    let span = NSRange(location: a, length: b - a)
                    guard spans.allSatisfy({ NSIntersectionRange(span, $0).length == 0 }) else {
                        throw VeyFault.native("context_followup")
                    }
                    spans.append(span)
                    pieces.append(Passage(span: span, hit: NSRange(location: p, length: q - p)))
                }
                let rebuilt = header + pieces.map { source.substring(with: $0.span) }.joined(separator: "\n\n")
                guard raw.utf8.elementsEqual(rebuilt.utf8) else { throw VeyFault.native("context_followup") }
                hits.append((index, pieces))
            }
            let spans = hits.flatMap(\.passages)
            let merged = groups(spans)
            let sharing = merged.count < spans.count
            // IDs, source labels, empty results and call order are immutable.
            // Later receipts can point back to an overlapping passage, never
            // to a lookup in another assistant response.
            func project(_ radius: Int) throws -> (messages: [Object], charge: Int, shortened: Bool)? {
                try Task.checkCancellation()
                var trial = batch, included = Set<Int>()
                var shortened = false
                for item in hits {
                    var parts = [String]()
                    var cropped = false
                    let candidates = sharing ? merged : item.passages
                    for (number, piece) in candidates.enumerated() {
                        if sharing {
                            guard item.passages.contains(where: {
                                NSIntersectionRange($0.span, piece.span).length > 0
                            }) else { continue }
                            if !included.insert(number).inserted {
                                parts.append("[See file passage \(number + 1) above]")
                                continue
                            }
                        }
                        let excerpt = piece.excerpt(source, radius: radius)
                        let label = sharing ? "[File passage \(number + 1)]\n" : ""
                        parts.append(label + excerpt.text)
                        cropped = cropped || excerpt.shortened
                    }
                    let marker = cropped ? "[Passages shortened around matches]\n" : ""
                    let content = header + marker + parts.joined(separator: "\n\n")
                    if !sharing && content.utf8.count >= batch[item.index].string("content").utf8.count { continue }
                    guard !parts.isEmpty, content.utf8.count <= 16_000 else { return nil }
                    trial[item.index]["content"] = content
                    shortened = shortened || cropped
                }
                let charge = try ContextPlan.toolAllowance(trial)
                return charge <= capacity ? (trial, charge, shortened) : nil
            }
            // Prefer lossless combination. Otherwise spend space evenly on
            // context, with a minimum of 48 available characters per side.
            if sharing, let whole = try project(1024) { return whole }
            var lower = 48, upper = 1023
            var best: ([Object], Int, Bool)?
            while lower <= upper {
                let radius = (lower + upper) / 2
                if let value = try project(radius) {
                    best = value
                    lower = radius + 1
                } else { upper = radius - 1 }
            }
            guard let best else { throw VeyFault.native("context_followup") }
            return best
        }
    }

    private var attachment: Attachment?
    private(set) var shortenedDocument = false
    private(set) var combinedDocument = false

    private struct Page {
        let index: Int
        let body: String
        let header: String
        let minimum: Int
        let whole: Int

        func excerpt(fitting room: Int) throws -> String {
            var lower = FollowUpBatch.minimumExcerpt
            var upper = min(room, body.utf8.count)
            while lower < upper {
                let mid = lower + (upper - lower + 1) / 2
                let excerpt = ResearchDraft.excerpt(body, maxBytes: mid)
                if try FollowUpBatch.encoded(header + excerpt) <= room { lower = mid }
                else { upper = mid - 1 }
            }
            return header + ResearchDraft.excerpt(body, maxBytes: lower)
        }
    }

    // Reserve small status messages even when a page fails to load. A
    // shortened page must still contain at least 1 KiB of the source after
    // removing the marker and both partial UTF-8 boundaries.
    static let minimumText = 96
    // Reserve room for the marker and two partial UTF-8 boundaries in
    // addition to 128 bytes of the actual search excerpt.
    private static let minimumSearch = 168
    static let minimumExcerpt = 1064
    let publicBatch: Bool
    private let minimums: [Int]
    private let reservedCapacity: Int
    private var received = 0
    private var bytes: Int
    private var batch: [Object]
    private var pages = [Page]()
    private var structuredSearch: Bool

    // Only complete, normalized search envelopes in this new batch can
    // participate. Keep every result, its order, URL, title, date and ref.
    // Earlier model-visible messages are never parsed or rewritten.
    private struct Search {
        let index: Int
        let count: Int
        let whole: Int

        func projection(_ text: String, fitting room: Int, maximum: Int = 16_000) throws -> String? {
            guard room < whole, text.utf8.count <= 16_000,
                let packet = WebEvidence.searchRows(text),
                packet.rows.count == count, (1...5).contains(count)
            else { return nil }
            let rows = packet.rows
            let keys: Set<String> = ["url", "title", "text", "publishedDate", "shortened", "ref"]
            guard rows.allSatisfy({ row in
                !row.isEmpty && row.keys.allSatisfy(keys.contains)
                    && row.allSatisfy { key, item in key == "shortened" ? item is Bool : item is String }
            }) else { return nil }

            // Work in encoded bytes. A quote in a snippet is escaped in
            // both JSON layers. Never slice the serialized array itself.
            var lower = FollowUpBatch.minimumSearch
            var upper = min(maximum, rows.map { $0.string("text").utf8.count }.max() ?? 0)
            var best: String?
            while lower <= upper {
                try Task.checkCancellation()
                let bound = lower + (upper - lower) / 2
                var compact = rows
                for i in compact.indices {
                    let fragment = compact[i].string("text")
                    if fragment.utf8.count > bound {
                        compact[i]["text"] = ResearchDraft.excerpt(fragment, maxBytes: bound)
                        compact[i]["shortened"] = true
                    }
                }
                let value = WebEvidence.searchBody(try Native.json(compact), truncated: packet.truncated)
                if try FollowUpBatch.encoded(value) <= room {
                    best = value
                    lower = bound + 1
                } else { upper = bound - 1 }
            }
            return best
        }
    }
    private var searches = [Search]()
    private(set) var shortenedSearchCount = 0
    private(set) var shortenedSearchIndices = Set<Int>()
    private(set) var shortenedPageIndices = Set<Int>()
    var shortenedPage: Bool { !shortenedPageIndices.isEmpty }

    // Reserve existing page minima first. On overflow, shorten the
    // largest search envelopes first. Do not make a subsequent tool
    // invocation possible by reducing a result during dispatch.
    private mutating func fitSearches() throws {
        let ordered = searches.sorted { $0.whole > $1.whole }
        for (position, search) in ordered.enumerated() where bytes < 0 {
            let raw = batch[search.index].string("content")
            let limit = search.whole + bytes
            var reduced = try search.projection(raw, fitting: limit)
            if reduced == nil, position + 1 < ordered.count {
                // If one large envelope cannot cover the entire deficit,
                // retain its complete metadata and the smallest excerpts.
                reduced = try search.projection(raw, fitting: search.whole - 1, maximum: Self.minimumSearch)
            }
            if let reduced {
                let released = search.whole - (try Self.encoded(reduced))
                guard released > 0 else { continue }
                batch[search.index]["content"] = reduced
                bytes += released
                shortenedSearchCount += search.count
                shortenedSearchIndices.insert(search.index)
            }
        }
    }


    /// The size of a JSON string within an existing pair of quotes.
    private static func encoded(_ text: String) throws -> Int {
        try Native.json([text]).utf8.count - 4
    }

    init(assistant: Object, pending: [Object], capacity: Int, bench: ToolBench,
         reservePageExcerpts: Bool = false, currentAttachment: String? = nil) throws {
        guard !pending.isEmpty, pending.count <= 128, capacity <= ContextSize.maximumInput else {
            throw VeyFault.malformed
        }
        reservedCapacity = capacity
        notePair = NotePair(pending, bench: bench)
        attachment = Attachment(currentAttachment, pending: pending, bench: bench)
        // A familiar name does not give a remote method the semantics of
        // the built-in reader. Mixed or unknown batches must fit unchanged.
        publicBatch = pending.allSatisfy { call in
            let name = call.string("name")
            let binding = bench.bindings.object(name)
            guard name == "page_read" || name == "web_search",
                  binding.string("source").isEmpty && binding.string("name") == name,
                  bench.prefs.allowsChatTool(name),
                  bench.selected.contains(where: { $0.string("name") == name }) else { return false }
            return PublicReadTrail.standard(name == "page_read" ? bench.pageSource : bench.searchSource)
        }
        structuredSearch = publicBatch && !bench.privateMode && !bench.researchTurn
            && bench.searchSource.service?.officialWeb == true
        let count = pending.count + 1
        guard capacity >= 16 * count else { throw VeyFault.native("context_followup") }
        let shells: [Object] = pending.map {
            ["role": "tool", "name": $0.string("name"), "tool_call_id": $0.string("id"), "content": ""]
        }
        batch = [assistant] + shells
        // Invert exactly floor(serialized bytes / 2) + 16 per message.
        bytes = 2 * (capacity - 16 * count) + 1 - (try Native.json(batch).utf8.count)
        // Check the cost of a useful page before dispatch. Keep the ordinary
        // status reserves during execution so a short result still fits intact.
        if reservePageExcerpts {
            let marker = bench.pageSource == .builtin ? WebEvidence.partialMarker : WebEvidence.excerptMarker
            let required = try pending.reduce(0) { total, call in
                let header = "Source URL\n" + call.object("arguments").string("url") + "\n\n" + marker
                // Allow for the two escaped newlines in the local excerpt marker.
                // Additional escaping in actual content is charged on receipt.
                return try total + Self.encoded(header) + Self.minimumExcerpt + 2
            }
            guard bytes >= required else { throw VeyFault.native("context_followup") }
        }
        // Reject an already impossible exchange before a paid lookup,
        // permission prompt or remote action. Only local reads can run early.
        minimums = try pending.map { call in
            let name = call.string("name")
            guard !bench.canBegin(call), !bench.bindings.object(name).isEmpty else { return 0 }
            if name == "page_read" {
                let url = call.object("arguments").string("url")
                let address = url.isEmpty ? 512 : try Self.encoded(url)
                return Self.minimumText + address + 32
            }
            return Self.minimumText
        }
        bytes -= minimums.reduce(0,+)
        guard bytes >= 0 else { throw VeyFault.native("context_followup") }
    }

    mutating func append(_ value: ToolDelivery, at offset: Int) throws {
        let index = offset + 1
        guard offset == received, minimums.indices.contains(offset),
              batch[index].string("tool_call_id") == value.id,
              batch[index].string("name") == value.name else { throw VeyFault.malformed }
        received += 1
        if attachment != nil && (!value.enteredHandler || value.approvalMissing ||
            !(value.outcome == .matches(1) || (value.outcome == .empty && value.content == "No matching passages."))) {
            attachment = nil
        }
        batch[index] = value.message
        notePair?.record(value, at: offset)
        structuredSearch = structuredSearch && value.automaticPublicRead
        bytes += minimums[offset]
        let whole = try Self.encoded(value.content)
        if publicBatch, let page = try Self.page(value, index: index, whole: whole) {
            pages.append(page)
            bytes -= page.minimum
        } else {
            if structuredSearch, value.name == "web_search",
                case .matches(let count) = value.outcome,
                case .results(let delivered, _) = value.web, delivered == count {
                searches.append(Search(index: index, count: count, whole: whole))
            }
            bytes -= whole
        }
        // A result cannot buy permission or headroom for a later action.
        // Remaining calls in the attachment batch can only read the same
        // in-memory text. No permission, third party or new lookup scope.
        guard bytes >= 0 || attachment != nil || (structuredSearch && received == minimums.count && !searches.isEmpty) else {
            throw VeyFault.native("context_followup")
        }
    }

    private static func page(_ value: ToolDelivery, index: Int, whole: Int) throws -> Page? {
        guard value.name == "page_read", value.outcome == .completed, case .page = value.web,
              let url = value.localPageURL, WebRequest.shareable(url) else { return nil }
        var header = "Source URL\n" + url + "\n\n"
        var body = value.content.hasPrefix(header) ? String(value.content.dropFirst(header.count)) : value.content
        for marker in [WebEvidence.excerptMarker, WebEvidence.partialMarker]
            where body.hasPrefix(marker) {
            header += marker
            body.removeFirst(marker.count)
        }
        guard body.utf8.count > minimumExcerpt else { return nil }
        let candidate = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.first == "{" || candidate.first == "[" || candidate.first == "\"" {
            if (try? JSONSerialization.jsonObject(with: Data(candidate.utf8), options: .fragmentsAllowed)) != nil {
                return nil
            }
        }
        let minimum = try encoded(header + ResearchDraft.excerpt(body, maxBytes: minimumExcerpt))
        guard minimum < whole else { return nil }
        return Page(index: index, body: body, header: header, minimum: minimum, whole: whole)
    }

    /// Use the ordinary answer round when a public batch filled the turn
    /// or another useful page and its receipt would no longer fit.
    /// No effect on remote methods, mixed batches or an initial request.
    func needsAnswer(shortened: Bool, remaining: Int) -> Bool {
        let minimumRead = (Self.minimumExcerpt + 2 * Self.minimumText) / 2 + 2 * 16
        return publicBatch && (shortened || (!pages.isEmpty && remaining < minimumRead))
    }

    mutating func finish(capacity: Int) throws -> (messages: [Object], charge: Int, shortened: Bool) {
        guard received == minimums.count, capacity >= 0, capacity <= ContextSize.maximumInput else {
            throw VeyFault.native("context_followup")
        }
        // A reviewed read can replace reference-only schemas with URL schemas.
        bytes += 2 * (capacity - reservedCapacity)
        let full = try ContextPlan.toolAllowance(batch)
        if full <= capacity {
            // Preserve the original fit decision and charge. A shorter wire
            // receipt cannot free capacity for another action or model step.
            if notePair?.repeated == true {
                var projected = batch
                projected[2]["content"] = NotePair.receipt
                return (projected, full, false)
            }
            return (batch, full, false)
        }
        if let attachment {
            let result = try attachment.fit(batch, capacity: capacity)
            shortenedDocument = result.shortened
            combinedDocument = !result.shortened
            return result
        }
        if bytes < 0, structuredSearch, !searches.isEmpty { try fitSearches() }
        guard bytes >= 0 else { throw VeyFault.native("context_followup") }
        // Spend remaining bytes evenly. A short source returns its unused
        // share before longer sources divide the remaining space.
        let sorted = pages.sorted { $0.whole - $0.minimum < $1.whole - $1.minimum }
        for (position, page) in sorted.enumerated() {
            try Task.checkCancellation()
            let extra = min(bytes / (sorted.count - position), page.whole - page.minimum)
            let limit = page.minimum + extra
            if limit < page.whole {
                batch[page.index]["content"] = try page.excerpt(fitting: limit)
                shortenedPageIndices.insert(page.index)
            }
            bytes -= extra
        }
        let charge = try ContextPlan.toolAllowance(batch)
        guard charge <= capacity else { throw VeyFault.native("context_followup") }
        return (batch, charge, true)
    }
}
