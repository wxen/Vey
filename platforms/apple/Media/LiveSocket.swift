// SPDX-License-Identifier: MIT
import Foundation

protocol LiveTransport: Sendable {
    func open(_ request: URLRequest, route: ServiceRoute) async throws
    func send(_ text: String) async throws
    func next() async throws -> Data
    func prepareToClose()
    func close(event: String?, failed: Bool) async
}

extension LiveTransport {
    func prepareToClose() {}
}

/// Stopping capture cancels the pump. Protect a pending receive only when a
/// normal shutdown has already reserved it for a bounded terminal drain.
private final class LiveDrainGate: @unchecked Sendable {
    private let lock = NSLock()
    private var closing = false
    func prepare() { lock.withLock { closing = true } }
    func onCancel(_ cancel: () -> Void) {
        if !lock.withLock({ closing }) { cancel() }
    }
}

protocol BinaryInputTransport: LiveTransport {
    func sendAudio(_ bytes: Data) async throws
}

/// One authenticated WebSocket and one traffic lease. Only the designated route can be used.
actor LiveSocket: BinaryInputTransport {
    private var route: ServiceRoute?
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var start = 0.0
    private var sent = 0
    private var received = 0
    private var closed = false
    private nonisolated let drain = LiveDrainGate()
    private var reading = false
    private var handoff: AsyncStream<Data>.Continuation?
    private(set) var closeConfirmed = false
    private(set) var finalUsageSeconds: Double?

    nonisolated func prepareToClose() { drain.prepare() }

    func open(_ request: URLRequest, route: ServiceRoute) async throws {
        guard !closed, socket == nil, let url = request.url, url.scheme == "wss",
            route.accepts(url)
        else { throw NetworkFault.originMismatch }
        try Task.checkCancellation()
        try await Traffic.shared.reserve(route)
        start = ProcessInfo.processInfo.systemUptime
        do {
            try Task.checkCancellation()
            guard !closed else { throw CancellationError() }
            let session = try Wire.session(for: route)
            let socket = session.webSocketTask(with: request)
            socket.maximumMessageSize = 2 * 1_048_576
            self.route = route
            self.session = session
            self.socket = socket
            socket.resume()
        } catch {
            await Traffic.shared.release(
                route, code: 0, sent: 0, received: 0, start: start,
                fallback: false, failed: true)
            throw error
        }
    }

    func send(_ text: String) async throws {
        guard !closed, let socket else { throw CancellationError() }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await socket.send(.string(text))
        } onCancel: { [drain] in
            drain.onCancel { socket.cancel(with: .goingAway, reason: nil) }
        }
        sent += text.utf8.count
    }

    func sendAudio(_ bytes: Data) async throws {
        guard !closed, let socket else { throw CancellationError() }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await socket.send(.data(bytes))
        } onCancel: { [drain] in
            drain.onCancel { socket.cancel(with: .goingAway, reason: nil) }
        }
        sent += bytes.count
    }

    func next() async throws -> Data {
        guard !closed, let socket else { throw CancellationError() }
        try Task.checkCancellation()
        guard !reading else { throw NetworkFault.overloaded }
        reading = true
        defer {
            reading = false
            handoff?.finish()
            handoff = nil
        }
        let message = try await withTaskCancellationHandler {
            try await socket.receive()
        } onCancel: { [drain] in
            drain.onCancel { socket.cancel(with: .goingAway, reason: nil) }
        }
        let bytes = try Self.payload(message)
        if closed {
            handoff?.yield(bytes)
            throw CancellationError()
        }
        received += bytes.count
        return bytes
    }

    private static func payload(_ message: URLSessionWebSocketTask.Message) throws -> Data {
        let bytes: Data
        switch message {
        case .data(let data): bytes = data
        case .string(let text): bytes = Data(text.utf8)
        @unknown default: throw NetworkFault.response
        }
        return bytes
    }

    // Exactly one reader owns a frame. During normal shutdown, drain control
    // messages without playing queued audio or displaying late transcripts.
    private func finish(
        _ socket: URLSessionWebSocketTask, route: ServiceRoute, event: String,
        pending: AsyncStream<Data>?, terminal: Bool
    ) async -> Bool {
        do {
            try await socket.send(.string(event))
            sent += event.utf8.count
            guard terminal else { return true }
            for index in 0..<192 {
                try Task.checkCancellation()
                let bytes: Data
                if index == 0, let pending {
                    var it = pending.makeAsyncIterator()
                    guard let next = await it.next() else { return false }
                    bytes = next
                } else {
                    bytes = try Self.payload(await socket.receive())
                }
                received += bytes.count
                let frame = try Native.object(bytes)
                let kind = frame.string(route.provider == "openai-live" ? "type" : "event_type")
                if kind == "error" || frame.string("status") == "failed" { return false }
                if route.provider == "google-live" {
                    if kind == "interaction.cancelled" { return false }
                    if kind == "interaction.completed" { return true }
                } else if kind == "session.closed" {
                    let result = try Native.provider(["op": "parse", "provider": route.provider, "data": frame])
                    let seconds = (result.object("usage")["durationSeconds"] as? NSNumber)?.doubleValue
                    let reason = frame.string("reason")
                    // Local compatible voice engines may omit both fields.
                    if URL(string: route.baseURL)?.host?.lowercased() == "api.openai.com" {
                        guard seconds != nil, reason == "close_requested" else { return false }
                    } else if !reason.isEmpty && reason != "close_requested" { return false }
                    finalUsageSeconds = seconds
                    return true
                }
            }
        } catch { return false }
        return false
    }

    func close(event: String?, failed: Bool) async {
        guard !closed else { return }
        closed = true
        guard let socket, let route else { return }
        self.socket = nil
        self.route = nil
        let control = event.flatMap { try? Native.object(Data($0.utf8)) }
        let terminal = !failed && (
            (route.provider == "openai-live" && control?.string("type") == "session.close")
            || (route.provider == "google-live" && control?.string("event_type") == "interaction.complete"))
        if let event, socket.state == .running {
            let pending: AsyncStream<Data>?
            if terminal && reading {
                let pair = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(1))
                handoff = pair.continuation
                pending = pair.stream
            } else {
                pending = nil
            }
            let confirmed = await withTaskGroup(of: Bool.self) { group -> Bool in
                group.addTask {
                    await self.finish(socket, route: route, event: event, pending: pending, terminal: terminal)
                }
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(terminal ? 3500 : 350))
                    return false
                }
                let outcome = await group.next() ?? false
                socket.cancel(with: outcome ? .normalClosure : .goingAway, reason: nil)
                group.cancelAll()
                return outcome
            }
            closeConfirmed = terminal && confirmed
            if !closeConfirmed { finalUsageSeconds = nil }
        } else {
            socket.cancel(with: failed ? .goingAway : .normalClosure, reason: nil)
        }
        session?.invalidateAndCancel()
        session = nil
        let status = (socket.response as? HTTPURLResponse)?.statusCode ?? (received > 0 ? 101 : 0)
        await Traffic.shared.release(
            route, code: status, sent: sent, received: received,
            start: start, fallback: false, failed: failed || (terminal && !closeConfirmed),
            liveSeconds: closeConfirmed ? finalUsageSeconds : nil)
    }
}

