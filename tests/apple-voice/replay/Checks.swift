// SPDX-License-Identifier: MIT
// These aliases only exist in the executable test build. All requests use
// synthetic WAV data and terminate in memory before any URLSession work.
import Foundation
import Speech

private func check(_ value: Bool, line: UInt = #line) {
    precondition(value, "Replay check failed at line \(line)")
}

@MainActor private func eventually(_ condition: () -> Bool, line: UInt = #line) async throws {
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition() {
        check(ContinuousClock.now < limit, line: line)
        try await Task.sleep(for: .milliseconds(2))
    }
}

@MainActor final class FakeOutput {
    static var players = [FakeOutput]()
    let url: URL
    var seconds = 0.0
    var paused = false
    var stopped = false
    var completion: ((Bool) -> Void)?

    init(url: URL) throws {
        self.url = url
        Self.players.append(self)
    }
    func play(from offset: Double, finished: @escaping (Bool) -> Void) throws {
        seconds = offset
        completion = finished
    }
    func pause() { paused = true }
    func stop() { stopped = true }
}

@MainActor final class SilentReader {
    static let shared = SilentReader()
    func stop() {}
}

@MainActor final class Request {
    let url: URL
    var requiresOnDeviceRecognition = false
    var shouldReportPartialResults = true
    var addsPunctuation = false
    var taskHint = SFSpeechRecognitionTaskHint.unspecified
    init(url: URL) { self.url = url }
}

@MainActor final class Recognition {
    struct Result: Sendable {
        let isFinal: Bool
        let formattedString: String
        var bestTranscription: Self { self }
    }

    static var status = SFSpeechRecognizerAuthorizationStatus.notDetermined
    static var permission: (@Sendable (SFSpeechRecognizerAuthorizationStatus) -> Void)?
    static var supported = true
    static var tasks = [Recognition]()
    static var prompts = 0
    static func authorizationStatus() -> SFSpeechRecognizerAuthorizationStatus { status }
    static func requestAuthorization(_ update: @Sendable @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void)
    {
        prompts += 1
        permission = update
    }
    let locale: Locale
    var isAvailable = true
    var supportsOnDeviceRecognition: Bool { Self.supported }
    var request: Request?
    var reply: (@Sendable (Result?, Error?) -> Void)?
    var cancelled = false
    init?(locale: Locale) { self.locale = locale }
    func recognitionTask(
        with request: Request, resultHandler: @escaping @Sendable (Result?, Error?) -> Void
    ) -> Recognition {
        check(request.requiresOnDeviceRecognition && !request.shouldReportPartialResults)
        check(request.taskHint == .dictation && request.url.isFileURL)
        self.request = request
        reply = resultHandler
        Self.tasks.append(self)
        return self
    }
    func cancel() { cancelled = true }
}

extension FileSpeech {
    typealias SFSpeechRecognizer = Recognition
    typealias SFSpeechURLRecognitionRequest = Request
}

extension RecordedSpeech {
    typealias RecordingOutput = FakeOutput
    typealias MediaEngine = FileService
    typealias VoiceReader = SilentReader
}

private struct FileTransport: MediaTransport {
    func wait(seconds: Int) async throws { fatalError("Unexpected polling") }
    func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try await FileService.respond(request, route: route)
    }
}

@MainActor enum FileService {
    static var beforeUpload: (() async throws -> Void)?
    static var requests = 0
    static var uploads = 0
    static var output = "recognized"
    static var hold = false
    static var delayed: CheckedContinuation<String, Never>?
    static var fail = false
    static var lastQuery: String?
    static var completed = 0

