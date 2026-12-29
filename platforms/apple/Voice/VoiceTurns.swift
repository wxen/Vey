// SPDX-License-Identifier: MIT
import Foundation
import Observation

enum TurnInput: Hashable, Sendable {
    case onDevice(quality: Bool)
    case service(String)
}

enum TurnOutput: Hashable, Sendable {
    case system
    case text
    case service(String)
}

/// Local choices live only in the voice screen. Opening it does not read keys, start a
/// microphone or contact a service. Resolve all three paths when the user starts a call.
struct TurnSelection: Equatable, Sendable {
    var chatID = ""
    var input = TurnInput.onDevice(quality: true)
    var output = TurnOutput.system

    func plan(in prefs: Preferences, privateChat: Bool, localOnly: Bool = false) throws -> TurnPlan {
        guard let chosen = prefs.ordered(.chat).first(where: { $0.id == chatID }) else {
            throw VeyFault.noProvider
        }
        guard !localOnly || chosen.isLocalChat else { throw VeyFault.config }
        // Check before resolving any service credential, including an obsolete
        // picker selection carried over from a different chat.
        if privateChat || localOnly || chosen.isLocalChat {
            if case .service = input { throw VeyFault.config }
            if case .service = output { throw VeyFault.config }
        }

        func selected(_ id: String, _ kind: ServiceKind) throws -> (Service, ServiceRoute) {
            guard let service = prefs.ordered(kind).first(where: { $0.id == id }) else {
                throw VeyFault.noProvider
            }
            let route = try prefs.route(service)
            guard let url = URL(string: route.baseURL), route.accepts(url) else {
                throw NetworkFault.badEndpoint
            }
            let loopback = ["localhost", "127.0.0.1", "[::1]", "::1"].contains(url.host?.lowercased() ?? "")
            // A user-configured on-device model can expose an unauthenticated loopback API.
            // Other routes require an explicit key, including a proxied loopback destination.
            if route.apiKey.isEmpty
                && !(kind == .chat && loopback && route.proxyID == nil && route.proxyURL == nil)
            {
                throw NetworkFault.missingKey
            }
            return (service, route)
        }
        let (service, route) = try selected(chatID, .chat)
        let locale = Language.code == "zh" ? "zh-CN" : Language.code == "ja" ? "ja-JP" : "en-US"
        let capture: TurnPlan.Capture
        switch input {
        case .onDevice(let quality):
            capture = .local(quality)
        case .service(let id):
            let (_, asr) = try selected(id, .transcription)
            guard asr.provider == "deepgram" else { throw VeyFault.config }
            capture = asr.model.hasPrefix("flux-") ? .stream(asr) : .file(asr)
        }
        let playback: TurnPlan.Playback
        switch output {
        case .system: playback = .system
        case .text: playback = .text
        case .service(let id):
            let (_, tts) = try selected(id, .speech)
            guard tts.provider == "elevenlabs" else { throw VeyFault.config }
            playback = .service(tts)
        }
        return TurnPlan(
            chat: service, route: route, input: capture, output: playback,
            language: prefs.voiceLanguage == "auto" ? locale : prefs.voiceLanguage,
            hint: prefs.voiceLanguage, effort: prefs.effort,
            reviewEachTurn: privateChat || prefs.confirmEveryTime)
    }
}

/// Credentials exist only in this active plan and the transport currently using them.
struct TurnPlan: Sendable {
    enum Capture: Sendable {
        case local(Bool)
        case file(ServiceRoute)
        case stream(ServiceRoute)
    }
    enum Playback: Sendable {
        case system, text
        case service(ServiceRoute)
    }
    let chat: Service
    let route: ServiceRoute
    let input: Capture
    let output: Playback
    let language: String
    let hint: String
    let effort: String
    let reviewEachTurn: Bool

    var streamingASR: Bool {
        if case .stream = input { return true }
        return false
    }

    func capture() -> any DictationSource {
        switch input {
        case .local(let quality): return AppleSpeech(mode: .local(language: language, quality: quality))
        case .file(let service): return AppleSpeech(mode: .file(service), language: language)
        case .stream(let service): return FluxSpeech(route: service, locale: hint)
        }
    }
}

struct VoiceExchange: Identifiable, Equatable, Sendable {
    let id = UUID()
    let question: String
    let answer: String
    var size: Int { question.utf8.count + answer.utf8.count }
}

struct TurnReply: Sendable {
    let text: String
    let incomplete: Bool
}

typealias VoiceDelta = @MainActor @Sendable (String) -> Void

protocol VoiceAnswering: Sendable {
    func reply(plan: TurnPlan, history: [VoiceExchange], text: String, delta: @escaping VoiceDelta)
        async throws -> TurnReply
}

struct TurnChat: VoiceAnswering {
    func reply(plan: TurnPlan, history: [VoiceExchange], text: String, delta: @escaping VoiceDelta)
        async throws -> TurnReply
    {
        try Task.checkCancellation()
        var messages = [Object]()
        for pair in history {
            messages.append(["role": "user", "content": pair.question])
            messages.append(["role": "assistant", "content": pair.answer])
        }
        messages.append(["role": "user", "content": text])
        let instructions = """
            This is a spoken conversation. Respond in the speaker's language unless asked otherwise.
            Lead with the answer. Use natural, concise spoken sentences and plain text.
            Ask a focused follow-up when missing information changes the answer.
            """
        let answer = try await ChatTransport.receive(
            Exchange(), route: plan.route, service: plan.chat, system: instructions,
            messages: messages, tools: [], effort: plan.effort, stream: plan.chat.stream,
            budget: ["high", "xhigh", "max"].contains(plan.effort) ? 8_192 : 3_072,
            onDelta: { next in
                if !Task.isCancelled { await delta(next) }
            })
        try Task.checkCancellation()
        guard answer.calls.isEmpty else { throw VeyFault.toolDenied }
        return TurnReply(text: answer.text, incomplete: answer.incomplete)
    }
}

