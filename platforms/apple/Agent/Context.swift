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
        let standard = ["high", "max"].contains(depth) ? 16384 : 8192
        let window = service.totalWindow
        let automatic = window > 0 ? min(standard, window / 4) : standard
        let normal = service.isLocalConnector ? 2048 : automatic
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
        instructions: String, schemas: [Object], availableTools: [String] = [], memories: [Object], allow: Permission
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
                    "instruction_profile": first.instructionProfile,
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
        if plan.switched { try await plan.confirm(preferences, allow: allow) }
        return plan
    }

    static func afterLimit(
        preferences: Preferences, routes: [Service], turn: UserTurn, depth: String,
        used: Int, overhead: Int, schemas: [Object], allow: Permission
    ) async throws -> ContextPlan? {
        guard let first = routes.first, preferences.canRouteLonger, first.totalWindow > 0 else { return nil }
        let current = try ModelCapacity(first, depth: depth, schemas: schemas, preferences: preferences)
        let options = alternatives(routes, primary: current, depth: depth, preferences: preferences, turn: turn, schemas: schemas)
        let budget = preferences.boundedInput
        guard let next = options.first(where: { $0.available(budget) >= used + overhead }) else { return nil }
        let plan = ContextPlan(current: current, chosen: next, estimate: used + overhead,
                               input: next.available(budget) - overhead, overhead: overhead, triggeredByServer: true)
        try await plan.confirm(preferences, allow: allow)
        return plan
    }

    private func confirm(_ prefs: Preferences, allow: Permission) async throws {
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
        let fields = [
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
        try Task.checkCancellation()
        let approved = await allow(Decision(name: L("Long context"), destination: destination.joined(separator: " · "),
                                            preview: fields.joined(separator: "\n"), capacityChange: true))
        try Task.checkCancellation()
        guard approved else { throw CancellationError() }
    }
}