    static func respond(_ request: URLRequest, route: ServiceRoute) async throws -> (Data, HTTPURLResponse) {
        check(route.proxyID == "proxy" && route.proxyURL != nil && !route.directOnProxyAuth)
        check(request.url?.host == "example.test" && request.httpMethod == "POST")
        check(request.httpBody == fixture())
        check(route.beforeResume != nil)
        try await beforeUpload?()
        try await route.beforeResume?()
        uploads += 1
        lastQuery = request.url?.query
        if fail { throw NetworkFault.http(407) }
        let data = try JSONSerialization.data(withJSONObject: [
            "results": ["channels": [["alternatives": [["transcript": output]]]]]
        ])
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    static func transcribe(_ file: URL, route: ServiceRoute, language: String) async throws -> String {
        requests += 1
        defer { completed += 1 }
        let result = try await MediaClient(route: route, transport: FileTransport()).transcribe(
            file, language: language)
        if hold { return await withCheckedContinuation { delayed = $0 } }
        return result
    }
}

private func fixture() -> Data {
    // One second of silent 16 kHz mono signed PCM16.
    var bytes = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }
    bytes.append(contentsOf: "RIFF".utf8)
    append(UInt32(32_036))
    bytes.append(contentsOf: "WAVEfmt ".utf8)
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(16_000))
    append(UInt32(32_000))
    append(UInt16(2))
    append(UInt16(16))
    bytes.append(contentsOf: "data".utf8)
    append(UInt32(32_000))
    bytes.append(Data(count: 32_000))
    return bytes
}

@main @MainActor
private enum ReplayChecks {
    static func save(_ library: RecordingLibrary, temporary: Bool = false) async throws -> VoiceClip {
        let url = try await library.reserve(fileExtension: "wav", temporary: temporary)
        try fixture().write(to: url)
        return try await library.keep(url, mode: "flux", language: "zh-HK", partial: true)
    }

    static func session() -> Session {
        let app = Session()
        var service = Service.preset(.transcription)
        service.baseURL = "https://example.test:9443/speech"
        service.keyID = "asr"
        service.proxyID = "proxy"
        service.directOnProxyAuth = true
        app.prefs.services = [service]
        app.prefs.proxies = [ProxyProfile(id: "proxy", name: "First", secretID: "chat")]
        app.prefs.speechMode = "remote"
        return app
    }

    static func open(_ app: Session, _ clip: VoiceClip, _ library: RecordingLibrary) -> RecordedSpeech {
        let speech = RecordedSpeech(clip: clip, scope: RecordingScope(app), app: app, library: library)
        speech.open()
        return speech
    }

    static func scope(_ clip: VoiceClip, temporary: VoiceClip) throws {
        let app = session()
        func target() -> RecordingDestination? { RecordingDestination.selected(app, clip: clip) }
        check(RecordingScope(app).allows(nil) && RecordingScope(app).allows(clip))
        check(!RecordingScope(app).allows(temporary))
        check(RecordingDestination.selected(app, clip: temporary) == nil)
        let initial = try require(target())
        check(initial.endpoint == "https://example.test:9443")
        check(initial.service.model == "nova-3" && initial.proxy?.name == "First")
        app.current.privateMode = true
        check(target() == nil && !RecordingScope(app).allows(nil) && !RecordingScope(app).allows(clip))
        check(RecordingScope(app).allows(temporary))
        app.current.privateMode = false
        app.current.deviceOnly = true
        check(target() == nil)
        app.current.deviceOnly = false
        app.prefs.speechMode = "quality"
        check(target() == nil)
        app.prefs.speechMode = "remote"
        var fallback = initial.service
        fallback.id = "backup"
        fallback.priority = 1
        app.prefs.services.append(fallback)
        for model in ["flux-general-multi", "FLUX-general-en", "Flux", ".", "nova-3&extra=1", ""] {
            app.prefs.services[0].model = model
            check(target() == nil)
        }
        app.prefs.services[0].model = "whisper-local"
        check(target()?.service.model == "whisper-local")
        app.prefs.services[0].keyID = nil
        check(target() == nil)
        app.prefs.services[0] = initial.service
        app.prefs.proxies.removeAll()
        check(target() == nil)
        for (tag, locale) in [("zh", "zh-CN"), ("en", "en-US"), ("ja", "ja-JP")] {
            check(RecordedSpeech.language("auto", appCode: tag) == locale)
            check(RecordedSpeech.language("zh_HK", appCode: tag) == "zh-HK")
        }
    }

