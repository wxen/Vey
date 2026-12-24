// SPDX-License-Identifier: MIT
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private func check(_ condition: Bool, line: Int = #line) throws {
    if !condition { throw Failure(description: "Voice-turn check failed at line \(line)") }
}

@MainActor
private func eventually(_ condition: () async -> Bool, line: Int = #line) async throws {
    let end = ContinuousClock.now.advanced(by: .seconds(3))
    while !(await condition()) {
        try check(ContinuousClock.now < end, line: line)
        try await Task.sleep(for: .milliseconds(3))
    }
}

private func blocked(_ selection: TurnSelection, _ prefs: Preferences, privateChat: Bool = false) -> Bool {
    do {
        _ = try selection.plan(in: prefs, privateChat: privateChat)
        return false
    } catch { return true }
}

private func settings() -> Preferences {
    var chat = Service.preset(.chat, "openai")
    chat.id = "model"
    chat.model = "test-chat"
    chat.baseURL = "https://model.example/v1"
    chat.keyID = "chat"
    chat.stream = false
    var asr = Service.preset(.transcription)
    asr.id = "nova"
    asr.baseURL = "https://asr.example"
    asr.keyID = "asr"
    var flux = asr
    flux.id = "flux"
    flux.model = "flux-general-multi"
    var speech = Service.preset(.speech)
    speech.id = "voice"
    speech.baseURL = "https://speech.example/v1"
    speech.keyID = "tts"
    var prefs = Preferences()
    prefs.services = [chat, asr, flux, speech]
    prefs.customPrompt = "must-never-appear"
    prefs.useMemory = true
    prefs.useDocuments = true
    prefs.readAloud = true
    prefs.autoFallback = true
    prefs.speechMode = "remote"
    return prefs
}

private actor FakeInput: DictationSource {
    private let phrase: String
    private let wait: Bool
    private let denied: Bool
    private var permission: CheckedContinuation<Void, Never>?
    private var callback: DictationUpdate?
    private(set) var starts = 0
    private(set) var finishes = 0
    private(set) var closed = false
    init(_ phrase: String, wait: Bool = false, denied: Bool = false) {
        self.phrase = phrase
        self.wait = wait
        self.denied = denied
    }
    func start(update: @escaping DictationUpdate) async throws {
        starts += 1
        callback = update
        if wait { await withCheckedContinuation { permission = $0 } }
        if denied { throw VeyFault.permission }
        try Task.checkCancellation()
        await update(.interim(phrase))
    }
    func grant() {
        permission?.resume()
        permission = nil
    }
    func fire(_ value: DictationEvent) async { await callback?(value) }
    func finish() async -> String? {
        finishes += 1
        return phrase
    }
    nonisolated func invalidate() {}
    func pauseCapture() {}
    func close() { closed = true }
}

private actor StubChat: VoiceAnswering {
    private var blocked: CheckedContinuation<Void, Never>?
    private(set) var requests = [String]()
    private(set) var context = [[VoiceExchange]]()
    private(set) var resumed = false

    func reply(plan: TurnPlan, history: [VoiceExchange], text: String, delta: @escaping VoiceDelta)
        async throws -> TurnReply
    {
        requests.append(text)
        context.append(history)
        if text == "offline" { throw URLError(.timedOut) }
        if text == "partial" { return TurnReply(text: "A fragment", incomplete: true) }
        if text == "slow" {
            await delta("Waiting")
            await withCheckedContinuation { blocked = $0 }
            // Deliberately ignore task cancellation, emulating a delayed transport event.
            await delta("stale")
            resumed = true
        }
        return TurnReply(text: "Reply to " + text, incomplete: false)
    }
    func release() {
        blocked?.resume()
        blocked = nil
    }
}

@MainActor
private final class StubPlayback: VoicePlayback {
    private(set) var spoken = [String]()
    private(set) var destinations = [String]()
    private(set) var stops = 0
    private var waiting: CheckedContinuation<Void, Never>?

