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

    // This is evidence about the serialized request only. The slider's
    // planning choice and the provider's usage are separate observations.
    var apiLabel: String {
        if let field, let value { return field + " = " + value }
        if let thinkingType { return "thinking.type = " + thinkingType }
        switch source {
        case "limited": return L("Output limit too small")
        case "default": return L("Service default")
        case "unmapped": return L("No effort field sent")
        default: return L("Unavailable")
        }
    }
}

/// Counts obtained from the native provider decoder. Missing fields must survive the event path.
struct ReportedUsage: Sendable {
    let input: Int?
    let output: Int?
    let reasoning: Int?
    let cached: Int?
    let miss: Int?
    let writes: Int?
    let ordinary: Int?
    let write30m: Int?
    let write12h: Int?

    init(_ usage: Object, provider: String) {
        func read(_ name: String) -> Int? {
            guard let value = usage[name] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                let n = value as? Int, n >= 0 else { return nil }
            return n
        }
        func sum(_ a: Int, _ b: Int) -> Int? {
            let (value, overflow) = a.addingReportingOverflow(b)
            return overflow ? nil : value
        }
        var total = read("inputTokens")
        var hit = read("cachedTokens")
        var missed = read("cacheMissTokens")
        if provider == "anthropic", let base = total {
            // For Messages, input_tokens excludes both read and newly written cache blocks.
            if let readTokens = hit, let writes = read("cacheWriteTokens") {
                total = sum(base, readTokens).flatMap { sum($0, writes) }
            } else if hit != nil || read("cacheWriteTokens") != nil {
                total = nil
            }
        } else if let hits = hit, let misses = missed {
            let combined = sum(hits, misses)
            if total == nil { total = combined }
            if combined == nil || combined != total { hit = nil; missed = nil }
        }
        if let hits = hit, let total, hits > total { hit = nil }
        if let misses = missed, let total, misses > total { missed = nil }
        var written: Int?
        var regular: Int?
        var short: Int?
        var long: Int?
        if provider == "openai-responses", let all = total, let cost = read("cacheWriteTokens"),
            cost <= all, (hit ?? 0) <= all - cost {
            written = cost
            if let hit { regular = all - cost - hit }
            if let a = read("cacheWrite30mTokens"), let b = read("cacheWrite12hTokens"), sum(a, b) == cost {
                short = a
                long = b
            }
        } else if provider == "anthropic" {
            written = read("cacheWriteTokens")
            regular = read("inputTokens")
        }
        writes = written
        ordinary = regular
        write30m = short
        write12h = long
        input = total
        output = read("outputTokens")
        reasoning = read("reasoningTokens")
        cached = hit
        miss = missed
    }

    // The provider codec includes metered reasoning in the output total.
    // Keep the public counters intact even if a later request cannot be funded.
    func charge(upTo limit: Int?) -> Int? {
        guard let output, let limit, output > 0, output <= limit, (reasoning ?? 0) <= output else { return nil }
        return output
    }

    /// Public counters only. Missing readings must not imply a zero hit rate.
    func receipt(round: Int) -> String {
        let absent = L("Not reported")
        var fields = [
            L("Model request") + " " + String(round),
            L("Input tokens") + " " + (input.map(String.init) ?? absent),
            L("Output tokens") + " " + (output.map(String.init) ?? absent),
            L("Cached") + " " + (cached.map(String.init) ?? absent),
        ]
        if let writes {
            fields.append(L("Cache writes") + " " + String(writes))
            if let write30m, let write12h {
                fields.append(L("30 min writes") + " " + String(write30m))
                fields.append(L("12 h writes") + " " + String(write12h))
            }
        }
        if let ordinary { fields.append(L("Ordinary input") + " " + String(ordinary)) }
        if miss != nil || writes == nil {
            fields.append(L("Cache misses") + " " + (miss.map(String.init) ?? absent))
        }
        return fields.joined(separator: " · ")
    }
}

/// Monotonic timings from entering ChatTransport. Never keep payloads, URLs or credentials here.
struct ChatTiming: Sendable {
    let began = ProcessInfo.processInfo.systemUptime
    var requestReadyMS: Int?
    var firstEventMS: Int?
    var firstTextMS: Int?
    var firstToolMS: Int?
    var elapsedMS: Int?
    var attempts: [WireTiming] = []
    // Preserve only provider-reported counters from a decoded terminal
    // frame if the HTTP stream fails before the answer can be returned.
    var terminalUsage: ReportedUsage?

