// SPDX-License-Identifier: MIT
import Foundation

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

private func check(_ pass: Bool, line: Int = #line) throws {
    if !pass { throw CheckFailure(description: "Media check failed at line \(line)") }
}

private func expectFailure(_ work: () async throws -> Void, line: Int = #line) async throws {
    do { try await work() } catch { return }
    throw CheckFailure(description: "Media check expected an error at line \(line)")
}

private func bytes(_ object: Object) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}

private func route(_ provider: String, _ model: String) -> ServiceRoute {
    let base =
        provider.hasPrefix("google")
        ? "https://api.example/v1beta"
        : provider == "deepgram" ? "https://api.example" : "https://api.example/v1"
    return ServiceRoute(
        id: provider, provider: provider, model: model,
        baseURL: base, apiKey: "fixture-credential")
}

private actor MockHTTP: MediaTransport {
    private var responses: [(Int, Data)]
    private let failure: Error?
    private let expectedHost: String
    private(set) var requests = [URLRequest]()
    private(set) var waits = [Int]()

    init(_ data: [(Int, Data)], failure: Error? = nil, expectedHost: String = "api.example") {
        self.expectedHost = expectedHost
        responses = data
        self.failure = failure
    }

    func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, url.host == expectedHost, route.accepts(url) else {
            throw CheckFailure(description: "Unexpected route")
        }
        requests.append(request)
        if let failure { throw failure }
        guard !responses.isEmpty else { throw CheckFailure(description: "Unexpected additional request") }
        let (status, content) = responses.removeFirst()
        guard
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: nil)
        else { throw NetworkFault.response }
        return (content, response)
    }

    func wait(seconds: Int) { waits.append(seconds) }
}

private actor MockSocket: LiveTransport {
    private var pipe = AsyncThrowingStream<Data, Error>.makeStream()
    private(set) var opened = false
    private(set) var closed = false
    private(set) var final: String?
    private(set) var sent = [String]()

    func open(_ request: URLRequest, route: ServiceRoute) throws {
        guard let url = request.url, url.scheme == "wss", route.accepts(url) else {
            throw NetworkFault.originMismatch
        }
        opened = true
    }

    func send(_ text: String) throws {
        guard !closed, !text.contains("fixture-credential") else { throw NetworkFault.response }
        sent.append(text)
    }

    func feed(_ json: String) { pipe.continuation.yield(Data(json.utf8)) }

    func next() async throws -> Data {
        var iter = pipe.stream.makeAsyncIterator()
        guard let data = try await iter.next() else { throw CancellationError() }
        return data
    }

    func close(event: String?, failed: Bool) {
        final = event
        closed = true
        pipe.continuation.finish()
    }
}

private actor MockAudio: LiveAudioDevice {
    let allowed: Bool
    private var microphone: MicrophoneFrames.Continuation?
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var flushes = 0
    private(set) var receivedBytes = 0
    private(set) var inputRate = 0

    init(allowed: Bool = true) { self.allowed = allowed }
    func authorized() -> Bool { allowed }

    func start(inputRate: Int, outputRate: Int) throws -> MicrophoneFrames {
        guard outputRate == 24_000 else { throw NetworkFault.response }
        let pair = MicrophoneFrames.makeStream()
        microphone = pair.continuation
        self.inputRate = inputRate
        starts += 1
        return pair.stream
    }
    func inject(_ marker: Data) { microphone?.yield(marker) }
    func play(_ bytes: Data) { receivedBytes += bytes.count }
    func flush() { flushes += 1 }
    func stop() {
        microphone?.finish()
        microphone = nil
        stops += 1
    }
}

private final class SocketSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [MockSocket]
    init(_ values: [MockSocket]) { self.values = values }
    func next() -> any LiveTransport {
        lock.lock()
        defer { lock.unlock() }
        return values.removeFirst()
    }
}

