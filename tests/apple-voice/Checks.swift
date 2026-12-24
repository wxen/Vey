// SPDX-License-Identifier: MIT
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private func check(_ condition: Bool, line: Int = #line) throws {
    if !condition { throw Failure(description: "Voice check failed at line \(line)") }
}

@MainActor
private func eventually(_ condition: () async -> Bool, line: Int = #line) async throws {
    let end = ContinuousClock.now.advanced(by: .seconds(3))
    while !(await condition()) {
        try check(ContinuousClock.now < end, line: line)
        try await Task.sleep(for: .milliseconds(4))
    }
}

/// This source deliberately delivers late callbacks even after cancellation.
private actor DeferredSource: DictationSource {
    private let pendingAccess: Bool
    private let delayedReply: Bool
    private let denied: Bool
    private var update: DictationUpdate?
    private var access: CheckedContinuation<Void, Never>?
    private var pending: CheckedContinuation<String?, Never>?
    private(set) var starts = 0
    private(set) var finishes = 0
    private(set) var closes = 0
    private(set) var paused = 0
    nonisolated func invalidate() {}
    func pauseCapture() { paused += 1 }
    private(set) var didRecord = false

    init(pendingAccess: Bool = false, delayedReply: Bool = false, denied: Bool = false) {
        self.pendingAccess = pendingAccess
        self.delayedReply = delayedReply
        self.denied = denied
    }
    func start(update: @escaping DictationUpdate) async throws {
        starts += 1
        self.update = update
        if pendingAccess { await withCheckedContinuation { access = $0 } }
        if denied { throw VeyFault.permission }
        try Task.checkCancellation()
        didRecord = true
    }
    func finish() async -> String? {
        finishes += 1
        if delayedReply { return await withCheckedContinuation { pending = $0 } }
        return "fixture"
    }
    func close() { closes += 1 }
    func grant() {
        access?.resume()
        access = nil
    }
    func reply(_ text: String) {
        pending?.resume(returning: text)
        pending = nil
    }
    func send(_ event: DictationEvent) async { await update?(event) }
}

private actor StubAudio: LiveAudioDevice {
    private let permitted: Bool
    private var frames: MicrophoneFrames.Continuation?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    init(permitted: Bool = true) { self.permitted = permitted }
    func authorized() -> Bool { permitted }
    func start(inputRate: Int, outputRate: Int) throws -> MicrophoneFrames {
        try check(inputRate == 16_000)
        let pair = MicrophoneFrames.makeStream()
        startCount += 1
        frames = pair.continuation
        return pair.stream
    }
    func feed(_ bytes: Data) { frames?.yield(bytes) }
    func play(_ bytes: Data) throws { throw Failure(description: "Unexpected playback") }
    func flush() {}
    func stop() {
        frames?.finish()
        frames = nil
        stopCount += 1
    }
}

private actor StubSocket: BinaryInputTransport {
    private var inbound = AsyncThrowingStream<Data, Error>.makeStream()
    private(set) var endpoint: URL?
    private(set) var commands = [String]()
    private(set) var chunks = [Data]()
    private(set) var closed = false
    private(set) var finalCommand: String?
    func open(_ request: URLRequest, route: ServiceRoute) throws {
        try check(request.url?.host == "speech.example")
        try check(request.value(forHTTPHeaderField: "Authorization") == "Token fixture-value")
        try check(request.url?.absoluteString.contains("fixture-value") == false)
        endpoint = request.url
    }
    func send(_ value: String) { commands.append(value) }
    func sendAudio(_ bytes: Data) { chunks.append(bytes) }
    func feed(_ json: String) { inbound.continuation.yield(Data(json.utf8)) }
    func next() async throws -> Data {
        var iter = inbound.stream.makeAsyncIterator()
        guard let data = try await iter.next() else { throw CancellationError() }
        return data
    }
    func close(event: String?, failed: Bool) {
        finalCommand = event
        closed = true
        inbound.continuation.finish()
    }
}

private func flux(_ audio: StubAudio, _ socket: StubSocket) -> FluxSpeech {
    let route = ServiceRoute(
        id: "flux", provider: "deepgram", model: "flux-general-multi",
        baseURL: "https://speech.example", apiKey: "fixture-value")
    return FluxSpeech(route: route, locale: "ja-JP", device: audio, transport: socket)
}

