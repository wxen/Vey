// SPDX-License-Identifier: MIT
import Foundation

private struct Check: Error {
    let line: Int
}

private func require(_ result: Bool, line: Int = #line) throws {
    if !result { throw Check(line: line) }
}

private actor SilentDevice: LiveAudioDevice {
    private let allowed: Bool
    private var output: MicrophoneFrames.Continuation?
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var played = 0
    private(set) var flushed = 0
    private(set) var packetCount = 0
    init(allowed: Bool) { self.allowed = allowed }
    func authorized() -> Bool { allowed }

    func start(inputRate: Int, outputRate: Int) throws -> MicrophoneFrames {
        try require(inputRate == 24_000 && outputRate == 24_000 && starts == 0 && stops == 0)
        let stream = MicrophoneFrames.makeStream(bufferingPolicy: .bufferingNewest(5))
        starts += 1
        output = stream.continuation
        return stream.stream
    }

    func submitSilence(_ size: Int = 960) throws {
        guard [960, 4_800, 4_096].contains(size), let output,
            case .enqueued = output.yield(Data(count: size))
        else {
            throw Check(line: #line)
        }
        packetCount += 1
    }

    func play(_ bytes: Data) throws {
        try require(output != nil && !bytes.isEmpty && bytes.count.isMultiple(of: 2))
        try require(bytes.allSatisfy { $0 == 0 })
        played += bytes.count
        try require(played <= 4800)
    }

    func flush() { flushed += 1 }
    func stop() {
        output?.finish()
        output = nil
        stops += 1
    }
}

// Keep the production LiveSocket actor and observe only aggregate frame counts.
private actor ObservingSocket: LiveTransport {
    private let socket = LiveSocket()
    private var token = ""
    private(set) var hello = 0
    private(set) var inputs = 0
    private(set) var closed = 0
    private(set) var requestedClose = false
    private(set) var failed = false
    private(set) var frames = 0

    func open(_ request: URLRequest, route: ServiceRoute) async throws {
        guard let trust = LoopbackWire.trust else { throw Check(line: #line) }
        try require(request.url?.absoluteString == "wss://127.0.0.1:\(trust.port)/v1/live/sessions")
        try require(request.httpMethod == "GET" && request.httpBody == nil)
        let header = request.value(forHTTPHeaderField: "Authorization")
        try require(header == (route.apiKey.isEmpty ? nil : "Bearer " + route.apiKey))
        token = route.apiKey
        try await socket.open(request, route: route)
    }

    func send(_ text: String) async throws {
        try require(token.isEmpty || !text.contains(token))
        let data = try Native.object(Data(text.utf8))
        switch data.string("type") {
        case "session.start":
            try require(hello == 0 && inputs == 0)
            let session = data.object("session")
            try require(session.object("delegation").string("type") == "client")
            let audio = session.object("audio")
            try require(audio.object("format").string("type") == "audio/pcm")
            try require(audio.object("format").integer("rate") == 24_000)
            try require(audio.object("output").string("voice") == "marin")
            try await socket.send(text)
            hello += 1
        case "session.input_audio.append":
            try require(hello == 1 && data.count == 2)
            guard let pcm = Data(base64Encoded: data.string("audio")) else { throw Check(line: #line) }
            try require([960, 4_800, 4_096].contains(pcm.count) && pcm.allSatisfy { $0 == 0 })
            try await socket.send(text)
            inputs += 1
        default: throw Check(line: #line)
        }
    }

    func next() async throws -> Data {
        let packet = try await socket.next()
        frames += 1
        return packet
    }

    nonisolated func prepareToClose() { socket.prepareToClose() }

    func close(event: String?, failed: Bool) async {
        closed += 1
        if let event {
            requestedClose = event == #"{"type":"session.close"}"#
        }
        self.failed = failed
        await socket.close(event: event, failed: failed)
        token = ""
    }
}

@main
private struct Interop {
    @MainActor
    static func eventually(_ condition: () async -> Bool, line: Int = #line) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !(await condition()) {
            try require(ContinuousClock.now < deadline, line: line)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @MainActor
    static func execute(_ mode: String, _ trust: LocalTrust, _ token: String) async throws {
        let rejected = [
            "bad-root", "bad-host", "bad-model", "bad-token", "missing-token",
            "early-close", "overflow", "late-start", "denied",
        ].contains(mode)
        let device = SilentDevice(allowed: mode != "denied")
        let socket = ObservingSocket()
        let call = LiveCall(makeAudio: { device }, makeTransport: { socket })
        defer { call.stop() }
        let route = ServiceRoute(
            id: "loopback", provider: "openai-live", model: mode == "bad-model" ? "wrong" : "vey-local",
            baseURL: "https://127.0.0.1:\(trust.port)/v1",
            apiKey: mode == "missing-token" ? "" : token, timeout: 5)
        let traffic = MemoryTraffic.shared

        if mode == "close-handshake" || mode == "busy" {
            // Test the application close handshake directly in addition to
            // LiveCall.stop(), which prioritizes prompt local cancellation.
            let plan = try LiveCodec.plan(route)
            let channel = LiveSocket()
            try await channel.open(plan.request, route: route)
            do {
                try await channel.send(plan.initial)
                let initial = try await channel.next()
                let first = try LiveCodec.decode(route.provider, data: initial, duringSetup: true)
                try require(first.ready && !first.done && first.kind == "session.started")
                if mode == "busy" {
                    // The bridge has one call slot. Reject the second real
                    // WebSocket before it is allowed to feed any audio.
                    var failure: Error?
                    do { try await call.start(route: route) } catch { failure = error }
                    guard let failure, !(failure is Check), !(failure is CancellationError) else {
                        throw Check(line: #line)
                    }
                    try require(call.status == "failed" && call.transcript.isEmpty)
                    try require(await device.starts == 0)
                    try require(await socket.inputs == 0)
                    try require(await socket.frames == 0)
                    try require(await socket.hello == 0)
                    try require(await socket.closed == 1)
                    try require(await traffic.code == 429 || trust.snapshot.status == 429)
                }
                try await channel.send(LiveCodec.encode(route.provider, action: "close"))
                let payload = try await channel.next()
                let final = try LiveCodec.decode(route.provider, data: payload)
                try require(final.done && !final.ready && final.kind == "session.closed")
            } catch {
                await channel.close(event: nil, failed: true)
                throw error
            }
            await channel.close(event: nil, failed: false)
            try require(trust.snapshot.verified > 0 && trust.snapshot.redirects == 0)
            try require(await traffic.code == 101)
            let expected = mode == "busy" ? 2 : 1
            try require(await traffic.leases == expected)
            try require(await traffic.releases == expected)
            try require(await device.starts == 0)
            return
        }
        if mode == "cancel-setup" {
            let startup = Task { try await call.start(route: route) }
            try await eventually { await socket.hello == 1 }
            try require(call.status == "connecting")
            try require(await device.starts == 0)
            startup.cancel()
            do { try await startup.value; throw Check(line: #line) } catch is CancellationError {}
            try require(call.status == "idle")
            try require(await device.starts == 0)
            try require(await socket.requestedClose == false)
        } else if rejected {
            var failure: Error?
            do { try await call.start(route: route) } catch { failure = error }
            guard let failure, !(failure is Check), !(failure is CancellationError) else {
                throw Check(line: #line)
            }
            try require(call.status == "failed" && call.transcript.isEmpty)
            try require(await device.starts == 0)
            try require(await socket.inputs == 0)
            try require(await socket.requestedClose == false)
            switch mode {
            case "bad-root", "bad-host":
                try require(trust.snapshot.rejected > 0 && trust.snapshot.verified == 0)
                try require(await socket.hello == 0)
            case "late-start":
                try require((failure as? URLError)?.code == .timedOut)
            case "bad-model":
                try require((failure as? VeyFault) == .native("provider_error"))
            case "bad-token", "missing-token":
                let code = await traffic.code
                try require(code == 401 || trust.snapshot.status == 401)
                try require(await socket.frames == 0)
                try require(await socket.hello == 0)
            case "early-close", "overflow":
                try require((failure as? NetworkFault) == .response)
                try require(await socket.frames == (mode == "overflow" ? 16 : 1))
            case "denied":
                try require((failure as? VeyFault) == .permission)
                try require(await traffic.leases == 0)
                try require(await socket.closed == 0)
                try require(trust.snapshot.verified == 0)
                return
            default: throw Check(line: #line)
            }
        } else {
            try await call.start(route: route)
            try require(call.status == "active" && call.imageTicket == nil)
            try require(await device.starts == 1)
            try require(await socket.hello == 1)
            switch mode {
            case "roundtrip", "no-ack", "partial-stop", "tap-roundtrip", "unaligned":
                let size = mode == "tap-roundtrip" ? 4_800 : (mode == "unaligned" ? 4_096 : 960)
                let count = mode == "partial-stop" ? 8 : (24_000 + size - 1) / size
                for i in 0..<count {
                    try require(call.status == "active")
                    if i * size < 24_000 {
                        try require(call.transcript.isEmpty)
                        try require(await device.played == 0)
                    }
                    try await device.submitSilence(size)
                    try await Task.sleep(for: .milliseconds(size / 48))
                }
                try await eventually { await socket.inputs == count }
                if mode != "partial-stop" {
                    try await eventually {
                        let bytes = await device.played
                        return bytes == 4_800 && call.transcript == "Sample question\nSample answer"
                    }
                    try require(await socket.frames == 4)
                } else {
                    try await Task.sleep(for: .milliseconds(100))
                    try require(call.transcript.isEmpty)
                    try require(await device.played == 0)
                }
                try require(call.status == "active")
                call.stop()
                call.stop()
            case "server-close":
                try await device.submitSilence()
                try await eventually { call.status == "idle" }
                try require(call.transcript == "Ready\nHello there")
                try require(await device.flushed == 1)
                try require(await device.played == 960)
            case "bad-base64", "odd-pcm", "in-call-error", "bad-json":
                try await device.submitSilence()
                try await eventually { call.status == "failed" }
                try require(call.transcript.isEmpty)
                try require(await device.played == 0)
                try require(await socket.failed)
            default: throw Check(line: #line)
            }
            try require(await device.packetCount == socket.inputs)
        }

        try await eventually { await traffic.releases == 1 }
        try require(await traffic.leases == 1)
        try require(await socket.closed == 1)
        try require(await device.stops == 1)
        try require(trust.snapshot.redirects == 0)
        if mode != "bad-root" && mode != "bad-host" { try require(trust.snapshot.verified > 0) }
        if !rejected && mode != "cancel-setup" {
            // A server-initiated end must not trigger another close frame.
            try require(await socket.requestedClose == (mode != "server-close"))
            try require(await traffic.code == 101)
            try require(await traffic.bytesIn > 0)
            try require(await traffic.bytesOut > 0)
            if ["roundtrip", "tap-roundtrip", "unaligned", "partial-stop", "server-close", "no-ack"].contains(mode) {
                try require(call.status == "idle")
                try require(await traffic.failed == (mode == "no-ack"))
            }
        }
    }

    @MainActor
    static func main() async {
        guard let trust = LoopbackWire.trust, let token = ProcessInfo.processInfo.environment["VEY_TEST_TOKEN"],
            token.count == 43,
            token.utf8.allSatisfy({ c in
                (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 45 || c == 95
            })
        else { exit(2) }
        let mode = CommandLine.arguments[1]
        do {
            try await execute(mode, trust, token)
            print("PASS \(mode)")
        } catch {
            // Do not print Foundation error descriptions, requests or provider bodies.
            let line = (error as? Check)?.line ?? 0
            let failure = (error as NSError).code
            let snapshot = trust.snapshot
            let counts = "verified=\(snapshot.verified) rejected=\(snapshot.rejected)"
            print("FAIL \(mode) line=\(line) code=\(failure) \(counts) http=\(snapshot.status)")
            exit(1)
        }
    }
}