    func play(_ text: String, output: TurnPlan.Playback, language: String) async throws {
        spoken.append(text)
        switch output {
        case .service(let value): destinations.append(value.id)
        case .system: destinations.append("system")
        case .text: throw Failure(description: "Text-only mode called the audio player")
        }
        if text == "Reply to pause" { await withCheckedContinuation { waiting = $0 } }
        if text == "Reply to broken" { throw VeyFault.unavailable }
    }
    func stop() {
        stops += 1
        waiting?.resume()
        waiting = nil
    }
}

@MainActor
private final class Fixtures {
    private var inputs: [FakeInput]
    private(set) var created = 0
    private(set) var speakers = 0
    let chat = StubChat()
    let playback = StubPlayback()
    init(_ inputs: [FakeInput]) { self.inputs = inputs }
    func model() -> VoiceTurns {
        VoiceTurns(
            gateway: chat,
            makeInput: { [self] _ in
                created += 1
                return inputs.removeFirst()
            },
            makeOutput: { [self] in
                speakers += 1
                return playback
            })
    }
}

@main
private struct TurnChecks {
    static func privacy() async throws {
        var prefs = settings()
        let standard = TurnSelection(chatID: "model")
        let plan = try standard.plan(in: prefs, privateChat: false)
        if case .local(true) = plan.input {
        } else {
            throw Failure(description: "Remote input selected implicitly")
        }
        if case .system = plan.output {
        } else {
            throw Failure(description: "Remote output selected implicitly")
        }
        let remote = TurnSelection(chatID: "model", input: .service("flux"), output: .service("voice"))
        try check(blocked(remote, prefs, privateChat: true))
        let explicitPlan = try remote.plan(in: prefs, privateChat: false)
        try check(explicitPlan.streamingASR)
        if case .service(let output) = explicitPlan.output {
            try check(output.id == "voice" && output.apiKey == "fixture-tts")
        } else {
            throw Failure(description: "The selected TTS route was lost")
        }
        try check(blocked(TurnSelection(chatID: "missing"), prefs))
        try check(blocked(TurnSelection(chatID: "model", input: .service("voice")), prefs))
        prefs.services[0].keyID = nil
        try check(blocked(standard, prefs))
        prefs.services[0].baseURL = "http://127.0.0.1:11434/v1"
        try check(!blocked(standard, prefs))
        prefs.proxies = [ProxyProfile(id: "relay", name: "Relay", secretID: "proxy")]
        prefs.services[0].proxyID = "relay"
        try check(blocked(standard, prefs))
        prefs = settings()
        prefs.services[2].keyID = nil
        try check(blocked(remote, prefs))
        prefs = settings()
        prefs.services[3].keyID = nil
        try check(blocked(remote, prefs))
        prefs.services[0].enabled = false
        try check(blocked(standard, prefs))
        try check(await Connectors.capture.requests.isEmpty)

        // The actual C++ adapter and ChatTransport build this synthetic request.
        // Explicitly constrain it to the local non-streaming connector fixture.
        try check(plan.chat.stream == false)
        let response = try await TurnChat().reply(
            plan: plan,
            history: [VoiceExchange(question: "earlier", answer: "yes")], text: "now", delta: { _ in })
        try check(response.text == "An offline answer.")
        let recorded = await Connectors.capture.requests
        try check(recorded.count == 1)
        let body = try Native.object(recorded[0].httpBody!)
        let content = body.objects("messages")
        try check(content.count == 4 && content[0].string("role") == "system")
        try check(content.dropFirst().map { $0.string("content") } == ["earlier", "yes", "now"])
        try check(body["tools"] == nil && body["audio"] == nil)
        let serialized = try Native.json(body)
        try check(!serialized.contains("must-never-appear") && !serialized.contains("fixture-"))
        try check(recorded[0].value(forHTTPHeaderField: "Authorization") == "Bearer fixture-chat")
    }

