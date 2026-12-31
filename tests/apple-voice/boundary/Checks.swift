// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

private struct BoundaryCheck: Error { let line: Int }
private func check(_ value: Bool, line: Int = #line) throws {
    if !value { throw BoundaryCheck(line: line) }
}
@MainActor private func eventually(_ test: () async -> Bool, line: Int = #line) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !(await test()) {
        try check(ContinuousClock.now < deadline, line: line)
        try await Task.sleep(for: .milliseconds(3))
    }
}

@MainActor private enum MicrophoneEvents {
    static var latest: Microphone?
    static var starts = [String]()
}

actor Microphone: DictationSource {
    enum Mode { case local(language: String, quality: Bool), file(ServiceRoute) }
    let label: String
    private var update: DictationUpdate?
    private var waiting: CheckedContinuation<String?, Never>?
    private(set) var closed = false
    private(set) var finishing = false
    init(mode: Mode, language: String = "auto", take: DictationTake? = nil) {
        switch mode {
        case .local(_, let quality): label = quality ? "quality" : "fast"
        case .file: label = "file"
        }
    }
    init(route: ServiceRoute, locale: String, take: DictationTake? = nil) { label = "stream" }
    func start(update: @escaping DictationUpdate) async throws {
        self.update = update
        await MainActor.run {
            MicrophoneEvents.latest = self
            MicrophoneEvents.starts.append(label)
        }
    }
    func pauseCapture() {}
    func finish() async throws -> String? {
        finishing = true
        return await withCheckedContinuation { waiting = $0 }
    }
    func resume() {
        waiting?.resume(returning: "stale")
        waiting = nil
    }
    func send(_ event: DictationEvent) async { await update?(event) }
    nonisolated func invalidate() {}
    func close() async { closed = true }
}

extension Dictation {
    typealias AppleSpeech = Microphone
    typealias FluxSpeech = Microphone
}

@MainActor enum ReaderProbe {
    static var voices = 0
    static var received = ""
    static var fetches = 0
    static var returned = 0
    static var wait: CheckedContinuation<Data, Error>?
    static func resolve(_ language: String) -> AVSpeechSynthesisVoice? {
        voices += 1
        return nil
    }
    static func speak(_ text: String, route: ServiceRoute) async throws -> Data {
        received = text
        fetches += 1
        defer { returned += 1 }
        return try await withCheckedThrowingContinuation { wait = $0 }
    }
    static func fail(_ error: Error = VeyFault.unavailable) {
        wait?.resume(throwing: error)
        wait = nil
    }
}
extension VoiceReader {
    typealias InstalledVoice = ReaderProbe
    typealias MediaEngine = ReaderProbe
}

private actor Audio: LiveAudioDevice {
    private var frames: MicrophoneFrames.Continuation?
    private(set) var starts = 0
    func authorized() async -> Bool { true }
    func start(inputRate: Int, outputRate: Int) async throws -> MicrophoneFrames {
        let pair = MicrophoneFrames.makeStream()
        frames = pair.continuation
        starts += 1
        return pair.stream
    }
    func play(_ bytes: Data) throws { throw VeyFault.config }
    func stop() { frames?.finish() }
    func flush() {}
}
private actor Socket: LiveTransport {
    private let pair = AsyncThrowingStream<Data, Error>.makeStream()
    private(set) var opened = false
    private(set) var closed = false
    func open(_ request: URLRequest, route: ServiceRoute) throws { opened = true }
    func send(_ text: String) {}
    func feed(_ text: String) { pair.continuation.yield(Data(text.utf8)) }
    func next() async throws -> Data {
        var iterator = pair.stream.makeAsyncIterator()
        guard let bytes = try await iterator.next() else { throw CancellationError() }
        return bytes
    }
    func close(event: String?, failed: Bool) {
        closed = true
        pair.continuation.finish()
    }
}

private actor Answerer: VoiceAnswering {
    private(set) var starts = 0
    private var pending: CheckedContinuation<Void, Never>?
    func reply(plan: TurnPlan, history: [VoiceExchange], text: String, delta: @escaping VoiceDelta)
        async throws -> TurnReply
    {
        starts += 1
        await withCheckedContinuation { pending = $0 }
        await delta("stale delta")
        return TurnReply(text: "stale answer", incomplete: false)
    }
    func release() { pending?.resume(); pending = nil }
}