@main
private struct Checks {
    @MainActor
    static func eventually(_ condition: () async -> Bool, line: Int = #line) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !(await condition()) {
            try check(ContinuousClock.now < deadline, line: line)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    static func media() async throws {
        // Inert format fixtures only. No model calls, audio rendering or camera access.
        let testImage = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let imageReply = try bytes(["data": [["b64_json": testImage.base64EncodedString()]]])
        let imageRoute = route("openai-image", "gpt-image-2.6-sunburst")
        let images = MockHTTP([(200, imageReply), (200, imageReply), (429, Data())])
        let imageClient = MediaClient(route: imageRoute, transport: images)
        try check(try await imageClient.image("test", input: nil) == testImage)
        try check(try await imageClient.image("test", input: testImage) == testImage)
        await expectFailureForImage(imageClient)
        let requests = await images.requests
        try check(requests.count == 3)
        try check(requests[0].url?.path == "/v1/images/generations")
        try check(requests[1].url?.path == "/v1/images/edits")
        let edit = try Native.object(requests[1].httpBody!)
        try check(edit.objects("images").count == 1 && edit["store"] as? Bool == false)
        try check(requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer fixture-credential")
        try check(
            String(decoding: requests[1].httpBody!, as: UTF8.self).contains("fixture-credential") == false)
        try await expectFailure { _ = try await imageClient.image("bad", input: Data("text".utf8)) }
        try check(await images.requests.count == 3)

        let mp4Header = Data([0, 0, 0, 16]) + Data("ftypisom1234".utf8)
        let videoRoute = route("google-video", "gemini-omni-1.2-flash")
        let inline = try bytes(["output_video": ["data": mp4Header.base64EncodedString()]])
        let media = MockHTTP([(200, inline)])
        let videoClient = MediaClient(route: videoRoute, transport: media)
        try check(try await videoClient.video("test", hosted: false) == mp4Header)
        let clip: Object = ["type": "video", "mime_type": "video/mp4", "data": mp4Header.base64EncodedString()]
        let steps: [Object] = [
            ["type": "user_input", "content": [["type": "video", "data": "invalid"]]],
            ["type": "model_output", "content": [clip]],
        ]
        let raw = MockHTTP([(200, try bytes(["steps": steps]))])
        try check(
            try await MediaClient(route: videoRoute, transport: raw).video("test", hosted: false) == mp4Header)
        let inlineRequest = await media.requests[0]
        try check(try Native.object(inlineRequest.httpBody!)["store"] as? Bool == false)
        let location = try bytes(["output_video": ["uri": "https://api.example/v1beta/files/asset-1"]])
        let processing = try bytes(["name": "files/asset-1", "state": "PROCESSING"])
        let ready = try bytes(["name": "files/asset-1", "state": "ACTIVE"])
        let remote = MockHTTP([
            (200, location), (503, Data()), (200, processing), (200, ready), (200, mp4Header),
        ])
        try check(
            try await MediaClient(route: videoRoute, transport: remote).video("test", hosted: true) == mp4Header
        )
        let polling = await remote.requests
        try check(polling.count == 5 && polling.filter { $0.httpMethod == "POST" }.count == 1)
        try check(
            polling.last?.url?.absoluteString == "https://api.example/v1beta/files/asset-1:download?alt=media")
        try check(await remote.waits == [1, 2, 4])
        let blocked = MockHTTP([(200, location)])
        try await expectFailure {
            _ = try await MediaClient(route: videoRoute, transport: blocked).video("test", hosted: false)
        }
        try check(await blocked.requests.count == 1)
        for uri in [
            "https://other.example/v1beta/files/asset", "files/../escape", "files/%2e%2e", "files/x?key=y",
        ] {
            let fixture = MockHTTP([(200, try bytes(["output_video": ["uri": uri]]))])
            try await expectFailure {
                _ = try await MediaClient(route: videoRoute, transport: fixture).video("test", hosted: true)
            }
            try check(await fixture.requests.count == 1)
        }
        let veoRoute = route("google-video", "veo-3.1-generate-001")
        let operation = "models/veo-3.1-generate-001/operations/op-7"
        let output = try bytes([
            "name": operation, "done": true,
            "response": ["generateVideoResponse": ["generatedSamples": [["video": ["uri": "files/asset-1"]]]]],
        ])
        let veo = MockHTTP([
            (200, try bytes(["name": operation])), (200, output), (200, ready), (200, mp4Header),
        ])
        try check(
            try await MediaClient(route: veoRoute, transport: veo).video("test", hosted: false) == mp4Header)
        try check(await veo.requests.count == 4)

        let voice = route("elevenlabs", "eleven_v4")
        let id3 = Data("ID3fixture-marker".utf8)
        let speech = MockHTTP([(200, id3), (200, Data("invalid".utf8))])
        let tts = MediaClient(route: voice, transport: speech)
        try check(try await tts.speak("test") == id3)
        try await expectFailure { _ = try await tts.speak("test") }
        let voiceRequest = await speech.requests[0]
        try check(voiceRequest.value(forHTTPHeaderField: "xi-api-key") == "fixture-credential")
        try await transcription(mp4Header)
    }

    static func transcription(_ mp4Header: Data) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: file) }
        try mp4Header.write(to: file, options: .withoutOverwriting)
        func reply(_ alternative: Object) throws -> Data {
            try bytes(["results": ["channels": [["alternatives": [alternative]]]]])
        }
        let result = try reply(["transcript": " 京都 "])
        let nova = route("deepgram", "nova-3")
        let upload = MockHTTP([(200, result)])
        let transcriber = MediaClient(route: nova, transport: upload)
        try check(try await transcriber.transcribe(file) == "京都")
        let uploaded = await upload.requests[0]
        try check(uploaded.url?.query == "model=nova-3&detect_language=true&smart_format=true")
        try check(uploaded.value(forHTTPHeaderField: "Content-Type") == "audio/mp4")
        try check(uploaded.httpBody == mp4Header)
        try await expectFailure {
            _ = try await transcriber.transcribe(URL(string: "https://other.example/voice")!)
        }
        try check(await upload.requests.count == 1)

