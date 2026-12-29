// SPDX-License-Identifier: MIT
import Foundation

/// Deepgram Flux transmits mono 16 kHz PCM16 in 80 ms chunks. Flush the last
/// partial chunk without adding silence or rewriting recorded samples.
struct FluxFrames {
    static let bytesPerFrame = 2_560
    private var buffer = Data()

    mutating func append(_ data: Data) throws -> [Data] {
        guard data.count <= 32_000 && data.count % 2 == 0 else { throw VeyFault.malformed }
        buffer.append(data)
        var frames: [Data] = []
        while buffer.count >= Self.bytesPerFrame {
            frames.append(Data(buffer.prefix(Self.bytesPerFrame)))
            buffer.removeFirst(Self.bytesPerFrame)
        }
        return frames
    }

    mutating func flush() -> Data {
        defer { buffer = Data() }
        return buffer
    }
}

/// A TurnInfo update replaces the tentative text of that turn. A resumed turn
/// must not append a second copy of a previously suggested ending.
struct FluxTranscript {
    private var words = [Int: String]()
    private var committed = Set<Int>()
    private var sequence = -1
    private var byteCount = 0
    private(set) var text = ""

    mutating func accept(_ packet: Object) throws -> Bool {
        let type = packet.string("type")
        if type == "Error" { throw VeyFault.native("provider_error") }
        if let value = packet["sequence_id"] as? Int {
            guard value > sequence else { return false }
            sequence = value
        }
        if type == "Warning" {
            return packet.string("code") == "FORCE_END_TURN_NO_ACTIVE_TURN"
        }
        guard type == "TurnInfo" else { return false }
        guard let index = packet["turn_index"] as? Int, (0..<1024).contains(index) else {
            throw NetworkFault.response
        }
        guard !committed.contains(index) else { return false }
        let value = try Native.provider(["op": "parse", "provider": "deepgram", "data": packet])
        let next = value.string("text").trimmingCharacters(in: .whitespacesAndNewlines)
        if !next.isEmpty {
            byteCount -= words[index]?.utf8.count ?? 0
            byteCount += next.utf8.count
            guard byteCount <= 65_536 else { throw NetworkFault.tooLarge }
            words[index] = next
            text = words.keys.sorted().compactMap { words[$0] }.joined(separator: " ")
        }
        if value.flag("final") { committed.insert(index) }
        return value.flag("final") && packet.string("trigger") != "model"
    }
}

/// Drain the microphone independently of WebSocket backpressure. Revoking
/// network access cancels the reader of frames, never the writer of the WAV.
/// Both streaming sources stop the device and await capture before finalizing.
struct DictationRelay {
    enum Event: Sendable {
        case backlog
        case inputEnded(Error?)
    }

    let frames: MicrophoneFrames
    let capture: Task<Void, Never>?

    init(
        _ input: MicrophoneFrames, take: DictationTake?, bufferedPackets: Int = 16,
        report: @escaping @Sendable (Event) async -> Void
    ) {
        guard let take else {
            frames = input
            capture = nil
            return
        }
        let relay = MicrophoneFrames.makeStream(bufferingPolicy: .bufferingOldest(bufferedPackets))
        capture = Task {
            do {
                for try await packet in input {
                    guard packet.count <= 32_000, packet.count.isMultiple(of: 2) else {
                        take.markIncomplete()
                        throw VeyFault.malformed
                    }
                    take.appendPCM16(packet)
                    if case .dropped = relay.continuation.yield(packet) {
                        relay.continuation.finish(throwing: NetworkFault.overloaded)
                        await report(.backlog)
                    }
                }
                relay.continuation.finish()
                await report(.inputEnded(nil))
            } catch {
                if error as? NetworkFault == .overloaded { take.markIncomplete() }
                relay.continuation.finish(throwing: error)
                await report(.inputEnded(error))
            }
        }
        frames = relay.stream
    }
}