private func preferences() -> Preferences {
    var local = Service.preset(.chat, "openai")
    local.id = "local"
    local.model = "offline"
    local.baseURL = "http://127.0.0.1:9876/v1"
    var web = Service.preset(.chat, "openai")
    web.id = "web"
    web.model = "server"
    web.keyID = "chat"
    var mic = Service.preset(.transcription)
    mic.id = "mic"
    mic.keyID = "asr"
    var speaker = Service.preset(.speech)
    speaker.id = "speaker"
    speaker.keyID = "tts"
    var live = Service.preset(.duplex)
    live.id = "live"
    live.keyID = "chat"
    var prefs = Preferences()
    prefs.services = [local, web, mic, speaker, live]
    prefs.selectedChat = "web"
    prefs.speechMode = "remote"
    return prefs
}

@main
private struct VoiceChecks {
    @MainActor static func derivedScopes() throws {
        var prefs = preferences()
        let remote = prefs.forChat(preferred: "web")
        let local = prefs.forChat(preferred: "local")
        try check(!remote.isLocalTurn && remote.ordered(.transcription).count == 1)
        try check(local.isLocalTurn && local.speechMode != "remote")
        try check(local.ordered(.speech).isEmpty && local.ordered(.duplex).isEmpty)
        try check((try? local.route(prefs.services[2])) == nil)
        try check((try? local.route(prefs.services[3])) == nil)
        try check((try? local.route(prefs.services[4])) == nil)
        try check(prefs.speechMode == "remote" && prefs.services.count == 5)
        prefs.speechMode = "fast"
        try check(!prefs.forChat(preferred: "local").onDeviceSpeechQuality)
        for selected in ["local", "web", "missing"] {
            let pinned = prefs.forChat(preferred: selected, requireLocal: true)
            try check(pinned.isLocalTurn && pinned.ordered(.duplex).isEmpty)
            let canStart = try? TurnSelection(chatID: selected).plan(
                in: pinned, privateChat: false, localOnly: true)
            try check((canStart != nil) == (selected == "local"))
        }
        // Reusing an identifier for a hosted service must not turn a device-only
        // conversation into a credential lookup or a remote voice destination.
        prefs.services[0].baseURL = "https://model.invalid/v1"
        let replaced = prefs.forChat(preferred: "local", requireLocal: true)
        try check(replaced.isLocalTurn && replaced.services.isEmpty)
        try check((try? replaced.route(prefs.services[0])) == nil)
    }