        let languages: [(String, String, String?)] = [
            ("nova-3", "zh-CN", "zh-CN"), ("nova-3", "zh-HK", "zh-HK"),
            ("nova-3", "en-US", "en-US"), ("nova-3", "ja-JP", "ja"),
            ("nova-3-general", "ja_JP", "ja"), ("nova-2", "zh-CN", "zh-CN"),
            ("nova-2-general", "zh-HK", "zh-HK"), ("nova-3", "auto", nil),
            ("nova-3-medical", "ja-JP", nil), ("nova-2-meeting", "zh-CN", nil),
            ("whisper-local", "zh-CN", nil), ("custom", "en-US", nil),
            ("nova-3", "en-US&detect_language=true", nil),
        ]
        for (model, locale, expected) in languages {
            try check(MediaEngine.transcriptionLanguage(model: model, language: locale) == expected)
            let http = MockHTTP([(200, result)])
            let client = MediaClient(route: route("deepgram", model), transport: http)
            try check(try await client.transcribe(file, language: locale) == "京都")
            let requests = await http.requests
            try check(requests.count == 1)
            let request = requests[0]
            let parameter = expected.map { "language=\($0)" } ?? "detect_language=true"
            let url = "https://api.example/v1/listen?model=\(model)&\(parameter)&smart_format=true"
            try check(request.url?.absoluteString == url)
            try check(request.httpMethod == "POST" && request.httpBody == mp4Header)
            try check(request.value(forHTTPHeaderField: "Authorization") == "Token fixture-credential")
        }
        let blocked = MockHTTP([])
        let flux = MediaClient(route: route("deepgram", "flux-general-multi"), transport: blocked)
        try await expectFailure { _ = try await flux.transcribe(file, language: "ja-JP") }
        try check(await blocked.requests.isEmpty)