@MainActor
protocol VoicePlayback: AnyObject {
    func play(_ text: String, output: TurnPlan.Playback, language: String) async throws
    func stop()
}

@MainActor @Observable
final class VoiceTurns {
    enum Stage: Equatable {
        case idle, ready, preparing, listening, held, transcribing, reviewing, answering, speaking
    }

    private(set) var active = false
    private(set) var history = [VoiceExchange]()
    private(set) var question = ""
    private(set) var answer = ""
    private(set) var notice: String?
    private let mic = Dictation()
    @ObservationIgnored private weak var boundary: VoiceBoundary?
    private var work = Stage.ready

    @ObservationIgnored private let gateway: any VoiceAnswering
    @ObservationIgnored private let makeInput: @MainActor (TurnPlan) -> any DictationSource
    @ObservationIgnored private let makeOutput: @MainActor () -> any VoicePlayback
    @ObservationIgnored private var plan: TurnPlan?
    @ObservationIgnored private var player: (any VoicePlayback)?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt64 = 0

    init(
        gateway: any VoiceAnswering = TurnChat(),
        makeInput: @escaping @MainActor (TurnPlan) -> any DictationSource = { $0.capture() },
        makeOutput: @escaping @MainActor () -> any VoicePlayback = { TurnReader() }
    ) {
        self.gateway = gateway
        self.makeInput = makeInput
        self.makeOutput = makeOutput
    }

    var stage: Stage {
        guard active else { return .idle }
        if mic.preparing { return .preparing }
        if mic.releasePending && mic.recording { return .held }
        if mic.recording { return .listening }
        if mic.transcribing { return .transcribing }
        return work
    }

    var draft: String { mic.partial }
    var feedback: String? { mic.failure ?? notice }
    var streamingInput: Bool { mic.streaming }
    var needsReview: Bool { plan?.reviewEachTurn == true }

    func edit(_ speech: String) {
        guard stage == .reviewing else { return }
        question = speech
        notice = nil
    }

    func confirm() {
        guard stage == .reviewing else { return }
        submit(question, token: generation, approved: true)
    }

    func start(_ plan: TurnPlan, boundary: VoiceBoundary? = nil) {
        end()
        self.boundary = boundary
        boundary?.observe(self) { $0.end() }
        self.plan = plan
        active = true
    }

    /// The only transition that can request microphone permission. Starting a
    /// call and ending an answer both leave the microphone off.
    func listen() {
        guard active, let plan, [.ready, .answering, .speaking].contains(stage) else { return }
        interrupt()
        let token = generation
        let source = makeInput(plan)
        // The user must finish even if the native recognizer reports an early final result.
        mic.begin(source: source, streaming: plan.streamingASR, waitForRelease: true) { [weak self] text in
            self?.submit(text, token: token)
        }
    }

    func finishInput() {
        if [.preparing, .listening, .held].contains(stage) { mic.finish() }
    }

    /// Stop the current recording, request, or player. A completed answer stays visible
    /// if the user interrupts its playback. Partial work never enters the next prompt.
    func interrupt() {
        generation &+= 1
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        mic.cancel()
        mic.failure = nil
        question = ""
        answer = ""
        notice = nil
        work = .ready
    }

    func end() {
        boundary?.remove(self)
        boundary = nil
        interrupt()
        active = false
        plan = nil
        history.removeAll(keepingCapacity: false)
    }

    private func submit(_ speech: String, token: UInt64, approved: Bool = false) {
        guard token == generation, active, let plan else { return }
        let text = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if plan.reviewEachTurn && !approved {
            question = text
            work = .reviewing
            return
        }
        guard text.utf8.count <= 16_384 else {
            notice = L("This voice turn is too long. Try a shorter phrase.")
            return
        }
        let context = history
        let gateway = gateway
        question = text
        answer = ""
        work = .answering
        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let response = try await gateway.reply(plan: plan, history: context, text: text) {
                    [weak self] delta in
                    guard let self, token == self.generation, self.work == .answering else { return }
                    if self.answer.utf8.count + delta.utf8.count <= 32_768 { self.answer += delta }
                }
                try Task.checkCancellation()
                guard let self, token == self.generation, self.active else { return }
                let reply = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !reply.isEmpty else { throw VeyFault.native("no_text") }
                guard reply.utf8.count <= 32_768 else { throw NetworkFault.tooLarge }
                if response.incomplete {
                    self.notice = L("The reply was cut short. It will not be read aloud or reused.")
                    self.answer = reply
                } else {
                    self.remember(question: text, answer: reply)
                    self.question = ""
                    self.answer = ""
                    if case .text = plan.output {
                        self.work = .ready
                    } else {
                        let speaker = self.makeOutput()
                        self.player = speaker
                        self.work = .speaking
                        try Task.checkCancellation()
                        try await speaker.play(reply, output: plan.output, language: plan.language)
                    }
                }
            } catch {
                guard let self, token == self.generation, !Task.isCancelled else { return }
                self.notice =
                    self.work == .speaking
                    ? L("Could not play the reply. You can read it here.")
                    : describe(error)
                self.question = ""
                self.answer = ""
            }
            guard let self, token == self.generation else { return }
            self.player = nil
            self.task = nil
            self.work = .ready
        }
    }

    private func remember(question: String, answer: String) {
        history.append(VoiceExchange(question: question, answer: answer))
        while history.count > 6 || (history.count > 1 && history.reduce(0, { $0 + $1.size }) > 32_768) {
            history.removeFirst()
        }
    }

    deinit {
        task?.cancel()
    }
}