@main
private struct Checks {
    @MainActor static func lifecycle() async throws {
        let mic = Dictation()
        var installed = [String]()
        mic.begin(prefs: Preferences()) { installed.append($0) }
        try check(!mic.preparing && !mic.recording && mic.failure != nil)

        let fast = DeferredSource()
        mic.begin(source: fast) { installed.append($0) }
        try check(mic.preparing && mic.transcribing)
        mic.finish()
        try await eventually { await fast.closes == 1 }
        try check(await fast.starts == 0)
        try check(await fast.finishes == 0)

        let denied = DeferredSource(denied: true)
        mic.begin(source: denied) { installed.append($0) }
        try await eventually { mic.failure != nil }
        try check(await denied.didRecord == false)
        try check(!mic.recording && !mic.transcribing)

        let pending = DeferredSource(pendingAccess: true)
        mic.begin(source: pending) { installed.append($0) }
        try await eventually { await pending.starts == 1 }
        let ignored = DeferredSource()
        mic.begin(source: ignored) { installed.append("duplicate " + $0) }
        mic.cancel()
        let next = DeferredSource()
        mic.begin(source: next) { installed.append($0) }
        try await eventually { mic.recording }
        await pending.grant()
        await pending.send(.complete("stale"))
        await pending.send(.failed(VeyFault.permission))
        try check(mic.recording && mic.failure == nil && installed.isEmpty)
        try check(await pending.didRecord == false)
        try check(await ignored.starts == 0)
        await next.send(.interim("partial"))
        try check(mic.partial == "partial")
        mic.finish()
        mic.finish()
        try await eventually { installed == ["fixture"] }
        try check(await next.finishes == 1)
        await next.send(.complete("duplicate"))
        try check(installed == ["fixture"])

        let held = DeferredSource()
        mic.begin(source: held, waitForRelease: true) { installed.append($0) }
        try await eventually { mic.recording }
        await held.send(.complete("not yet"))
        try check(mic.partial == "not yet" && installed == ["fixture"])
        mic.cancel()
        try check(mic.partial.isEmpty && installed == ["fixture"])
        let retained = DeferredSource()
        mic.begin(source: retained, waitForRelease: true) { installed.append($0) }
        try await eventually { mic.recording }
        await retained.send(.complete("kept"))
        await retained.send(.complete("late"))
        mic.finish()
        try check(installed == ["fixture", "kept"])
        try check(await retained.finishes == 0)

        let capped = DeferredSource()
        mic.begin(source: capped, waitForRelease: true, limit: .milliseconds(15)) { installed.append($0) }
        try await eventually { await capped.paused == 1 }
        try check(mic.releasePending)
        try check(await capped.finishes == 0)
        mic.cancel()
        try await eventually { await capped.closes == 1 }
        try check(await capped.finishes == 0)
        let noUpload = DeferredSource()
        mic.begin(source: noUpload) { installed.append($0) }
        try await eventually { mic.recording }
        mic.finish()
        mic.cancel()
        try await eventually { await noUpload.closes == 1 }
        try check(await noUpload.finishes == 0)

        let upload = DeferredSource(delayedReply: true)
        mic.begin(source: upload) { installed.append($0) }
        try await eventually { mic.recording }
        mic.finish()
        try await eventually { await upload.finishes == 1 }
        mic.cancel()
        let fresh = DeferredSource()
        mic.begin(source: fresh) { installed.append($0) }
        try await eventually { mic.recording }
        await upload.reply("wrong conversation")
        await upload.send(.complete("old result"))
        await fresh.send(.complete("new reply"))
        try check(installed == ["fixture", "kept", "new reply"])
    }