struct LiveHandshake: Sendable {
    let request: URLRequest
    let initial: String
    let inputRate: Int
    let outputRate: Int
}

struct LiveFrame: Sendable {
    let ready: Bool
    let done: Bool
    let reconnect: Bool
    let interrupted: Bool
    let interactionID: String
    let audio: Data?
    let text: String
    let source: String
    let transcriptID: String
    let interim: Bool
    let kind: String
}

/// Classify explicit setup failures only. Never forward provider error text to the UI.
enum LiveSetupIssue: Error, Equatable, Sendable {
    case depletedPrepay, rateLimited

    static func parse(provider: String, frame: Object) -> Self? {
        guard provider == "google-live", frame.string("event_type") == "error" else { return nil }
        let issue = frame.object("error")
        let code = issue.string("code").lowercased().replacingOccurrences(of: "-", with: "_")
        let status = issue.integer("code")
        if [400, 401, 403, 407].contains(status)
            || [
                "invalid_argument", "unauthenticated", "permission_denied", "invalid_api_key",
                "content_filter", "refusal", "safety", "policy", "400", "401", "403", "407",
            ].contains(code)
        {
            return nil
        }
        let text = (issue.string("message") + " " + code).lowercased()
        if (text.contains("prepay") && text.contains("credit") && text.contains("depleted"))
            || (["payment_required", "402"].contains(code) || status == 402) && text.contains("prepay")
        {
            return .depletedPrepay
        }
        if ["resource_exhausted", "rate_limit_exceeded", "429"].contains(code) || status == 429 {
            return .rateLimited
        }
        return nil
    }

}

/// Short-lived state for one explicit call attempt. This object is never persisted or logged.
/// Compare the actual in-memory credential, since two settings may reference separate Keychain IDs.
struct LiveSetupRecovery {
    private var blockedGoogleKeys = Set<String>()
    private(set) var lastIssue: LiveSetupIssue?

    mutating func record(_ issue: LiveSetupIssue, route: ServiceRoute) {
        lastIssue = issue
        if issue == .depletedPrepay, route.provider == "google-live", !route.apiKey.isEmpty {
            blockedGoogleKeys.insert(route.apiKey)
        }
    }

    enum Decision: Equatable { case connect, skip, review, stop }

    static func transient(_ failure: Error) -> Bool {
        if let error = failure as? URLError {
            return [
                .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .timedOut,
                .networkConnectionLost,
            ].contains(error.code)
        }
        if case NetworkFault.http(let code) = failure {
            return [408, 429, 500, 502, 503, 504, 529].contains(code)
        }
        return false
    }

