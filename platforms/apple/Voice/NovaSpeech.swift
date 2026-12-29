// SPDX-License-Identifier: MIT
import Foundation

/// Nova v1 revises the current hypothesis and finalizes individual time ranges.
/// Only the owner of the press can finish the entire dictation.
struct NovaTranscript {
    private var segments = [Double: String]()
    private var latestStart = -1.0
    private var draft: (start: Double, text: String)?
    private var requestID: String?
    private(set) var confirmed = ""
    private(set) var text = ""

    private static func number(_ value: Any?) throws -> Double {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite, number.doubleValue >= 0
        else { throw NetworkFault.response }
        return number.doubleValue
    }

    private static func unspaced(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        if scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x0E00...0x0E7F, 0x3000...0x30FF, 0xFF01...0xFF9F: return true
        default: return false
        }
    }

    private static func join(_ left: String, _ right: String) -> String {
        guard let last = left.last, let first = right.first else { return left + right }
        if unspaced(last) || unspaced(first) || "([{‘“-/".contains(last)
            || ".,!?;:%)]}’”'-/".contains(first)
        {
            return left + right
        }
        return left + " " + right
    }

    mutating func accept(_ packet: Object) throws {
        guard packet.string("type") == "Results", packet["results"] == nil, packet["is_final"] is Bool,
            packet.object("channel").objects("alternatives").first?["transcript"] is String,
            packet["channel_index"] == nil || packet["channel_index"] as? [Int] == [0, 1]
        else { throw NetworkFault.response }
        let start = try Self.number(packet["start"])
        let duration = try Self.number(packet["duration"])
        let id = packet.object("metadata").string("request_id")
        if !id.isEmpty {
            guard requestID == nil || requestID == id else { throw NetworkFault.response }
            requestID = id
        }
        let value = try Native.provider(["op": "parse", "provider": "deepgram", "data": packet])
        let words = value.string("text").trimmingCharacters(in: .whitespacesAndNewlines)
        // Repeated words at different times are intentional. Replays of the
        // same committed range, including stale interim packets, are ignored.
        guard segments[start] == nil else { return }
        guard words.utf8.count <= 65_536 else { throw NetworkFault.tooLarge }
        if value.flag("final") {
            if duration > 0 || !words.isEmpty {
                guard segments.count < 1024 else { throw NetworkFault.tooLarge }
                segments[start] = words
                if start > latestStart {
                    latestStart = start
                    confirmed = Self.join(confirmed, words)
                } else {
                    confirmed = segments.keys.sorted().compactMap { segments[$0] }.reduce("", Self.join)
                }
            }
            if let draft, draft.start <= start { self.draft = nil }
        } else {
            guard start > latestStart, start >= (draft?.start ?? -1) else { return }
            draft = words.isEmpty ? nil : (start, words)
        }
        text = Self.join(confirmed, draft?.text ?? "")
        guard text.utf8.count <= 65_536 else { throw NetworkFault.tooLarge }
    }

    /// A nested Results.metadata describes a segment. The top-level Metadata
    /// receipt after CloseStream covers the whole stream, including silence.
    func validateReceipt(_ packet: Object, sentBytes: Int) throws {
        let id = packet.string("request_id")
        let duration = try Self.number(packet["duration"])
        // Allow for millisecond rounding of the provider's duration.
        guard packet.string("type") == "Metadata", !id.isEmpty, requestID == nil || requestID == id,
            try Self.number(packet["channels"]) == 1, sentBytes > 0, duration > 0,
            duration + 0.001 >= Double(sentBytes) / 32_000, draft == nil
        else { throw NetworkFault.response }
    }
}