    func now() -> Int { WireTiming.ms(began, ProcessInfo.processInfo.systemUptime) }
}

private final class AttemptCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [WireTiming] = []
    func add(_ value: WireTiming) { lock.withLock { values.append(value) } }
    var snapshot: [WireTiming] { lock.withLock { values.sorted { $0.entered < $1.entered } } }
}

/// Observe the first dispatched SSE data field without parsing or retaining any private payload.
/// A heartbeat/comment, partial line, or an empty data field alone never qualifies.
private struct FirstEvent {
    private static let prefix: [UInt8] = Array("data:".utf8)
    private var column = 0
    private var possible = true
    private var nonempty = false
    private var previousCR = false
    private var bom = 0

    mutating func consume(_ data: Data, end: Bool = false) -> Bool {
        for byte in data {
            if bom < 3 {
                if byte == [UInt8(0xEF), 0xBB, 0xBF][bom] { bom += 1; continue }
                bom = 3
            }
            if byte == 10 && previousCR { previousCR = false; continue }
            previousCR = byte == 13
            if previousCR || byte == 10 {
                if column == 0 && nonempty { return true }
                column = 0; possible = true
            } else {
                if possible {
                    if column < Self.prefix.count { possible = byte == Self.prefix[column] }
                    else if byte != 32 && byte != 9 { nonempty = true }
                }
                column += 1
            }
        }
        return end && nonempty
    }
}

struct Answer {
    var text = ""
    var calls = [Object]()
    var usage = Object()
    var timing = ChatTiming()
    var done = false
    var incomplete = false
    var outputLimitReached = false
    // A truncated call is absent from calls. Only the SDK can attest that no fragment arrived.
    var textOnlyLimit = false
    var resumable = false
    var continuationBytes = 0
    var assistantWireBytes = 0
    var finishReason = ""
    var refused = false
    var effort = ""
    var effortReceipt: EffortReceipt?
    // Set by the local adapter only. No response field can supply this fact.
    var closedWithResults = false
    var emptyFailure: VeyFault? {
        guard calls.isEmpty, !ReplyVisibility.hasText(text) else { return nil }
        if refused { return .native("provider_refused") }
        return .native(outputLimitReached ? "model_output_limit" : "no_text")
    }
    mutating func add(_ batch: Object) {
        text += batch.string("text")
        calls += batch.objects("calls")
        usage.merge(batch.object("usage")) { _, new in new }
        done = done || batch.flag("done")
        refused = refused || batch.flag("refused")
        if batch.flag("done") { textOnlyLimit = batch.flag("textOnlyLimit") }
        if !batch.string("finishReason").isEmpty { finishReason = batch.string("finishReason") }
        if let bytes = batch["assistantWireBytes"] as? Int { assistantWireBytes = bytes }
        if batch.flag("resumable") {
            resumable = true
            continuationBytes = batch.integer("continuationBytes")
        }
        incomplete = incomplete || batch.flag("truncated") || batch.flag("incomplete")
        if incomplete && ["length", "max_tokens", "MAX_TOKENS"].contains(batch.string("finishReason")) {
            outputLimitReached = true
        }
    }
}

/// Classify scalars without removing joiners, selectors or spacing from the reply.
enum ReplyVisibility {
    static func countsAsText(_ scalar: Unicode.Scalar) -> Bool {
        let props = scalar.properties
        return !props.isWhitespace && !props.isDefaultIgnorableCodePoint
            && props.generalCategory != .control && props.generalCategory != .format
    }

    static func hasText(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: countsAsText)
    }
}

/// Hold leading indentation for the first printable chunk. A throttle
/// must never make that chunk wait for a later provider event.
struct TextDeliveryBuffer {
    // A display-paced consumer owns its wake-up schedule. Holding a second
    // delta here would strand it until the next network packet or EOF.
    private let displayPaced: Bool
    init(displayPaced: Bool = false) { self.displayPaced = displayPaced }
    private var pending = ""
    private var last: TimeInterval?
    mutating func take(_ delta: String, end: Bool, now: TimeInterval) -> String? {
        if displayPaced && last != nil { return delta.isEmpty ? nil : delta }
        pending += delta
        guard !pending.isEmpty else { return nil }
        if let last {
            guard end || now - last >= 0.045 || pending.utf8.count >= 8192 else { return nil }
        } else if !ReplyVisibility.hasText(delta) {
            return nil
        }
        defer { pending = "" }
        last = now
        return pending
    }
}