    @MainActor static func inputAndCancellation() async throws {
        let prefs = settings()
        let plan = try TurnSelection(chatID: "model").plan(in: prefs, privateChat: false)
        let waiting = FakeInput("unconfirmed", wait: true)
        let denied = FakeInput("blocked", denied: true)
        let held = FakeInput("held")
        let discarded = FakeInput("throw away")
        let valid = FakeInput("sent")
        let fixture = Fixtures([waiting, denied, held, discarded, valid])
        let call = fixture.model()
        try check(call.stage == .idle)
        call.start(plan)
        try check(call.stage == .ready && fixture.created == 0 && fixture.speakers == 0)
        try check(await fixture.chat.requests.isEmpty)
        call.listen()
        try await eventually { await waiting.starts == 1 }
        try check(call.stage == .preparing)
        call.finishInput()
        try check(call.stage == .ready)
        await waiting.grant()
        await waiting.fire(.complete("not authorized"))
        try check(await fixture.chat.requests.isEmpty)
        call.listen()
        try await eventually { call.stage == .ready && call.feedback != nil }
        call.listen()
        try await eventually { call.stage == .listening }
        await held.fire(.complete("early result"))
        try check(call.stage == .held && call.draft == "early result")
        try check(await fixture.chat.requests.isEmpty)
        call.interrupt()
        try check(call.stage == .ready && call.draft.isEmpty)
        call.listen()
        try await eventually { call.stage == .listening }
        call.interrupt()
        await discarded.fire(.complete("late result"))
        try check(await discarded.finishes == 0)
        try check(await fixture.chat.requests.isEmpty)
        call.listen()
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        call.finishInput()
        try await eventually { call.stage == .ready && call.history.count == 1 }
        try check(await fixture.chat.requests == ["sent"])
        try check(fixture.playback.spoken == ["Reply to sent"] && fixture.playback.destinations == ["system"])
        call.end()
        try check(!call.active && call.history.isEmpty && call.question.isEmpty && call.answer.isEmpty)
    }

