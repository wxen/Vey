import Foundation

/// The serialized request settings are independent of usage reported by the backend.
struct EffortReceipt: Codable, Sendable {
    let source: String
    let field: String?
    let value: String?
    let thinkingType: String?
    let outputLimit: Int?

    init(_ packet: Object) {
        source = packet.string("effortSource")
        field = packet["effortField"] as? String
        value = packet["effortValue"] as? String
        thinkingType = packet["thinkingType"] as? String
        outputLimit = packet["outputLimit"] as? Int
    }
}

struct Answer {
    var text = ""
    var calls = [Object]()
    var usage = Object()
    var done = false
    var incomplete = false
    var outputLimitReached = false
    var refused = false
    var effort = ""
    var effortReceipt: EffortReceipt?
    mutating func add(_ batch: Object) {
        text += batch.string("text")
        calls += batch.objects("calls")
        usage.merge(batch.object("usage")) { _, new in new }
        done = done || batch.flag("done")
        refused = refused || batch.flag("refused")
        incomplete = incomplete || batch.flag("truncated") || batch.flag("incomplete")
    }
}

enum ChatTransport {
    static func labUsage(_ provider: String, root: String) -> Bool {
        (provider == "openai" && root == "https://api.openai.com/v1")
            || (provider == "deepseek" && root == "https://api.deepseek.com")
    }

    static func receive(
        _ exchange: Exchange, route: ServiceRoute, service: Service, system: String,
        messages: [Object], tools: [Object], effort: String, stream: Bool,
        incremental: Bool = false, budget: Int = 8192, comparison: Bool = false, researchWorker: Bool = false,
        validate: (@Sendable () async throws -> Void)? = nil,
        onDelta: (String) async -> Void = { _ in }, onCall: (Object) async -> Void = { _ in }
    ) async throws -> Answer {
        var route = route
        if let validate { route.beforeResume = validate }
        var params: Object = [
            "op": "request", "provider": route.provider, "model": route.model, "apiKey": route.apiKey,
            "baseURL": route.baseURL, "system": system, "messages": messages,
            "scope": route.id, "stream": stream, "effort": effort, "maxTokens": budget, "allowLocalHTTP": true,
        ]
        if comparison && stream && labUsage(route.provider, root: route.baseURL) { params["includeUsage"] = true }
        if !tools.isEmpty { params["tools"] = tools }
        if !service.extra.isEmpty { params["params"] = try Native.object(Data(service.extra.utf8)) }
        let packet = try exchange.run(params)
        if let issue = packet["compatibilityIssue"] as? String { throw VeyFault.native(issue) }
        let request = try Native.request(packet, for: route)
        var answer = Answer()
        answer.effort = packet.string("appliedEffort")
        answer.effortReceipt = EffortReceipt(packet)
        if stream {
            let decoder = try exchange.stream(route.provider, incremental: incremental)
            var buffered = Data(), textBuffer = ""
            var lastUpdate = ProcessInfo.processInfo.systemUptime
            func drain(_ batch: Object, force: Bool) async throws {
                answer.add(batch)
                guard answer.text.utf8.count < 1024 * 1024, answer.calls.count <= 32 else {
                    throw NetworkFault.tooLarge
                }
                textBuffer += batch.string("text")
                let now = ProcessInfo.processInfo.systemUptime
                if !textBuffer.isEmpty && (force || now - lastUpdate > 0.045 || answer.text == textBuffer) {
                    await onDelta(textBuffer)
                    textBuffer = ""
                    lastUpdate = now
                }
                if incremental {
                    for call in batch.objects("calls") { await onCall(call) }
                }
            }
            let response = try await Wire.stream(request, route: route) { bytes in
                try Task.checkCancellation()
                buffered.append(bytes)
                if buffered.count > 4096 || bytes.contains(10) || bytes.contains(13) {
                    let batch = try decoder.push(buffered)
                    buffered.removeAll(keepingCapacity: true)
                    try await drain(batch, force: false)
                }
            }
            guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
            try await drain(decoder.push(buffered, end: true), force: true)
        } else {
            let data = try await Connectors.fetch(request, route: route, limit: 12 * 1024 * 1024)
            let raw = try Native.object(data)
            let reply = try exchange.run([
                "op": "parse", "provider": route.provider, "baseURL": route.baseURL,
                "model": route.model, "scope": route.id, "data": raw,
            ])
            answer.add(reply)
            if researchWorker, answer.incomplete, !answer.refused {
                // Only explicit output-limit signals justify advice to change the ceiling.
                let reason = reply.string("finishReason")
                answer.outputLimitReached = ["length", "max_tokens", "MAX_TOKENS"].contains(reason)
                    || (route.provider == "openai-responses"
                        && raw.object("incomplete_details").string("reason") == "max_output_tokens")
            }
            if !answer.text.isEmpty { await onDelta(answer.text) }
        }
        guard answer.done else { throw NetworkFault.response }
        if answer.refused { answer.calls.removeAll() }
        // Let the lab and research account for empty terminal responses, including their usage.
        if !comparison && !researchWorker && answer.text.isEmpty {
            if answer.refused { throw VeyFault.native("provider_refused") }
            if answer.calls.isEmpty { throw VeyFault.native("no_text") }
        }
        return answer
    }

    static func short(
        _ service: Service, prefs: Preferences, system: String, messages: [Object],
        effort: String = "low", limit: Int = 768, researchWorker: Bool = false,
        validate: (@Sendable () async throws -> Void)? = nil,
        onUsage: @Sendable (Int, Int, Int) async -> Void = { _, _, _ in }
    ) async throws -> String {
        let route = try prefs.route(service)
        let reply = try await receive(
            Exchange(), route: route, service: service, system: system, messages: messages,
            tools: [], effort: effort, stream: false, budget: limit, researchWorker: researchWorker, validate: validate)
        let usage = reply.usage
        await onUsage(usage.integer("inputTokens"), usage.integer("outputTokens"), usage.integer("cachedTokens"))
        if researchWorker {
            if reply.refused { throw VeyFault.native("provider_refused") }
            if reply.outputLimitReached { throw VeyFault.native("worker_length") }
        }
        return try completeText(reply)
    }

    /// Short internal calls have no partial-output UI. Never treat a clipped result
    /// or refusal as complete evidence, a durable note or a chat checkpoint.
    static func completeText(_ reply: Answer) throws -> String {
        guard reply.done, !reply.incomplete, !reply.refused,
            !reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reply.calls.isEmpty
        else { throw VeyFault.unavailable }
        return reply.text
    }

    static func next(_ error: Error, hasKey: Bool, hasProvider: Bool, started: Bool) -> String {
        var fields: Object = [
            "op": "route", "hasNextKey": hasKey, "hasNextProvider": hasProvider,
            "allowProviderFallback": hasProvider, "outputStarted": started, "cancelled": Task.isCancelled,
        ]
        if case NetworkFault.http(let code) = error {
            fields["status"] = code
        } else if let urlError = error as? URLError,
            [.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(urlError.code)
        {
            fields["failure"] = "connection"
        } else {
            return "stop"
        }
        return (try? Native.provider(fields).string("action")) ?? "stop"
    }
}