/// Reads describe a transfer, never a model's internal state. The second
/// notice needs another real read after the interval. A stalled stream
/// cannot manufacture it by waiting, and a fast reply retires the gate.
struct ReplyDataGate {
    enum Signal: Sendable { case first, later }
    private var next: ContinuousClock.Instant?
    private(set) var finished = false

    mutating func observe(pending: Bool, received: Bool, at now: ContinuousClock.Instant = .now) -> Signal? {
        guard !finished else { return nil }
        guard pending else { finished = true; return nil }
        guard received else { return nil }
        if let next {
            guard now >= next else { return nil }
            finished = true
            return .later
        }
        next = now.advanced(by: .seconds(8))
        return .first
    }
}

enum ChatTransport {
    static func directResponses(_ provider: String, root: String) -> Bool {
        provider == "openai-responses" && root == "https://api.openai.com/v1"
    }

    // The caller gates the configured route. For the local receipt, check the
    // URL produced by the adapter, including normalization of complete paths.
    static func directDeepSeekRequest(_ provider: String, url: URL?) -> Bool {
        guard provider == "deepseek", let path = url?.absoluteString else { return false }
        return path == "https://api.deepseek.com/chat/completions"
            || path == "https://api.deepseek.com/v1/chat/completions"
    }

    static func labUsage(
        _ provider: String, root: String, localSample: Bool = false, model: String = ""
    ) -> Bool {
        // The bundled adapter supports trailing usage at its default address.
        // A generic loopback service or a different port may reject the option.
        (provider == "openai" && localSample && model == "vey-local" && root == "http://127.0.0.1:19648/v1")
            || (provider == "openai" && root == "https://api.openai.com/v1")
            || (provider == "deepseek" && (root == "https://api.deepseek.com" || root == "https://api.deepseek.com/v1"))
    }