actor FluxSpeech: DictationSource {
    private nonisolated let gate = DictationGate()
    private let resume = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var paused = false
    private let route: ServiceRoute
    private let locale: String
    private let take: DictationTake?
    private let device: any LiveAudioDevice
    private let connection: any BinaryInputTransport
    private let completion = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var sender: Task<Void, Never>?
    private var receiver: Task<Void, Never>?
    private var capture: Task<Void, Never>?
    private var stopping: Task<Void, Never>?
    private var onUpdate: DictationUpdate?
    private var transcript = FluxTranscript()
    private var finishing = false
    private var waitingForFinal = false
    private var receivedFinal = false
    private var closed = false
    private var failed = false
    private var connected = false
    private var connectionIssue: Error?
    private var networkCleanup: Task<Void, Never>?

    init(
        route: ServiceRoute, locale: String, take: DictationTake? = nil,
        device: (any LiveAudioDevice)? = nil,
        transport: any BinaryInputTransport = LiveSocket()
    ) {
        var selected = route
        if take != nil { selected.directOnProxyAuth = false }
        self.route = selected
        self.locale = locale
        self.take = take
        self.device = device ?? SystemLiveAudio(inputOnly: true, allowHaptics: take != nil)
        self.connection = transport
    }

    nonisolated func invalidate() { gate.invalidate() }

    private func checkActive() throws {
        try gate.check()
        try Task.checkCancellation()
        if closed { throw CancellationError() }
    }

    private func request() throws -> URLRequest {
        guard route.provider == "deepgram", route.model.hasPrefix("flux-") else { throw VeyFault.config }
        var args: Object = [
            "op": "request", "provider": "deepgram", "model": route.model,
            "stream": true, "sampleRate": 16_000, "apiKey": route.apiKey,
            "baseURL": route.baseURL,
        ]
        if route.model.hasPrefix("flux-general-multi"), locale != "auto" {
            let tag = locale.replacingOccurrences(of: "_", with: "-")
            if tag.hasPrefix("zh") {
                args["language"] = tag == "zh-HK" ? "zh-HK" : "zh-CN"
            } else if let primary = tag.split(separator: "-").first {
                args["language"] = primary.lowercased()
            }
        }
        let packet = try Native.provider(args)
        let request = try Native.request(packet, for: route)
        guard request.url?.scheme == "wss", packet.integer("inputRate") == 16_000,
            packet.string("encoding") == "pcm_s16le_mono"
        else { throw VeyFault.config }
        return request
    }

    func start(update: @escaping DictationUpdate) async throws {
        try checkActive()
        let plan = try request()
        guard await device.authorized() else { throw VeyFault.permission }
        try checkActive()
        try await connection.open(plan, route: route)
        try checkActive()
        let socket = connection
        let timeout = min(20.0, max(5.0, route.timeout))
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                let first = try await socket.next()
                guard try Native.object(first).string("type") == "Connected" else {
                    throw VeyFault.native("provider_error")
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            _ = try await group.next()
        }
        try checkActive()
        connected = true
        take?.preparePCM(sampleRate: 16_000)
        let input: MicrophoneFrames
        do {
            try checkActive()
            input = try await device.start(inputRate: 16_000, outputRate: 24_000)
            try checkActive()
        } catch {
            await device.stop()
            await take?.finalize()
            throw error
        }
        take?.setLiveState(.streaming)
        let relay = DictationRelay(input, take: take) { [weak self] event in
            switch event {
            case .backlog: await self?.transferFailed(NetworkFault.overloaded)
            case .inputEnded(let error): await self?.inputEnded(error)
            }
        }
        capture = relay.capture
        let frames = relay.frames
        onUpdate = update
        sender = Task { [weak self] in
            do { try await self?.send(frames) } catch { await self?.transferFailed(error) }
        }
        receiver = Task { [weak self] in
            do { try await self?.read() } catch { await self?.transferFailed(error) }
        }
        if let sender { gate.track(sender) }
        if let receiver { gate.track(receiver) }
    }

    private func stopCapture() async {
        guard let take else {
            await device.stop()
            return
        }
        if let stopping { return await stopping.value }
        // Revocation cancels the network tasks synchronously. The local pump
        // must instead drain the bounded input before the file is finalized.
        let task = Task { [device, capture] in
            await device.stop()
            await capture?.value
            await take.finalize()
        }
        stopping = task
        await task.value
        capture = nil
    }

    private func send(_ frames: MicrophoneFrames) async throws {
        var chunks = FluxFrames()
        for try await packet in frames {
            try checkActive()
            for bytes in try chunks.append(packet) {
                try checkActive()
                try await connection.sendAudio(bytes)
            }
        }
        try checkActive()
        if paused && !finishing {
            for await _ in resume.stream { break }
            try checkActive()
        }
        guard finishing else { throw VeyFault.unavailable }
        let final = chunks.flush()
        if !final.isEmpty { try await connection.sendAudio(final) }
        try checkActive()
        waitingForFinal = true
        try await connection.send(#"{"type":"ForceEndTurn"}"#)
    }

    private func read() async throws {
        while !closed {
            try checkActive()
            let data = try await connection.next()
            try checkActive()
            guard data.count <= 512 * 1024 else { throw NetworkFault.tooLarge }
            let previous = transcript.text
            let end = try transcript.accept(Native.object(data))
            if transcript.text != previous { await onUpdate?(.interim(transcript.text)) }
            if end && waitingForFinal {
                receivedFinal = true
                completion.continuation.yield(())
                completion.continuation.finish()
                return
            }
        }
    }

    /// A network outage ends only the transport of a composer take. The same
    /// microphone can finish its local WAV without waiting on the failed socket.
    private func transferFailed(_ error: Error) async {
        guard !closed, !failed, !receivedFinal, connectionIssue == nil,
              (try? gate.check()) != nil else { return }
        let problem = error is CancellationError ? NetworkFault.response : error
        guard let take else { await fail(problem); return }
        connectionIssue = problem
        take.setLiveState(.disconnected)
        sender?.cancel()
        receiver?.cancel()
        completion.continuation.finish(throwing: problem)
        networkCleanup = Task { [connection] in await connection.close(event: nil, failed: true) }
    }

    private func inputEnded(_ error: Error?) async {
        guard !closed, !paused, !finishing, (try? gate.check()) != nil else { return }
        await fail(error ?? VeyFault.unavailable)
    }

    private func fail(_ error: Error) async {
        guard !closed, !failed, !receivedFinal else { return }
        failed = true
        completion.continuation.finish(throwing: error)
        if !finishing { await onUpdate?(.failed(error)) }
    }

    func pauseCapture() async {
        guard !closed, !finishing else { return }
        paused = true
        await stopCapture()
    }

    func finish() async throws -> String? {
        try checkActive()
        guard connected, !finishing else { throw VeyFault.unavailable }
        finishing = true
        resume.continuation.yield(())
        resume.continuation.finish()
        await stopCapture()
        try checkActive()
        if let connectionIssue { throw connectionIssue }
        let signal = completion.stream
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for try await _ in signal { return }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            _ = try await group.next()
        }
        try checkActive()
        return transcript.text
    }

    func close() async {
        guard !closed else {
            await stopping?.value
            return
        }
        closed = true
        gate.invalidate()
        resume.continuation.finish()
        onUpdate = nil
        sender?.cancel()
        sender = nil
        completion.continuation.finish()
        await stopCapture()
        if let networkCleanup { await networkCleanup.value }
        else {
            await connection.close(
                event: connected && finishing && receivedFinal ? #"{"type":"CloseStream"}"# : nil, failed: failed)
        }
        receiver?.cancel()
        receiver = nil
    }
}