    @MainActor static func dictation() async throws {
        let boundary = VoiceBoundary()
        var prefs = preferences()
        var result = [String]()
        let mic = Dictation()
        mic.begin(prefs: prefs, localOnly: true, boundary: boundary) { result.append($0) }
        try await eventually { mic.recording }
        try check(MicrophoneEvents.starts == ["quality"])
        guard let first = MicrophoneEvents.latest else { throw BoundaryCheck(line: #line) }
        await first.send(.interim("temporary"))
        try check(mic.partial == "temporary")
        boundary.revoke()
        try check(boundary.revision == 1 && mic.partial.isEmpty && !mic.recording && !mic.transcribing)
        await first.send(.complete("old"))
        try check(result.isEmpty)
        prefs.speechMode = "fast"
        mic.begin(prefs: prefs, localOnly: true, boundary: boundary) { result.append($0) }
        try await eventually { mic.recording }
        try check(MicrophoneEvents.starts.last == "fast")
        guard let second = MicrophoneEvents.latest else { throw BoundaryCheck(line: #line) }
        await second.send(.interim("new"))
        await first.send(.failed(VeyFault.permission))
        try check(mic.failure == nil && mic.partial == "new")
        await second.send(.failed(VeyFault.native("local_speech")))
        try check(mic.failure != nil && !mic.recording && result.isEmpty)
        prefs.speechMode = "remote"
        mic.begin(prefs: prefs, boundary: boundary) { result.append($0) }
        try await eventually { mic.recording }
        try check(MicrophoneEvents.starts.last == "file")
        guard let third = MicrophoneEvents.latest else { throw BoundaryCheck(line: #line) }
        mic.finish()
        try await eventually { await third.finishing }
        boundary.revoke()
        await third.resume()
        try await eventually { await third.closed }
        try check(mic.partial.isEmpty && !mic.transcribing && result.isEmpty)
        prefs.services[2].model = "flux-general-multi"
        mic.begin(prefs: prefs, waitForRelease: true, boundary: boundary) { result.append($0) }
        try await eventually { mic.recording }
        try check(mic.streaming)
        guard let held = MicrophoneEvents.latest else { throw BoundaryCheck(line: #line) }
        await held.send(.complete("held"))
        try check(mic.releasePending)
        boundary.revoke()
        mic.finish()
        try check(!mic.releasePending && !mic.streaming && result.isEmpty)
        let count = MicrophoneEvents.starts.count
        mic.begin(prefs: prefs, boundary: boundary) { result.append($0) }
        boundary.revoke()
        await Task.yield()
        try check(MicrophoneEvents.starts.count == count && result.isEmpty)
    }

    @MainActor static func reading() async throws {
        let prefs = preferences()
        let reader = VoiceReader.shared
        var misses = 0
        let sample = "### 核对\n请先看**「记录」**和[原文](https://example.org/source)。\n- 长**2 + 宽**2"
        let local = await VoiceReader.localReading(sample, notice: "Local only")
        try check(local == "Local only\n\n核对\n请先看「记录」和原文。\n长**2 + 宽**2")
        let amount = await VoiceReader.localReading("**お知らせ**\n値は10~20です。", notice: nil)
        try check(amount == "お知らせ\n値は10~20です。")
        reader.say("[ ](https://example.org/hidden)", messageID: "blank", prefs: prefs, forceLocal: true) { misses += 1 }
        try await eventually { reader.readingID == nil }
        try check(ReaderProbe.voices == 0 && ReaderProbe.fetches == 0 && misses == 0)
        let dense = String(repeating: "[entry](https://example.org/page) **note** ", count: 1_200)
        reader.say(dense, messageID: "previous", prefs: prefs, forceLocal: true) { misses += 1 }
        try check(reader.readingID == "previous")
        reader.say(dense, messageID: "previous", prefs: prefs, forceLocal: true)
        try check(reader.readingID == nil)
        reader.say(dense, messageID: "queued", prefs: prefs, forceLocal: true, automatic: true) { misses += 1 }
        reader.stopAutomatic()
        await Task.yield()
        try check(reader.readingID == nil && ReaderProbe.voices == 0 && ReaderProbe.fetches == 0 && misses == 0)
        reader.say("private", messageID: "p", prefs: prefs, forceLocal: true) { misses += 1 }
        try await eventually { misses == 1 }
        try check(reader.readingID == nil && ReaderProbe.voices == 1 && ReaderProbe.fetches == 0 && misses == 1)
        reader.say("local", messageID: "l", prefs: prefs.forChat(preferred: "local")) { misses += 1 }
        try await eventually { misses == 2 }
        try check(reader.readingID == nil && ReaderProbe.voices == 2 && ReaderProbe.fetches == 0 && misses == 2)
        reader.say("old", messageID: "a", prefs: prefs) { misses += 1 }
        try check(reader.readingID == "a")
        reader.say("old", messageID: "a", prefs: prefs)
        await Task.yield()
        try check(reader.readingID == nil && ReaderProbe.fetches == 0)

        reader.say("same", messageID: "a", prefs: prefs, automatic: true)
        try await eventually { ReaderProbe.wait != nil }
        try check(reader.readingID == "a")
        reader.say("same", messageID: "a", prefs: prefs)
        ReaderProbe.fail()
        try await eventually { ReaderProbe.returned == 1 }
        try check(reader.readingID == nil && ReaderProbe.voices == 2 && ReaderProbe.fetches == 1)

        reader.say("same", messageID: "a", prefs: prefs)
        try await eventually { ReaderProbe.wait != nil }
        let stale = ReaderProbe.wait
        ReaderProbe.wait = nil
        reader.say("same", messageID: "b", prefs: prefs) { misses += 1 }
        reader.stopAutomatic()
        try await eventually { ReaderProbe.wait != nil }
        stale?.resume(throwing: VeyFault.unavailable)
        try await eventually { ReaderProbe.returned == 2 }
        try check(reader.readingID == "b" && ReaderProbe.voices == 2 && ReaderProbe.fetches == 3)
        ReaderProbe.fail(CancellationError())
        try await eventually { reader.readingID == nil }
        try check(ReaderProbe.voices == 2 && misses == 2)

        reader.say("automatic", messageID: "c", prefs: prefs, automatic: true)
        reader.stopAutomatic()
        try check(reader.readingID == nil)
        let markup = "**摘要** [Link](https://example.org/doc)"
        let original = markup + String(repeating: "答", count: 7999 - markup.count) + "👩🏽‍💻"
        let fallback = await VoiceReader.localReading(original + "tail", notice: "Local only")
        try check(fallback.hasPrefix("Local only\n\n摘要 Link") && fallback.hasSuffix("👩🏽‍💻tail"))
        try check(!fallback.contains("example.org") && original.count == 8000)
        reader.say(original + "tail", messageID: "d", prefs: prefs, localNotice: "Local only") { misses += 1 }
        try await eventually { ReaderProbe.wait != nil }
        try check(ReaderProbe.received == original)
        ReaderProbe.fail()
        try await eventually { reader.readingID == nil }
        try check(ReaderProbe.voices == 3 && ReaderProbe.fetches == 4 && misses == 3)

        reader.say("before dictation", messageID: "e", prefs: prefs)
        let mic = Dictation()
        mic.begin(prefs: prefs, localOnly: true) { _ in }
        try check(reader.readingID == nil)
        mic.cancel()
        await Task.yield()
        try check(ReaderProbe.fetches == 4)

        reader.say("cancel", messageID: "f", prefs: prefs) { misses += 1 }
        try await eventually { ReaderProbe.wait != nil }
        ReaderProbe.fail(URLError(.cancelled))
        try await eventually { reader.readingID == nil }
        try check(ReaderProbe.voices == 3 && ReaderProbe.fetches == 5 && misses == 3)
        try check(
            InstalledVoice.matches(identifier: "com.apple.voice.example", language: "en-US", requested: "en_US"))
        try check(!InstalledVoice.matches(identifier: "org.example.voice", language: "en-US", requested: "en-US"))
        try check(
            !InstalledVoice.matches(identifier: "com.apple.voice.example", language: "zh-TW", requested: "zh-CN"))
    }

    @MainActor static func turns() async throws {
        let prefs = preferences()
        for id in ["local", "web"] {
            for input in [TurnInput.onDevice(quality: true), TurnInput.service("mic")] {
                for out in [TurnOutput.text, TurnOutput.system, TurnOutput.service("speaker")] {
                    let selection = TurnSelection(chatID: id, input: input, output: out)
                    let allowed = id == "local" && input == .onDevice(quality: true) && out != .service("speaker")
                    let possible = try? selection.plan(in: prefs, privateChat: false, localOnly: true)
                    try check((possible != nil) == allowed)
                    if id == "local" {
                        let independent = try? selection.plan(in: prefs, privateChat: false)
                        try check((independent != nil) == allowed)
                    }
                }
            }
        }
        let selection = TurnSelection(chatID: "web", input: .service("mic"), output: .text)
        let plan = try selection.plan(in: prefs, privateChat: false)
        let boundary = VoiceBoundary()
        let source = Microphone(mode: .local(language: "en-US", quality: true))
        let stub = Answerer()
        let turns = VoiceTurns(gateway: stub, makeInput: { _ in source })
        turns.start(plan, boundary: boundary)
        turns.listen()
        try await eventually { turns.stage == .listening }
        await source.send(.complete("question"))
        turns.finishInput()
        try await eventually { await stub.starts == 1 }
        boundary.revoke()
        await stub.release()
        await Task.yield()
        try check(!turns.active && turns.history.isEmpty && turns.question.isEmpty && turns.answer.isEmpty)
    }

    @MainActor static func live() async throws {
        let boundary = VoiceBoundary()
        let route = ServiceRoute(
            id: "live", provider: "openai-live", model: "test", baseURL: "https://fixture.invalid/v1",
            apiKey: uuid())
        let unopened = Socket()
        let denied = LiveCall(makeAudio: { Audio() }, makeTransport: { unopened })
        let beforeOpening = Task { try await denied.start(route: route) }
        beforeOpening.cancel()
        do {
            try await beforeOpening.value
            throw BoundaryCheck(line: #line)
        } catch is CancellationError {}
        try check(await !unopened.opened)
        try check(denied.status == "idle")

        for start in [false, true] {
            let audio = Audio()
            let socket = Socket()
            let call = LiveCall(makeAudio: { audio }, makeTransport: { socket })
            boundary.observe(call) { $0.revoke() }
            let job = Task { try await call.start(route: route) }
            try await eventually { await socket.opened }
            if start {
                await socket.feed(#"{"type":"session.started"}"#)
                try await job.value
                await socket.feed(#"{"type":"session.input_transcript.delta","delta":"earlier"}"#)
                try await eventually { call.transcript == "earlier" }
            }
            boundary.revoke()
            await socket.feed(#"{"type":"session.input_transcript.delta","delta":"stale"}"#)
            try await eventually { await socket.closed }
            _ = try? await job.value
            try check(call.status == "idle" && call.transcript.isEmpty && call.imageTicket == nil)
            try check(await audio.starts == (start ? 1 : 0))
        }
    }

    @MainActor static func main() async {
        do {
            try derivedScopes()
            try await dictation()
            try await reading()
            try await turns()
            try await live()
            print("PASS local speech route, revocation, stale callbacks, blocked chat, TTS and live setup/active")
        } catch let issue as BoundaryCheck {
            print("Failure at test line \(issue.line)")
            exit(1)
        } catch {
            print("Unexpected fixture error")
            exit(1)
        }
    }
}