    @MainActor static func interruption() async throws {
        let plan = try TurnSelection(chatID: "model", output: .service("voice"))
            .plan(in: settings(), privateChat: false)
        let fixture = Fixtures([FakeInput("slow"), FakeInput("pause"), FakeInput("new"), FakeInput("broken")])
        let call = fixture.model()
        call.start(plan)
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .answering && call.answer == "Waiting" }
        call.interrupt()
        try check(call.answer.isEmpty && call.history.isEmpty)
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .speaking && fixture.playback.spoken.count == 1 }
        await fixture.chat.release()
        try await eventually { await fixture.chat.resumed }
        try check(call.stage == .speaking && call.answer.isEmpty)
        try check(fixture.playback.destinations == ["voice"])
        call.listen()
        try await eventually { call.stage == .listening }
        try check(fixture.playback.stops == 1)
        call.finishInput()
        try await eventually { call.history.count == 2 && call.stage == .ready }
        try check(call.history.map(\.question) == ["pause", "new"])
        let histories = await fixture.chat.context
        try check(histories[1].isEmpty && histories[2].map(\.question) == ["pause"])
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .ready && call.feedback != nil }
        try check(call.history.last?.question == "broken")
        call.end()
        try check(call.history.isEmpty && call.feedback == nil)
    }

    @MainActor static func review() async throws {
        var prefs = settings()
        let selection = TurnSelection(chatID: "model", output: .text)
        let privatePlan = try selection.plan(in: prefs, privateChat: true)
        try check(privatePlan.reviewEachTurn)
        prefs.confirmEveryTime = true
        let plan = try selection.plan(in: prefs, privateChat: false)
        try check(plan.reviewEachTurn)
        let fixture = Fixtures([FakeInput("discard this"), FakeInput("misheard")])
        let call = fixture.model()
        call.start(plan)
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .reviewing }
        try check(call.question == "discard this")
        try check(await fixture.chat.requests.isEmpty)
        call.interrupt()
        try check(call.question.isEmpty && call.stage == .ready)
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .reviewing }
        call.edit(" ")
        call.confirm()
        try check(call.stage == .reviewing)
        try check(await fixture.chat.requests.isEmpty)
        call.edit("corrected")
        call.confirm()
        call.confirm()
        try await eventually { call.stage == .ready }
        try check(await fixture.chat.requests == ["corrected"])
        try check(call.history.first?.question == "corrected")
        call.end()
    }

    @MainActor static func bounds() async throws {
        let plan = try TurnSelection(chatID: "model", output: .text).plan(in: settings(), privateChat: false)
        let fixture = Fixtures((["offline", "partial"] + (0..<9).map { "q\($0)" }).map { FakeInput($0) })
        let call = fixture.model()
        call.start(plan)
        for _ in 0..<11 {
            call.listen()
            try await eventually { call.stage == .listening }
            call.finishInput()
            try await eventually { call.stage == .ready }
        }
        try check(call.history.map(\.question) == (3..<9).map { "q\($0)" })
        let records = await fixture.chat.context
        try check(records[2].isEmpty)
        try check(records.allSatisfy { $0.count <= 6 })
        try check(fixture.speakers == 0)
        call.end()
        let delayed = Fixtures([FakeInput("slow")])
        let late = delayed.model()
        late.start(plan)
        late.listen()
        try await eventually { late.stage == .listening }
        late.finishInput()
        try await eventually { late.answer == "Waiting" }
        late.end()
        await delayed.chat.release()
        try await eventually { await delayed.chat.resumed }
        try check(late.stage == .idle && late.history.isEmpty && late.answer.isEmpty && delayed.speakers == 0)
    }
    @MainActor static func sizeAndRouteChanges() async throws {
        let prefs = settings()
        let settings = TurnSelection(chatID: "model", output: .text)
        let plan = try settings.plan(in: prefs, privateChat: false)
        let large = String(repeating: "k", count: 7_000)
        let fixture = Fixtures([
            FakeInput(String(repeating: "x", count: 16_385)),
            FakeInput(large), FakeInput(large), FakeInput(large),
        ])
        let call = fixture.model()
        call.start(plan)
        call.listen()
        try await eventually { call.stage == .listening }
        call.finishInput()
        try await eventually { call.stage == .ready && call.feedback != nil }
        try check(await fixture.chat.requests.isEmpty)
        for _ in 0..<3 {
            call.listen()
            try await eventually { call.stage == .listening }
            call.finishInput()
            try await eventually { call.stage == .ready }
        }
        try check(call.history.count == 2)
        try check(call.history.reduce(0) { $0 + $1.size } <= 32_768)
        call.end()
        let previous = Fixtures([FakeInput("slow"), FakeInput("next call")])
        let changed = previous.model()
        changed.start(plan)
        changed.listen()
        try await eventually { changed.stage == .listening }
        changed.finishInput()
        try await eventually { changed.answer == "Waiting" }
        changed.start(plan)
        try check(changed.history.isEmpty && changed.question.isEmpty && changed.answer.isEmpty)
        changed.listen()
        try await eventually { changed.stage == .listening }
        changed.finishInput()
        try await eventually { changed.history.count == 1 && changed.stage == .ready }
        await previous.chat.release()
        try await eventually { await previous.chat.resumed }
        try check(changed.history.map(\.question) == ["next call"])
        try check(changed.answer.isEmpty)
        try check(await previous.chat.context.last?.isEmpty == true)
        changed.end()
    }

    static func main() async throws {
        try await privacy()
        try await inputAndCancellation()
        try await interruption()
        try await review()
        try await bounds()
        try await sizeAndRouteChanges()
        print(
            "Voice turns: consent, route isolation, interruption, bounded history and end-of-call checks passed."
        )
    }
}