actor NovaSpeech: DictationSource {
    private enum Phase { case idle, starting, recording, paused, finishing, closed }
    private typealias Signal = AsyncThrowingStream<Void, Error>
    // A failed WebSocket revokes only the network. The press still owns a
    // microphone, a local WAV and the right to receive an input interruption.
    private nonisolated let gate = DictationGate()
    private nonisolated let network = DictationGate()
    private nonisolated let opening = Signal.makeStream()
    private nonisolated let completion = Signal.makeStream()
    private let resume = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let route: ServiceRoute
    private let locale: String
    private let take: DictationTake?
    private let device: any LiveAudioDevice
    private let connection: any BinaryInputTransport
    private var phase = Phase.idle
    private var input: Task<MicrophoneFrames, Error>?
    private var capture: Task<Void, Never>?
    private var stopping: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    private var networkClose: Task<Void, Never>?
    private var onUpdate: DictationUpdate?
    private var transcript = NovaTranscript()
    private var sentBytes = 0
    private var requestedClose = false
    private var sentClose = false
    private var receivedReceipt = false
    private var failure: Error?

    init(
        route: ServiceRoute, locale: String, take: DictationTake? = nil,
        device: (any LiveAudioDevice)? = nil, transport: any BinaryInputTransport = LiveSocket()
    ) {
        var pinned = route
        pinned.directOnProxyAuth = false
        self.route = pinned
        self.locale = locale
        self.take = take
        self.device = device ?? SystemLiveAudio(inputOnly: true, allowHaptics: take != nil)
        self.connection = transport
    }

    static func supports(model: String, baseURL: String) -> Bool {
        guard model == "nova-3" || model == "nova-3-general",
            baseURL.hasPrefix("https://") else { return false }
        return ["https://api.deepgram.com", "https://api.deepgram.com/"].contains(baseURL.lowercased())
    }

    private func request() throws -> URLRequest {
        guard route.provider == "deepgram", Self.supports(model: route.model, baseURL: route.baseURL),
            let language = MediaEngine.transcriptionLanguage(model: route.model, language: locale)
        else { throw VeyFault.config }
        guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
        if let proxy = route.proxyURL { _ = try Wire.validateProxy(proxy) }
        else if route.proxyID != nil { throw NetworkFault.invalidProxy }
        let packet = try Native.provider([
            "op": "request", "provider": route.provider, "model": route.model,
            "stream": true, "sampleRate": 16_000, "language": language,
            "apiKey": route.apiKey, "baseURL": route.baseURL,
        ])
        var request = try Native.request(packet, for: route)
        let expected = [
            "model": route.model, "language": language, "smart_format": "true",
            "encoding": "linear16", "sample_rate": "16000",
        ]
        guard packet.string("transport") == "websocket", packet.integer("inputRate") == 16_000,
            packet.string("encoding") == "pcm_s16le_mono", request.httpMethod == "GET",
            let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == "wss", parts.percentEncodedPath == "/v1/listen",
            let query = parts.queryItems, query.count == expected.count,
            expected.allSatisfy({ query.contains(URLQueryItem(name: $0.key, value: $0.value)) })
        else { throw VeyFault.config }
        parts.queryItems = query + [
            URLQueryItem(name: "channels", value: "1"),
            URLQueryItem(name: "interim_results", value: "true"),
        ]
        guard let live = parts.url, route.accepts(live) else { throw NetworkFault.originMismatch }
        request.url = live
        request.timeoutInterval = min(20, max(5, route.timeout))
        return request
    }

    nonisolated func invalidate() {
        gate.invalidate()
        network.invalidate()
        opening.continuation.finish(throwing: CancellationError())
        completion.continuation.finish(throwing: CancellationError())
    }

    private func checkActive() throws {
        try gate.check()
        try Task.checkCancellation()
        if let failure { throw failure }
    }

    /// Bound the caller's wait independently of a pending WebSocket operation.
    /// A timeout revokes the network tasks and releases the transport.
    private func wait(_ signal: (stream: Signal, continuation: Signal.Continuation), seconds: Double) async throws {
        let timer = Task {
            try await Task.sleep(for: .seconds(seconds))
            signal.continuation.finish(throwing: URLError(.timedOut))
        }
        defer { timer.cancel() }
        for try await _ in signal.stream {}
        try checkActive()
    }

    func start(update: @escaping DictationUpdate) async throws {
        try checkActive()
        guard phase == .idle else { throw VeyFault.unavailable }
        phase = .starting
        do {
            let plan = try request()
            try checkActive()
            let authorized = await device.authorized()
            try checkActive()
            guard authorized else { throw VeyFault.permission }
            if let take {
                take.preparePCM(sampleRate: 16_000)
                guard !take.writeFailed else {
                    await take.finalize()
                    throw VeyFault.native("recording_storage")
                }
            }
            // The composer has a local destination. Start its microphone
            // concurrently with the upgrade. Other callers still wait for open.
            network.track(Task { [network, connection, route, opening] in
                do {
                    try network.check()
                    try await connection.open(plan, route: route)
                    opening.continuation.finish()
                } catch { opening.continuation.finish(throwing: error) }
            })
            if take == nil { try await wait(opening, seconds: plan.timeoutInterval) }
            let start = Task { [gate, device] in
                try gate.check()
                return try await device.start(inputRate: 16_000, outputRate: 24_000)
            }
            input = start
            let frames = try await withTaskCancellationHandler {
                try await start.value
            } onCancel: { start.cancel() }
            try checkActive()
            take?.setLiveState(.connecting)
            // At 16 kHz mono, 64 packets cover 6.4 s at the requested 100 ms
            // tap size, or 1.28 s at 20 ms. At most 2 MiB can queue for upload.
            let relay = DictationRelay(frames, take: take, bufferedPackets: 64) { [weak self, network] event in
                switch event {
                case .backlog:
                    network.invalidate()
                    await self?.disconnect(NetworkFault.overloaded)
                case .inputEnded(let error): await self?.inputEnded(error)
                }
            }
            capture = relay.capture
            onUpdate = update
            phase = .recording
            network.track(Task { [weak self, frames = relay.frames] in
                do { try await self?.send(frames, openTimeout: plan.timeoutInterval) }
                catch { await self?.transportFailed(error) }
            })
        } catch {
            if !(error is CancellationError) { failure = error }
            await close()
            throw error
        }
    }

    private func stopCapture() async {
        if let stopping { return await stopping.value }
        guard let input else { return }
        let stop = Task { [device, capture, take] in
            _ = await input.result
            await device.stop()
            await capture?.value
            await take?.finalize()
        }
        stopping = stop
        await stop.value
        self.input = nil
        capture = nil
    }

    func pauseCapture() async {
        guard phase == .recording || phase == .paused else { return }
        phase = .paused
        await stopCapture()
    }

    private func send(_ frames: MicrophoneFrames, openTimeout: Double) async throws {
        if take != nil { try await wait(opening, seconds: openTimeout) }
        try checkActive()
        network.track(Task { [weak self] in
            do { try await self?.read() } catch { await self?.transportFailed(error) }
        })
        for try await packet in frames {
            try checkActive()
            guard packet.count <= 32_000, packet.count.isMultiple(of: 2) else { throw VeyFault.malformed }
            if packet.isEmpty { continue }
            try await connection.sendAudio(packet)
            try checkActive()
            // URLSession resumes the socket before the upgrade completes.
            // Only a successful binary write establishes outbound streaming.
            if sentBytes == 0 { take?.setLiveState(.streaming) }
            sentBytes += packet.count
        }
        try checkActive()
        guard phase == .paused || phase == .finishing else { throw VeyFault.unavailable }
        // A long hold at the capture limit must remain discardable. One writer
        // serializes every control message behind the last PCM packet.
        let timer = Task { [resume] in
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(3))
                resume.continuation.yield(())
            }
        }
        defer { timer.cancel() }
        for await _ in resume.stream {
            try checkActive()
            if phase == .paused { try await connection.send(#"{"type":"KeepAlive"}"#) }
        }
        try checkActive()
        guard phase == .finishing, sentBytes > 0 else { throw VeyFault.native("no_recording") }
        requestedClose = true
        try await connection.send(#"{"type":"CloseStream"}"#)
        try checkActive()
        sentClose = true
        if receivedReceipt { completion.continuation.finish() }
    }

    private func read() async throws {
        while true {
            try checkActive()
            let data = try await connection.next()
            try checkActive()
            guard data.count <= 512 * 1024 else { throw NetworkFault.tooLarge }
            let packet = try Native.object(data)
            guard packet["err_code"] == nil, packet["error"] == nil else { throw VeyFault.native("provider_error") }
            switch packet.string("type") {
            case "Results":
                let previous = transcript.text
                try transcript.accept(packet)
                if previous != transcript.text { await publish(.interim(transcript.text)) }
            case "Metadata":
                guard requestedClose else { throw NetworkFault.response }
                try transcript.validateReceipt(packet, sentBytes: sentBytes)
                receivedReceipt = true
                // A response can race send() returning. Require both successes.
                if sentClose { completion.continuation.finish() }
                return
            case "SpeechStarted", "UtteranceEnd": continue
            case "Error": throw VeyFault.native("provider_error")
            default: throw NetworkFault.response
            }
        }
    }

    private func publish(_ event: DictationEvent) async {
        await MainActor.run { [gate, network, onUpdate] in
            guard (try? gate.check()) != nil else { return }
            if case .interim = event, (try? network.check()) == nil { return }
            onUpdate?(event)
        }
    }

    private func closeNetwork() -> Task<Void, Never> {
        if let networkClose { return networkClose }
        let task = Task { [connection, failed = failure != nil] in
            await connection.close(event: nil, failed: failed)
        }
        networkClose = task
        return task
    }

    private func transportFailed(_ error: Error) async {
        guard (try? network.check()) != nil else { return }
        await disconnect(error)
    }

    private func disconnect(_ error: Error) async {
        guard failure == nil, (try? gate.check()) != nil else { return }
        let issue = error is CancellationError ? NetworkFault.response : error
        failure = issue
        completion.continuation.finish(throwing: issue)
        guard let take else {
            // The original streaming-only owner observes errors immediately.
            // Deliver from a live task so it can distinguish a real failure
            // from user cancellation, then let that owner close the socket.
            if phase != .finishing { await publish(.failed(issue)) }
            return
        }
        // With a local take, finish() reports the error after the owner saves
        // the WAV. Never stop recording or retry upstream on a radio failure.
        network.invalidate()
        take.setLiveState(.disconnected)
        opening.continuation.finish(throwing: issue)
        resume.continuation.finish()
        _ = closeNetwork()
    }

    private func inputEnded(_ error: Error?) async {
        guard (try? gate.check()) != nil, error != nil || phase == .recording else { return }
        // An actual device interruption is terminal, including after a prior
        // network failure. Never wait for the pump from its own callback.
        let issue = error is CancellationError ? VeyFault.unavailable : (error ?? VeyFault.unavailable)
        take?.markIncomplete()
        await disconnect(issue)
        Task { await self.stopCapture() }
        if phase != .finishing { await publish(.failed(issue)) }
    }

    func finish() async throws -> String? {
        try gate.check()
        try Task.checkCancellation()
        guard phase == .recording || phase == .paused else { throw VeyFault.unavailable }
        phase = .finishing
        do {
            await stopCapture()
            try checkActive()
            resume.continuation.finish()
            try await wait(completion, seconds: min(5, max(0.1, route.timeout)))
            guard sentClose, receivedReceipt else { throw NetworkFault.response }
            return transcript.confirmed
        } catch {
            if !(error is CancellationError) { await disconnect(error) }
            await close()
            throw error
        }
    }

    func close() async {
        if let closing { return await closing.value }
        phase = .closed
        invalidate()
        input?.cancel()
        resume.continuation.finish()
        onUpdate = nil
        let socket = closeNetwork()
        let shutdown = Task {
            await stopCapture()
            await socket.value
        }
        closing = shutdown
        await shutdown.value
    }
}