    @MainActor static func streaming() async throws {
        let mic = Dictation()
        var replies = [String]()
        let denied = StubAudio(permitted: false)
        let restricted = StubSocket()
        mic.begin(source: flux(denied, restricted), streaming: true) { replies.append($0) }
        try await eventually { mic.failure != nil }
        try check(await restricted.endpoint == nil)
        try check(await denied.startCount == 0)

        let a = StubAudio()
        let s = StubSocket()
        mic.begin(source: flux(a, s), streaming: true) { replies.append($0) }
        try await eventually { await s.endpoint != nil }
        let plan = await s.endpoint!.absoluteString
        try check(plan.contains("wss://speech.example/v2/listen?") && plan.contains("language_hint=ja"))
        try check(await a.startCount == 0)
        try check(mic.preparing)
        await s.feed(#"{"type":"Connected","sequence_id":0}"#)
        try await eventually { mic.recording }
        // Opaque marker bytes exercise binary framing. No audio is recorded or rendered.
        let first = Data(repeating: 9, count: 3200)
        let second = Data(repeating: 13, count: 3200)
        await a.feed(first)
        await a.feed(second)
        try await eventually { await s.chunks.count == 2 }
        await s.feed(#"{"type":"TurnInfo","sequence_id":1,"turn_index":0,"event":"Update","transcript":"I"}"#)
        try await eventually { mic.partial == "I" }
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":2,"turn_index":0,"event":"EagerEndOfTurn","transcript":"I am"}"#)
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":3,"turn_index":0,"event":"TurnResumed","transcript":"I am here"}"#
        )
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":4,"turn_index":0,"event":"EndOfTurn","trigger":"model","transcript":"I am here."}"#
        )
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":2,"turn_index":0,"event":"Update","transcript":"stale"}"#)
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":5,"turn_index":1,"event":"Update","transcript":"Hello"}"#)
        try await eventually { mic.partial == "I am here. Hello" }
        try check(replies.isEmpty)
        mic.finish()
        try await eventually { await s.commands.count == 1 }
        let packets = await s.chunks
        try check(packets.map(\.count) == [2560, 2560, 1280])
        try check(packets.reduce(Data(), +) == first + second)
        try check(await s.commands == [#"{"type":"ForceEndTurn"}"#])
        await s.feed(
            #"{"type":"TurnInfo","sequence_id":6,"turn_index":1,"event":"EndOfTurn","trigger":"manual","transcript":"Hello."}"#
        )
        try await eventually { replies == ["I am here. Hello."] }
        try await eventually { await s.closed }
        try check(await s.finalCommand == #"{"type":"CloseStream"}"#)

        let idle = StubSocket()
        await idle.feed(#"{"type":"Connected"}"#)
        mic.begin(source: flux(StubAudio(), idle), streaming: true) { replies.append($0) }
        try await eventually { mic.recording }
        await idle.feed(
            #"{"type":"TurnInfo","sequence_id":1,"turn_index":0,"event":"EndOfTurn","trigger":"model","transcript":"Finished."}"#
        )
        try await eventually { mic.partial == "Finished." }
        mic.finish()
        try await eventually { await idle.commands.count == 1 }
        await idle.feed(#"{"type":"Warning","code":"FORCE_END_TURN_NO_ACTIVE_TURN","sequence_id":2}"#)
        try await eventually { replies.count == 2 }
        try check(replies.last == "Finished.")

        let drop = StubSocket()
        let dropAudio = StubAudio()
        await drop.feed(#"{"type":"Connected"}"#)
        mic.begin(source: flux(dropAudio, drop), streaming: true) { replies.append($0) }
        try await eventually { mic.recording }
        await drop.feed(
            #"{"type":"TurnInfo","sequence_id":1,"turn_index":0,"event":"Update","transcript":"discard"}"#)
        try await eventually { mic.partial == "discard" }
        mic.cancel()
        try await eventually { await drop.closed }
        try check(await drop.commands.isEmpty)
        try check(await drop.finalCommand == nil)
        try check(replies.count == 2 && mic.partial.isEmpty && !mic.streaming)

        let capped = StubSocket()
        let capAudio = StubAudio()
        await capped.feed(#"{"type":"Connected"}"#)
        mic.begin(
            source: flux(capAudio, capped), streaming: true, waitForRelease: true,
            limit: .milliseconds(15)
        ) { replies.append($0) }
        try await eventually { mic.releasePending }
        try check(await capped.commands.isEmpty)
        mic.cancel()
        try await eventually { await capped.closed }
        try check(await capped.finalCommand == nil)
        try check(await capped.commands.isEmpty)
        let connecting = StubSocket()
        let waitAudio = StubAudio()
        mic.begin(source: flux(waitAudio, connecting), streaming: true) { replies.append($0) }
        try await eventually { await connecting.endpoint != nil }
        mic.cancel()
        try await eventually { await connecting.closed }
        try check(await waitAudio.startCount == 0)
        try check(await connecting.commands.isEmpty)
        try check(await connecting.finalCommand == nil)
    }

    static func main() async throws {
        var settings = Preferences()
        for name in ["fast", "performance", "quality", "remote"] {
            settings.speechMode = name
            try check(settings.onDeviceSpeechQuality == ["quality", "remote"].contains(name))
        }
        try await lifecycle()
        try await streaming()
        print("Voice permission, gesture, cancellation, transcript and Flux protocol checks passed.")
    }
}