    static func receive(
        _ exchange: Exchange, route: ServiceRoute, service: Service, system: String,
        messages: [Object], tools: [Object], effort: String, stream: Bool,
        incremental: Bool = false, budget: Int = 8192, comparison: Bool = false, researchWorker: Bool = false, finishOnly: Bool = false,
        sustainedSeconds: Double? = nil, resume: Bool = false,
        validate: (@Sendable () async throws -> Void)? = nil,
        accountForEmpty: Bool = false, reuseConnection: Bool = false, messageCache: String? = nil,
        onHeaders: (@Sendable () async -> Void)? = nil,
        onDataBeforeContent: (@Sendable (ReplyDataGate.Signal) async -> Void)? = nil,
        displayPaced: Bool = false, onTiming: ((ChatTiming) -> Void)? = nil,
        onDelta: (String) async throws -> Void = { _ in }, onCall: (Object) async -> Void = { _ in }
    ) async throws -> Answer {
        var route = Native.modelRoute(route)
        var answer = Answer()
        let attempts = AttemptCollector()
        var timing = ChatTiming()
        route.poolChat = reuseConnection && !comparison && !researchWorker && sustainedSeconds == nil
        guard !resume || (sustainedSeconds != nil && route.provider == "anthropic" && !incremental) else {
            throw VeyFault.native("invalid_resume")
        }
        if let seconds = sustainedSeconds {
            guard !comparison && !researchWorker && !incremental && seconds > 0 && seconds <= 7200 else {
                throw VeyFault.config
            }
            route.remainingTurnSeconds = seconds
        }
        if let onHeaders { route.onHeaders = onHeaders }
        let report = route.onTiming
        route.onTiming = { attempts.add($0); report?($0) }
        defer {
            if let onTiming {
                if timing.elapsedMS == nil {
                    timing.elapsedMS = timing.now()
                    timing.attempts = attempts.snapshot
                    if answer.done { timing.terminalUsage = ReportedUsage(answer.usage, provider: route.provider) }
                }
                onTiming(timing)
            }
        }
        if let validate { route.beforeResume = validate }
        var params: Object = [
            "op": "request", "provider": route.provider, "model": route.model, "apiKey": route.apiKey,
            "baseURL": route.baseURL, "system": system, "messages": messages,
            "scope": route.id, "stream": stream, "effort": effort, "maxTokens": budget, "allowLocalHTTP": true,
        ]
        // Only the adapter's verified direct Responses models can change placement.
        // Keep the choice constant through every tool round and the final reply.
        if directResponses(route.provider, root: route.baseURL) {
            params["developerPrefix"] = true
        }
        if stream && labUsage(route.provider, root: route.baseURL,
                              localSample: service.isLocalConnector, model: route.model) {
            params["includeUsage"] = true
        }
        if sustainedSeconds != nil, route.provider == "anthropic" {
            params["resumable"] = true
            if resume { params["resume"] = true }
        }
        if !tools.isEmpty { params["tools"] = tools }
        if let messageCache, route.provider == "anthropic", !comparison, !researchWorker {
            params["messageCache"] = messageCache
        }
        var extras = service.extra.isEmpty ? Object() : try Native.object(Data(service.extra.utf8))
        if finishOnly {
            if directResponses(route.provider, root: route.baseURL) {
                guard !tools.isEmpty && !incremental else { throw VeyFault.config }
                extras["tool_choice"] = "none"
            } else {
                params["answerFromResults"] = true
                extras.removeValue(forKey: "parallel_tool_calls")
            }
        }
        if !extras.isEmpty { params["params"] = extras }
        let packet = try exchange.run(params)
        if let issue = packet["compatibilityIssue"] as? String { throw VeyFault.native(issue) }
        if sustainedSeconds != nil {
            guard let limit = packet["outputLimit"] as? Int, limit > 0, limit <= budget else {
                throw VeyFault.native("sustained_budget")
            }
        }
        var request = try Native.request(packet, for: route)
        if finishOnly, params.flag("answerFromResults"), !tools.isEmpty,
           !researchWorker, !comparison, directDeepSeekRequest(route.provider, url: request.url),
           messages.last?.string("role") == "tool" {
            let wire = packet.object("body")
            answer.closedWithResults = wire["tools"] == nil && wire["tool_choice"] == nil
                && wire.objects("messages").last?.string("role") == "user"
        }
        if let seconds = sustainedSeconds { request.timeoutInterval = seconds }
        timing.requestReadyMS = timing.now()
        answer.effort = packet.string("appliedEffort")
        answer.effortReceipt = EffortReceipt(packet)
        if stream {
            let decoder = try exchange.stream(route.provider, incremental: incremental)
            // Sustained turns reserve the entire decoded batch before any tool can start.
            let callLimit = sustainedSeconds == nil ? 32 : 128
            var buffered = Data(), output = TextDeliveryBuffer(displayPaced: displayPaced)
            var firstEvent = FirstEvent()
            var hints = ReplyDataGate()
            func drain(_ batch: Object, force: Bool) async throws {
                if timing.firstToolMS == nil && !batch.objects("calls").isEmpty { timing.firstToolMS = timing.now() }
                answer.add(batch)
                guard answer.text.utf8.count <= 1024 * 1024, answer.calls.count <= callLimit else {
                    throw NetworkFault.tooLarge
                }
                if let delta = output.take(batch.string("text"), end: force,
                                           now: ProcessInfo.processInfo.systemUptime) {
                    if timing.firstTextMS == nil { timing.firstTextMS = timing.now() }
                    try await onDelta(delta)
                }
                if incremental {
                    for call in batch.objects("calls") { await onCall(call) }
                }
            }
            func consume(_ bytes: Data) async throws {
                try Task.checkCancellation()
                if timing.firstEventMS == nil && firstEvent.consume(bytes) { timing.firstEventMS = timing.now() }
                buffered.append(bytes)
                if buffered.count > 4096 || bytes.contains(10) || bytes.contains(13) {
                    let batch = try decoder.push(buffered)
                    buffered.removeAll(keepingCapacity: true)
                    try await drain(batch, force: false)
                    // A role, heartbeat or incomplete frame is evidence of
                    // data transfer only. Never delay a printable first batch.
                    if let notify = onDataBeforeContent, !hints.finished {
                        let waiting = timing.firstTextMS == nil && timing.firstToolMS == nil
                            && !answer.done && !answer.incomplete && !answer.refused
                        if let signal = hints.observe(pending: waiting, received: !bytes.isEmpty) {
                            try Task.checkCancellation()
                            await notify(signal)
                        }
                    }
                }
            }
            do {
                let response = try await Wire.stream(request, route: route, receive: consume)
                guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
                if timing.firstEventMS == nil && firstEvent.consume(Data(), end: true) { timing.firstEventMS = timing.now() }
                try await drain(decoder.push(buffered, end: true), force: true)
            } catch {
                // Flush only previously decoded text from the display throttle.
                // Never finish an incomplete frame or emit a tool on a failed POST.
                if !Task.isCancelled, timing.firstTextMS != nil,
                    (error as? URLError)?.code == .networkConnectionLost ||
                        (error as? VeyFault) == .native("truncated_stream"),
                    let tail = output.take("", end: true, now: ProcessInfo.processInfo.systemUptime) {
                    try await onDelta(tail)
                }
                throw error
            }
        } else {
            let data = try await Connectors.fetch(request, route: route, limit: 12 * 1024 * 1024)
            let raw = try Native.object(data)
            let reply = try exchange.run([
                "op": "parse", "provider": route.provider, "baseURL": route.baseURL,
                "model": route.model, "scope": route.id, "data": raw,
            ])
            answer.add(reply)
            if !answer.calls.isEmpty { timing.firstToolMS = timing.now() }
            if answer.incomplete, !answer.refused, route.provider == "openai-responses",
                raw.object("incomplete_details").string("reason") == "max_output_tokens" {
                answer.outputLimitReached = true
            }
            if ReplyVisibility.hasText(answer.text) {
                timing.firstTextMS = timing.now()
                try await onDelta(answer.text)
            }
        }
        guard answer.done else { throw NetworkFault.response }
        if answer.refused { answer.calls.removeAll() }
        // The main agent must emit the final counters before surfacing a
        // zero-text stop. Voice and internal callers still reject it here.
        if !comparison && !researchWorker && !accountForEmpty, let issue = answer.emptyFailure {
            throw issue
        }
        timing.elapsedMS = timing.now()
        timing.attempts = attempts.snapshot
        answer.timing = timing
        return answer
    }