    func decision(_ route: ServiceRoute, backup: Bool, enabled: Bool, review: Bool) -> Decision {
        // Every route after the first is a switch, including a switch caused by a transport error.
        guard backup else { return .connect }
        guard enabled else { return .stop }
        if route.provider == "google-live" && blockedGoogleKeys.contains(route.apiKey) { return .skip }
        return review ? .review : .connect
    }
}

/// Credentials are needed only in the upgrade request. Subsequent JSON frames carry no API keys.
enum LiveCodec {
    static func plan(_ route: ServiceRoute, attaching id: String? = nil) throws -> LiveHandshake {
        guard route.provider == "google-live" || route.provider == "openai-live" else { throw VeyFault.config }
        var args: Object = [
            "op": "request", "provider": route.provider, "model": route.model,
            "baseURL": route.baseURL, "apiKey": route.apiKey, "voice": route.voice,
        ]
        if let id { args["interactionID"] = id }
        let packet = try Native.provider(args)
        let request = try Native.request(packet, for: route)
        guard request.url?.scheme == "wss", packet.string("transport") == "websocket",
            packet.string("encoding") == "pcm_s16le_mono",
            [16_000, 24_000].contains(packet.integer("inputRate")), packet.integer("outputRate") == 24_000
        else { throw VeyFault.config }
        return LiveHandshake(
            request: request, initial: try Native.json(packet.object("initial")),
            inputRate: packet.integer("inputRate"), outputRate: packet.integer("outputRate"))
    }

    static func encode(_ provider: String, action: String, bytes: Data? = nil) throws -> String {
        var args: Object = ["op": "event", "provider": provider, "action": action]
        if let bytes { args["data"] = bytes.base64EncodedString() }
        return try Native.json(Native.provider(args).object("event"))
    }

    static func decode(_ provider: String, data: Data, duringSetup: Bool = false) throws -> LiveFrame {
        guard data.count <= 2 * 1_048_576 else { throw NetworkFault.tooLarge }
        return try autoreleasepool {
            let raw = try Native.object(data)
            if duringSetup, let issue = LiveSetupIssue.parse(provider: provider, frame: raw) {
                throw issue
            }
            let response = try Native.provider(["op": "parse", "provider": provider, "data": raw])
            var audio: Data?
            if let encoded = response["audio"] as? String, !encoded.isEmpty {
                guard let bytes = Data(base64Encoded: encoded), bytes.count % 2 == 0 else {
                    throw NetworkFault.response
                }
                audio = bytes
            }
            let source = response.string("source")
            let tid = response.string("transcriptID")
            return LiveFrame(
                ready: response.flag("ready"), done: response.flag("done"),
                reconnect: response.flag("reconnect"), interrupted: response.flag("interrupted"),
                interactionID: response.string("interactionID"), audio: audio,
                text: response.string("text"),
                source: source.isEmpty ? raw.string("source") : source,
                transcriptID: tid.isEmpty ? raw.string("transcript_id") : tid,
                interim: raw.string("transcription_type") == "interim",
                kind: response.string("event"))
        }
    }
}

/// Keep a short rolling window and replace provisional text when a final caption arrives.
struct LiveCaptions {
    private struct Span {
        let id: String
        let source: String
        var confirmed = ""
        var draft = ""
    }
    private var spans = [Span]()
    private var sources = [String: String]()

    mutating func append(_ input: LiveFrame) -> String? {
        let id = input.transcriptID
        if input.kind == "output.transcript.start", !id.isEmpty {
            if sources.count >= 64 { sources.removeAll(keepingCapacity: true) }
            sources[id] = input.source
            return nil
        }
        if input.kind == "output.transcript.stop" {
            sources[id] = nil
            return nil
        }
        guard !input.text.isEmpty else { return nil }
        let speaker = input.source.isEmpty ? (sources[id] ?? "model") : input.source
        let index: Int
        if !id.isEmpty, let existing = spans.lastIndex(where: { $0.id == id }) {
            index = existing
        } else if id.isEmpty, let last = spans.last, last.source == speaker && last.id.isEmpty {
            index = spans.count - 1
        } else {
            spans.append(Span(id: id, source: speaker))
            index = spans.count - 1
        }
        if input.interim {
            spans[index].draft = String(input.text.suffix(1024))
        } else {
            spans[index].draft = ""
            spans[index].confirmed += input.text
            if spans[index].confirmed.utf8.count > 16_384 {
                spans[index].confirmed = String(spans[index].confirmed.suffix(4_096))
            }
        }
        if spans.count > 48 { spans.removeFirst(spans.count - 48) }
        let snapshot = spans.map { $0.confirmed + $0.draft }.joined(separator: "\n")
        return String(snapshot.suffix(12_288))
    }
}