        func reject<E: Error & Equatable>(
            _ http: MockHTTP, _ expected: E, on endpoint: ServiceRoute? = nil, line: Int = #line
        ) async throws {
            let client = MediaClient(route: endpoint ?? nova, transport: http)
            do {
                _ = try await client.transcribe(file, language: "zh-CN")
                throw CheckFailure(description: "Expected transcription failure at line \(line)")
            } catch let error as E {
                try check(error == expected, line: line)
            }
            try check(await http.requests.count == 1, line: line)
        }
        func companion(_ base: String, model: String = "whisper-local") -> ServiceRoute {
            ServiceRoute(id: "local-speech", provider: "deepgram", model: model,
                         baseURL: base, apiKey: "fixture-credential")
        }
        let local = companion("http://127.0.0.1:19647")
        try check(MediaEngine.localWhisperFile(local))
        try check(MediaEngine.localWhisperFile(companion("http://127.0.0.1:1024")))
        for root in ["http://127.0.0.1", "http://127.0.0.1:80", "https://127.0.0.1:19647",
                     "http://127.0.0.1:19647/relay", "http://127.0.0.1:19647?service=other",
                     "https://api.example", "https://127.0.0.1.example:19647"] {
            try check(!MediaEngine.localWhisperFile(companion(root)))
        }
        var proxied = local
        proxied.proxyID = "test"
        try check(!MediaEngine.localWhisperFile(proxied))
        let loop = "127.0.0.1"
        try await reject(MockHTTP([(422, Data())], expectedHost: loop), VeyFault.native("speech_empty"), on: local)
        try await reject(MockHTTP([], failure: NetworkFault.http(422), expectedHost: loop),
                         VeyFault.native("speech_empty"), on: local)
        try await reject(MockHTTP([(502, Data())], expectedHost: loop), NetworkFault.http(502), on: local)
        try await reject(MockHTTP([(422, Data())], expectedHost: loop), NetworkFault.http(422),
                         on: companion("http://127.0.0.1:19647", model: "nova-3"))
        try await reject(MockHTTP([(422, Data())]), NetworkFault.http(422), on: route("deepgram", "whisper-local"))
        try await reject(MockHTTP([(422, Data())]), NetworkFault.http(422))
        for blank in ["", " \n\u{3000}"] {
            let empty = try reply(["transcript": blank, "words": [], "confidence": 0])
            try await reject(MockHTTP([(200, empty)]), VeyFault.native("speech_empty"))
        }
        let empty = try reply(["transcript": ""])
        try await reject(MockHTTP([(200, empty)]), VeyFault.native("speech_empty"))
        let malformed: [Object] = [
            [:], ["transcript": NSNull()], ["transcript": "", "words": false],
            ["transcript": "", "words": [["word": "hello"]]],
        ]
        for invalid in malformed {
            try await reject(MockHTTP([(200, try reply(invalid))]), NetworkFault.response)
        }
        let wrongType = try reply(["transcript": 1])
        try await reject(MockHTTP([(200, wrongType)]), VeyFault.native("invalid_string"))
        let missing = try bytes(["results": ["channels": [["alternatives": []]]]])
        try await reject(MockHTTP([(200, missing)]), VeyFault.native("invalid_structure"))
        let stream = try bytes(["type": "TurnInfo", "transcript": "Unexpected stream"])
        try await reject(MockHTTP([(200, stream)]), NetworkFault.response)
        try await reject(MockHTTP([(200, Data())]), NetworkFault.response)
        let rejected = try bytes(["err_code": "INVALID_AUTH"])
        try await reject(MockHTTP([(200, rejected)]), VeyFault.native("provider_error"))
        try await reject(MockHTTP([(403, empty)]), NetworkFault.http(403))
        try await reject(MockHTTP([(429, empty)]), NetworkFault.http(429))
        try await reject(MockHTTP([], failure: VeyFault.permission), VeyFault.permission)
        try await reject(MockHTTP([], failure: URLError(.timedOut)), URLError(.timedOut))
    }

    static func expectFailureForImage(_ client: MediaClient) async {
        do {
            _ = try await client.image("test", input: nil)
            preconditionFailure("A 429 must propagate")
        } catch NetworkFault.http(429) {} catch { preconditionFailure("Unexpected image error") }
    }

    @MainActor
    static func live() async throws {
        let google = route("google-live", "gemini-live-duplex-1")
        let gpt = route("openai-live", "gpt-live-1.2")
        let denied = MockSocket()
        let noAccess = LiveCall(makeAudio: { MockAudio(allowed: false) }, makeTransport: { denied })
        try await expectFailure { try await noAccess.start(route: google) }
        try check(noAccess.status == "failed")
        try check(await denied.opened == false)
        let audio = MockAudio()
        let socket = MockSocket()
        let resumed = MockSocket()
        let sequence = SocketSequence([socket, resumed])
        let call = LiveCall(makeAudio: { audio }, makeTransport: { sequence.next() })
        let first = Task { try await call.start(route: google) }
        try await eventually { await socket.sent.count == 1 }
        try check(call.status == "connecting")
        try check(await audio.starts == 0)
        await socket.feed(#"{"event_type":"interaction.created","interaction_id":"test-session"}"#)
        try await first.value
        try check(call.status == "active")
        try check(await audio.inputRate == 16_000)
        await audio.inject(Data([1, 2, 3, 4]))
        try await eventually { await socket.sent.count == 2 }
        try check(await socket.sent.last?.contains("input.audio.append") == true)
        await socket.feed(#"{"event_type":"output.transcript.start","transcript_id":"x","source":"model"}"#)
        await socket.feed(
            #"{"event_type":"output.transcript.delta","transcript_id":"x","transcription_type":"interim","text":"draft"}"#
        )
        try await eventually { call.transcript == "draft" }
        await socket.feed(
            #"{"event_type":"output.transcript.delta","transcript_id":"x","transcription_type":"final","text":"final"}"#
        )
        await socket.feed(#"{"event_type":"output.audio.append","data":"AQIDBA=="}"#)
        await socket.feed(#"{"event_type":"output.interrupted"}"#)
        try await eventually { await audio.flushes == 1 }
        try check(call.transcript == "final")
        try check(await audio.receivedBytes == 4)
        // The only image fixture is a constant one-pixel PNG. Never present the system picker.
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let frame = try await LiveImages.shared.photo(png)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try png.write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let transferred = try await LiveImages.shared.photo(file: file)
        try check(transferred == frame)
        try await expectFailure {
            _ = try await LiveImages.shared.photo(file: URL(string: "https://other.example/frame")!)
        }
        try check(frame.count < 1_048_576 && frame.starts(with: [0xff, 0xd8, 0xff]))
        let local = try await LiveImages.shared.preview(frame)
        try check(local.width == 1 && local.height == 1)
        guard let ticket = call.imageTicket else { throw CheckFailure(description: "No image authorization") }
        try await expectFailure {
            try await call.sendJPEG(frame, ticket: LiveImageTicket(serviceID: ticket.serviceID))
        }
        try await expectFailure { try await call.sendJPEG(png, ticket: ticket) }
        try check(await socket.sent.count == 2)
        try await call.sendJPEG(frame, ticket: ticket)
        try await expectFailure { try await call.sendJPEG(frame, ticket: ticket) }
        try check(await socket.sent.count == 3)
        try check(await socket.sent[2].contains("input.video.append"))
        #if os(macOS)
            let bounds = LiveWindowPicker.dimensions(width: 1920, height: 1080, pixelScale: 2)
            try check(bounds?.width == 1536 && bounds?.height == 864)
            try check(LiveWindowPicker.dimensions(width: .infinity, height: 0, pixelScale: 1) == nil)
        #endif
        await socket.feed(#"{"event_type":"interaction.requires_reconnection"}"#)
        try await eventually { await resumed.sent.count == 1 }
        try check(await resumed.sent[0].contains("interaction.connect"))
        try check(await socket.final?.contains("interaction.disconnect") == true)
        await resumed.feed(#"{"event_type":"interaction.connected"}"#)
        try await eventually { call.status == "active" }
        try check(await audio.starts == 2)
        try check(call.imageTicket != ticket)
        try await expectFailure { try await call.sendJPEG(frame, ticket: ticket) }
        try check(await resumed.sent.count == 1)
        call.stop()
        try await eventually { await resumed.closed }
        try check(call.status == "idle")
        try check(await resumed.final?.contains("interaction.complete") == true)
        let openSocket = MockSocket()
        let openAudio = MockAudio()
        let open = LiveCall(makeAudio: { openAudio }, makeTransport: { openSocket })
        await openSocket.feed(#"{"type":"session.started"}"#)
        try await open.start(route: gpt)
        try check(await openAudio.inputRate == 24_000)
        try check(open.imageTicket == nil)
        try await expectFailure { try await open.sendJPEG(frame, ticket: ticket) }
        await openSocket.feed(#"{"type":"session.input_transcript.delta","delta":"User"}"#)
        await openSocket.feed(#"{"type":"session.output_transcript.delta","delta":"Reply"}"#)
        try await eventually { open.transcript == "User\nReply" }
        await openSocket.feed(#"{"type":"session.output_audio.delta","delta":"not-valid-base64"}"#)
        try await eventually { open.status == "failed" }
        try check(await openSocket.closed)
        let pending = MockSocket()
        let pendingAudio = MockAudio()
        let early = LiveCall(makeAudio: { pendingAudio }, makeTransport: { pending })
        let setup = Task { try await early.start(route: gpt) }
        try await eventually { await pending.opened }
        early.stop()
        try await expectFailure { try await setup.value }
        try await eventually { await pending.closed }
        try check(await pendingAudio.starts == 0)
        try check(early.status == "idle")
    }

    @MainActor
    static func startupRecovery() async throws {
        let raw =
            #"{"event_type":"error","error":{"code":"payment_required","message":"Project prepay credit is depleted."}}"#
        let google = route("google-live", "gemini-live-duplex-1")
        let sibling = route("google-live", "gemini-live-1")
        let alternate = route("openai-live", "gpt-live-1.2")
        let socket = MockSocket()
        let audio = MockAudio()
        let session = LiveCall(makeAudio: { audio }, makeTransport: { socket })
        await socket.feed(raw)
        do {
            try await session.start(route: google)
            throw CheckFailure(description: "A rejected setup cannot start audio")
        } catch LiveSetupIssue.depletedPrepay {}
        try check(session.status == "failed")
        try check(await socket.closed)
        try check(await socket.sent.count == 1)
        try check(await audio.starts == 0)
        var recovery = LiveSetupRecovery()
        try check(recovery.decision(google, backup: false, enabled: false, review: true) == .connect)
        // A regular timeout or failed connection must still require review before a new service.
        for failure in [URLError(.timedOut), URLError(.cannotConnectToHost), URLError(.networkConnectionLost)] {
            try check(LiveSetupRecovery.transient(failure))
            try check(recovery.decision(alternate, backup: true, enabled: true, review: true) == .review)
            try check(recovery.decision(alternate, backup: true, enabled: false, review: false) == .stop)
        }
        for failure in [URLError(.serverCertificateUntrusted), URLError(.badServerResponse)] {
            try check(!LiveSetupRecovery.transient(failure))
        }
        for status in [401, 403, 407] {
            try check(!LiveSetupRecovery.transient(NetworkFault.http(status)))
        }
        try check(LiveSetupRecovery.transient(NetworkFault.http(503)))
        recovery.record(.depletedPrepay, route: google)
        try check(recovery.decision(sibling, backup: true, enabled: true, review: false) == .skip)
        try check(recovery.decision(alternate, backup: true, enabled: true, review: true) == .review)
        try check(recovery.decision(alternate, backup: true, enabled: true, review: false) == .connect)
        try check(recovery.decision(alternate, backup: true, enabled: false, review: false) == .stop)
        do {
            _ = try LiveCodec.decode("google-live", data: Data(raw.utf8))
            throw CheckFailure(description: "An active session must not switch providers")
        } catch VeyFault.native("provider_error") {}
        let refusal: Object = [
            "event_type": "error", "error": ["code": "policy", "message": "prepay credit depleted"],
        ]
        try check(LiveSetupIssue.parse(provider: "google-live", frame: refusal) == nil)
        let unknown: Object = ["event_type": "error", "error": ["code": "other", "message": "other"]]
        try check(LiveSetupIssue.parse(provider: "google-live", frame: unknown) == nil)
    }

    static func main() async throws {
        try await startupRecovery()
        try await media()
        try await live()
        print("Apple media HTTP, WebSocket, privacy, cancellation and state checks passed.")
    }
}