    static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw VeyFault.malformed }
        return value
    }

    static func playback(_ library: RecordingLibrary, _ clip: VoiceClip) async throws {
        let app = session()
        let speech = open(app, clip, library)
        await speech.verify()
        check(FakeOutput.players.isEmpty && FileService.requests == 0 && Recognition.prompts == 0)
        speech.togglePlayback()
        try await eventually { speech.phase == .playing }
        let first = try require(FakeOutput.players.last)
        check(first.url == clip.url)
        first.seconds = 0.38
        try await eventually { speech.elapsed == 0.38 }
        speech.togglePlayback()
        check(first.paused && first.stopped && speech.phase == .paused)
        speech.togglePlayback()
        try await eventually { speech.phase == .playing }
        let second = try require(FakeOutput.players.last)
        check(second !== first && second.seconds == 0.38)
        first.completion?(false)
        check(speech.phase == .playing && speech.message == nil)
        second.completion?(true)
        check(speech.phase == .idle && second.stopped && speech.elapsed == 0)
        speech.togglePlayback()
        try await eventually { speech.phase == .playing }
        app.voiceBoundary.revoke()
        check(!speech.current && speech.phase == .idle && FakeOutput.players.last?.stopped == true)
        speech.togglePlayback()
        check(speech.phase == .idle && FakeOutput.players.count == 3)
        check(FileService.requests == 0 && Recognition.tasks.isEmpty)
    }

    static func local(_ library: RecordingLibrary, _ clip: VoiceClip) async throws {
        let app = session()
        app.current.privateMode = true
        let speech = open(app, clip, library)
        Recognition.supported = false
        speech.retry(language: "zh-HK")
        try await eventually { !speech.busy }
        check(speech.message != nil && Recognition.prompts == 0)
        Recognition.supported = true
        speech.retry(language: "zh-HK")
        try await eventually { Recognition.prompts == 1 }
        speech.stop()
        Recognition.permission?(.authorized)
        try await Task.sleep(for: .milliseconds(20))
        check(Recognition.tasks.isEmpty && !speech.busy)
        Recognition.status = .denied
        speech.retry(language: "zh-HK")
        try await eventually { !speech.busy }
        check(speech.message == L("Allow speech recognition in system settings for on-device dictation."))
        Recognition.status = .notDetermined
        for requirePermission in [true, false] {
            if !requirePermission { Recognition.status = .authorized }
            do {
                _ = try await FileSpeech.recognize(language: "zh-HK", quality: true, timeout: .milliseconds(25)) {
                    try await library.file(for: clip)
                }
                check(false)
            } catch VeyFault.native("local_timeout") {}
        }
        check(Recognition.tasks.count == 1 && Recognition.tasks[0].cancelled)
        Recognition.status = .notDetermined
        speech.retry(language: "zh-HK")
        try await eventually { Recognition.prompts == 3 }
        Recognition.supported = false
        Recognition.permission?(.authorized)
        try await eventually { !speech.busy }
        check(Recognition.tasks.count == 1)
        Recognition.supported = true
        speech.retry(language: "zh-HK")
        try await eventually { Recognition.prompts == 4 }
        Recognition.status = .authorized
        Recognition.permission?(.authorized)
        try await eventually { Recognition.tasks.count == 2 }
        let first = Recognition.tasks[1]
        check(first.locale.identifier == "zh-HK" && first.request?.url == clip.url)
        first.reply?(.init(isFinal: false, formattedString: "partial"), nil)
        try await Task.sleep(for: .milliseconds(20))
        check(speech.transcript == nil && speech.busy)
        first.reply?(.init(isFinal: true, formattedString: "  試聽  "), nil)
        try await eventually { !speech.busy }
        check(speech.transcript == "試聽" && first.cancelled)
        speech.edit("edited")
        speech.retry(language: "ja-JP")
        try await eventually { Recognition.tasks.count == 3 }
        let second = Recognition.tasks[2]
        check(second.locale.identifier == "ja-JP")
        speech.stop()
        try await eventually { second.cancelled }
        second.reply?(.init(isFinal: true, formattedString: "stale"), nil)
        speech.retry(language: "zh-CN")
        try await eventually { Recognition.tasks.count == 4 }
        Recognition.tasks[3].reply?(nil, NSError(domain: "kAFAssistantErrorDomain", code: 1110))
        try await eventually { !speech.busy }
        check(speech.transcript == "edited" && speech.message == L("No speech was recognized."))
        speech.retry(language: "en-US")
        try await eventually { Recognition.tasks.count == 5 }
        Recognition.tasks[4].reply?(nil, NSError(domain: "kAFAssistantErrorDomain", code: 1107))
        try await eventually { !speech.busy }
        check(speech.transcript == "edited" && speech.message != L("No speech was recognized."))
        check(FileService.requests == 0 && app.draft.isEmpty)
        var accepted = 0
        speech.use({ _, _ in false }) { check(false) }
        try await eventually { !speech.busy }
        check(speech.current && speech.transcript == "edited")
        speech.use({ take, result in
            check(take == clip)
            app.draft = result
            return true
        }) { accepted += 1 }
        try await eventually { accepted == 1 }
        check(!speech.current && speech.transcript == nil && app.draft == "edited")
        check(try await library.file(for: clip) == clip.url)
    }

    static func compareRetries(_ library: RecordingLibrary, _ clip: VoiceClip) async throws {
        let app = session()
        app.current.privateMode = true
        func review() -> RecordedSpeech {
            let editor = RecordedSpeech(clip: clip, scope: RecordingScope(app), app: app,
                                        library: library, preview: "partial")
            editor.open()
            return editor
        }
        var speech = review()
        Recognition.status = .authorized
        func answer(_ words: String) async throws {
            let count = Recognition.tasks.count
            let prior = speech.showingPrevious
            speech.retry(language: "zh-HK")
            try await eventually { Recognition.tasks.count == count + 1 }
            speech.showPrevious(!prior)
            speech.edit("late edit")
            check(speech.showingPrevious == prior)
            Recognition.tasks[count].reply?(.init(isFinal: true, formattedString: words), nil)
            try await eventually { !speech.busy }
        }

        check(speech.unconfirmed && speech.previousLabel == nil)
        try await answer("first")
        check(speech.transcript == "first" && !speech.unconfirmed && speech.previousLabel == L("Previous text"))
        speech.edit("corrected")
        speech.showPrevious(true)
        check(speech.unconfirmed && speech.transcript == "partial")
        try await answer("same language")
        speech.showPrevious(true)
        check(!speech.unconfirmed && speech.transcript == "corrected")
        try await answer("corrected")
        try await answer("different language")
        speech.showPrevious(true)
        check(speech.previousLabel == L("My edits") && speech.transcript == "corrected")
        speech.close()

        speech = review()
        try await answer("first")
        speech.showPrevious(true)
        speech.edit("手工校正")
        speech.showPrevious(false)
        check(speech.transcript == "first" && !speech.unconfirmed)
        try await answer("second")
        try await answer("third")
        check(speech.previousLabel == L("My edits") && speech.transcript == "third")
        speech.showPrevious(true)
        try await answer("  ")
        check(speech.unconfirmed && speech.transcript == "手工校正" && speech.message != nil)
        speech.showPrevious(false)
        check(speech.transcript == "third")
        speech.edit("latest correction")
        try await answer("fourth")
        speech.showPrevious(true)
        check(!speech.unconfirmed && speech.transcript == "latest correction")
        check(app.draft.isEmpty && FileService.requests == 0)
        speech.use({ take, text in
            check(take == clip)
            app.draft = text
            return true
        }) {}
        try await eventually { !speech.busy }
        check(app.draft == "latest correction" && speech.previousLabel == nil && speech.transcript == nil)
        check(!speech.showingPrevious && !speech.current && !speech.unconfirmed)
    }

    static func remote(_ library: RecordingLibrary, _ clip: VoiceClip) async throws {
        let app = session()
        let speech = open(app, clip, library)
        let target = try require(RecordingDestination.selected(app, clip: clip))
        app.prefs.proxies[0].secretID = "tts"
        speech.retry(language: "en-US", destination: target)
        check(!speech.busy && FileService.requests == 0)
        app.prefs.proxies[0].secretID = "chat"
        speech.retry(language: "ja-JP", destination: target)
        speech.retry(language: "ja-JP", destination: target)
        try await eventually { !speech.busy }
        check(FileService.requests == 1 && FileService.uploads == 1)
        check(FileService.lastQuery == "model=nova-3&language=ja&smart_format=true")
        check(speech.transcript == "recognized" && app.draft.isEmpty)
        speech.edit("kept edit")
        speech.edit(String(repeating: "界", count: 100_000))
        check(speech.transcript == "kept edit")
        FileService.output = "   "
        speech.retry(language: "en-US", destination: target)
        try await eventually { !speech.busy }
        check(speech.transcript == "kept edit" && speech.message == L("No speech was recognized."))
        FileService.output = "new"
        FileService.fail = true
        speech.retry(language: "en-US", destination: target)
        try await eventually { !speech.busy }
        check(speech.transcript == "kept edit" && speech.message == describe(NetworkFault.http(407)))
        check(FileService.uploads == 3 && FileService.requests == 3)
        FileService.fail = false
        FileService.beforeUpload = { app.prefs.services[0].baseURL = "https://other.test" }
        speech.retry(language: "zh-HK", destination: target)
        try await eventually { !speech.busy }
        check(FileService.uploads == 3 && speech.transcript == "kept edit")
        app.prefs.services[0] = target.service
        FileService.beforeUpload = { app.current.deviceOnly = true }
        speech.retry(language: "en-US", destination: target)
        try await eventually { !speech.busy }
        check(FileService.uploads == 3 && speech.transcript == "kept edit")
        app.current.deviceOnly = false
        FileService.beforeUpload = nil
        FileService.hold = true
        speech.retry(language: "zh-HK", destination: target)
        try await eventually { FileService.delayed != nil }
        speech.stop()
        FileService.hold = false
        speech.retry(language: "en-US", destination: target)
        try await eventually { !speech.busy }
        FileService.delayed?.resume(returning: "late answer")
        FileService.delayed = nil
        try await eventually { FileService.completed == FileService.requests }
        check(speech.transcript == "new" && app.draft.isEmpty)
        let uploads = FileService.uploads
        speech.showPrevious(true)
        check(speech.transcript == "kept edit" && speech.previousLabel == L("My edits"))
        speech.showPrevious(false)
        check(speech.transcript == "new" && FileService.uploads == uploads)
        FileService.hold = true
        speech.retry(language: "zh-HK", destination: target)
        try await eventually { FileService.delayed != nil }
        app.current.id = uuid()
        FileService.delayed?.resume(returning: "wrong thread")
        FileService.delayed = nil
        FileService.hold = false
        try await eventually { !speech.busy }
        check(speech.transcript == "new" && !speech.current)
        app.voiceBoundary.revoke()
        check(speech.transcript == nil && speech.previousLabel == nil && app.draft.isEmpty)
        check(try await library.file(for: clip) == clip.url)
    }

    static func deletion(_ library: RecordingLibrary, _ clip: VoiceClip) async throws {
        let app = session()
        let speech = open(app, clip, library)
        let target = try require(RecordingDestination.selected(app, clip: clip))
        let uploads = FileService.uploads
        FileService.beforeUpload = { try await library.discard(clip.url) }
        speech.retry(language: "zh-CN", destination: target)
        try await eventually { !speech.busy }
        check(FileService.uploads == uploads && speech.transcript == nil)
        await speech.verify()
        check(!speech.available && speech.message != nil)
        speech.close()
        FileService.beforeUpload = nil

        let expired = try await save(library)
        let old = open(app, expired, library)
        old.togglePlayback()
        try await eventually { old.phase == .playing }
        try await library.discard(expired.url)
        await old.verify()
        check(!old.available && FakeOutput.players.last?.stopped == true)
        old.close()

        let pending = try await save(library)
        let waiting = open(app, pending, library)
        FileService.hold = true
        waiting.retry(language: "zh-HK", destination: target)
        try await eventually { FileService.delayed != nil }
        try await library.discard(pending.url)
        FileService.delayed?.resume(returning: "expired")
        FileService.delayed = nil
        FileService.hold = false
        try await eventually { !waiting.busy }
        check(waiting.transcript == nil && waiting.message != nil)
        waiting.close()

        let next = try await save(library)
        let detail = open(app, next, library)
        detail.togglePlayback()
        try await eventually { detail.phase == .playing }
        var removed = [VoiceClip]()
        detail.delete { removed.append($0) }
        detail.delete { removed.append($0) }
        try await eventually { removed.count == 1 }
        check(removed == [next] && !detail.available && FakeOutput.players.last?.stopped == true)
        check(try await library.recordings().isEmpty)
        detail.close()
    }

    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let library = RecordingLibrary(root: directory.appendingPathComponent("Takes"))
        let clip = try await save(library)
        let temporary = try await save(library, temporary: true)
        try scope(clip, temporary: temporary)
        try await playback(library, clip)
        try await local(library, temporary)
        try await compareRetries(library, temporary)
        try await remote(library, clip)
        try await deletion(library, clip)
        try await library.endTemporary()
        print(
            "PASS offline recording scope, playback, permissions, cancellation, retries, edits, draft and deletion")
    }
}