    static func short(
        _ service: Service, prefs: Preferences, system: String, messages: [Object],
        effort: String = "low", limit: Int = 768, researchWorker: Bool = false,
        reportStopReason: Bool = false, validate: (@Sendable () async throws -> Void)? = nil,
        onUsage: @Sendable (ReportedUsage) async -> Void = { _ in }
    ) async throws -> String {
        let route = try prefs.route(service)
        let reply = try await receive(
            Exchange(), route: route, service: service, system: system, messages: messages,
            tools: [], effort: effort, stream: false, budget: limit, researchWorker: researchWorker, validate: validate)
        let usage = ReportedUsage(reply.usage, provider: route.provider)
        await onUsage(usage)
        // Keep a structured stop for clipped or refused text when requested.
        // Ordinary short calls still use completeText's original failure.
        if researchWorker || reportStopReason {
            if reply.refused { throw VeyFault.native("provider_refused") }
            if reply.outputLimitReached {
                throw VeyFault.native(researchWorker ? "worker_length" : "model_output_limit")
            }
        }
        return try completeText(reply)
    }

    /// Short internal calls have no partial-output UI. Never treat a clipped result
    /// or refusal as complete evidence, a durable note or a chat checkpoint.
    static func completeText(_ reply: Answer) throws -> String {
        guard reply.done, !reply.incomplete, !reply.refused,
            ReplyVisibility.hasText(reply.text), reply.calls.isEmpty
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
        } else if case NetworkFault.insufficientBalance(429) = error {
            // Preserve the existing HTTP 429 backup policy. A precise label on
            // a different status must never make a rejection replayable.
            fields["failure"] = "quota"
        } else if case VeyFault.native("quota") = error {
            // Responses can signal depleted credit in an HTTP 200 stream.
            // Use only the adapter's structured error, never a text match.
            fields["failure"] = "quota"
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
