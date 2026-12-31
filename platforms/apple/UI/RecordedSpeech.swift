// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation
import Observation
import Speech

#if os(macOS)
    import CoreAudio
#endif

/// The displayed destination contains no resolved credentials. Recheck it at
/// the tap, after waiting for a network slot, and before publishing a result.
struct RecordingDestination: Equatable, Sendable {
    let service: Service
    let proxy: ProxyProfile?
    let endpoint: String

    @MainActor static func selected(_ app: Session, clip: VoiceClip) -> Self? {
        guard !clip.temporary, !app.current.privateMode, !app.localChatOnly, app.prefs.speechMode == "remote",
            let current = app.prefs.actionService(.transcription), let service = try? current.validated(),
            service.provider == "deepgram", service.keyID?.isEmpty == false,
            !service.model.lowercased().hasPrefix("flux-"),
            ![".", "..", "flux"].contains(service.model.lowercased()),
            service.model.range(of: #"\A[A-Za-z0-9_.-]+\z"#, options: .regularExpression) != nil,
            let url = URL(string: service.baseURL), let scheme = url.scheme, let host = url.host
        else { return nil }
        let proxy = app.prefs.proxies.first { $0.id == service.proxyID }
        let endpoint = scheme + "://" + host + (url.port.map { ":\($0)" } ?? "")
        return Self(service: service, proxy: proxy, endpoint: endpoint)
    }
}

struct RecordingScope: Equatable, Sendable {
    let thread: String
    let revision: UInt64
    let privateChat: Bool
    let localOnly: Bool

    @MainActor init(_ app: Session) {
        thread = app.current.id
        revision = app.voiceBoundary.revision
        privateChat = app.current.privateMode
        localOnly = app.localChatOnly
    }

    func allows(_ clip: VoiceClip?) -> Bool {
        guard let clip else { return !privateChat }
        return privateChat == clip.temporary
    }
}

/// Both permission and recognition callbacks may arrive after cancellation or
/// never arrive. The stream holds at most one value and unblocks on either event.
@MainActor enum FileSpeech {
    private static func first<Value: Sendable>(
        _ pair: (
            stream: AsyncThrowingStream<Value, Error>, continuation: AsyncThrowingStream<Value, Error>.Continuation
        ),
        timeout: Duration
    ) async throws -> Value {
        let timer = Task {
            try await Task.sleep(for: timeout)
            pair.continuation.finish(throwing: VeyFault.native("local_timeout"))
        }
        defer {
            timer.cancel()
            pair.continuation.finish()
        }
        var iterator = pair.stream.makeAsyncIterator()
        let value = try await iterator.next()
        try Task.checkCancellation()
        guard let value else { throw VeyFault.native("local_speech") }
        return value
    }

    static func recognize(
        language: String, quality: Bool, timeout: Duration = .seconds(90),
        file: () async throws -> URL
    ) async throws -> String {
        try Task.checkCancellation()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
            recognizer.supportsOnDeviceRecognition
        else { throw VeyFault.native("local_speech") }

        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: break
        case .notDetermined:
            let pair = AsyncThrowingStream<Bool, Error>.makeStream(bufferingPolicy: .bufferingOldest(1))
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                pair.continuation.yield(status == .authorized)
                pair.continuation.finish()
            }
            guard try await first(pair, timeout: timeout) else { throw VeyFault.native("speech_permission") }
        default:
            throw VeyFault.native("speech_permission")
        }

        let url = try await file()
        try Task.checkCancellation()
        guard url.isFileURL, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw VeyFault.native("local_speech")
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = quality
        request.taskHint = .dictation
        let pair = AsyncThrowingStream<String, Error>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let task = recognizer.recognitionTask(with: request) { @Sendable result, error in
            if let error = error as NSError? {
                pair.continuation.finish(throwing: Dictation.recognitionFailure(error))
            } else if let result, result.isFinal {
                pair.continuation.yield(result.bestTranscription.formattedString)
                pair.continuation.finish()
            }
        }
        defer { task.cancel() }
        return try await first(pair, timeout: timeout)
    }
}

@MainActor private final class RecordingOutput: NSObject, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    private var finished: ((Bool) -> Void)?
    #if os(iOS)
        private var observers = [NSObjectProtocol]()
        private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    #else
        private var output = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        private var listener: AudioObjectPropertyListenerBlock?
    #endif

    init(url: URL) throws {
        player = try AVAudioPlayer(contentsOf: url)
        super.init()
        player.delegate = self
    }

    var seconds: Double { player.currentTime }

    func play(from offset: Double, finished: @escaping (Bool) -> Void) throws {
        self.finished = finished
        #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            previous = (session.category, session.mode, session.categoryOptions)
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            let outputs = session.currentRoute.outputs.map(\.uid)
            for name in [
                AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
                AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification,
            ] {
                observers.append(
                    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                        [weak self] event in
                        let category =
                            event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                            == AVAudioSession.RouteChangeReason.categoryChange.rawValue
                        Task { @MainActor in
                            // Ignore only our own activation on an unchanged output.
                            let current = AVAudioSession.sharedInstance()
                            if category, current.category == .playback, current.mode == .spokenAudio,
                                current.currentRoute.outputs.map(\.uid) == outputs
                            {
                                return
                            }
                            self?.finished?(true)
                        }
                    })
            }
        #else
            let change: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor in self?.finished?(true) }
            }
            guard
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, .main, change)
                    == noErr
            else { throw VeyFault.unavailable }
            listener = change
        #endif
        player.currentTime = offset
        guard player.play() else { throw VeyFault.unavailable }
    }

    func pause() { player.pause() }

    func stop() {
        finished = nil
        player.delegate = nil
        player.stop()
        #if os(iOS)
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            if let previous {
                self.previous = nil
                let session = AVAudioSession.sharedInstance()
                if session.category == .playback, session.mode == .spokenAudio {
                    try? session.setActive(false, options: .notifyOthersOnDeactivation)
                    try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
                }
            }
        #else
            if let listener {
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &output, .main, listener)
                self.listener = nil
            }
        #endif
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.finished?(flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in self?.finished?(false) }
    }
}

/// One visible take owns one action at a time. Its transcript stays in memory.
/// Only a successful, explicit draft action hands text back to the composer.
@MainActor @Observable
final class RecordedSpeech {
    enum Phase { case idle, opening, playing, paused, recognizing, applying, deleting }

    let clip: VoiceClip
    let scope: RecordingScope
    private let app: Session
    private let library: RecordingLibrary
    private(set) var phase = Phase.idle
    private(set) var elapsed = 0.0
    private(set) var available = true
    private(set) var message: String?
    private struct Version {
        var text: String
        var unconfirmed = false
        var edited = false
    }
    private var latest: Version?
    private var previous: Version?
    private(set) var showingPrevious = false
    private var displayed: Version? { showingPrevious ? previous : latest }
    var transcript: String? { displayed?.text }
    var unconfirmed: Bool { displayed?.unconfirmed == true }
    var previousLabel: String? {
        guard let previous else { return nil }
        return previous.edited ? L("My edits") : L("Previous text")
    }
    private static let textLimit = 256 * 1024
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var player: RecordingOutput?
    @ObservationIgnored private var active = false

    init(clip: VoiceClip, scope: RecordingScope, app: Session, library: RecordingLibrary = .shared,
         preview: String = "") {
        self.clip = clip
        self.scope = scope
        self.app = app
        self.library = library
        // A provisional caption belongs only to the recent clip. It never
        // enters the recording library, network payload or composer by itself.
        if scope.allows(clip), !preview.isEmpty, preview.utf8.count <= Self.textLimit {
            latest = Version(text: preview, unconfirmed: true)
        }
    }

    var current: Bool { active && available && scope == RecordingScope(app) && scope.allows(clip) }
    var busy: Bool { phase == .recognizing || phase == .deleting || phase == .applying }
    var words: String { transcript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    static func selectedLanguage(_ tag: String) -> String {
        switch tag.replacingOccurrences(of: "_", with: "-").lowercased() {
        case "en", "en-us": return "en-US"
        case "zh", "zh-hans", "zh-cn": return "zh-CN"
        case "zh-hk": return "zh-HK"
        case "ja", "ja-jp": return "ja-JP"
        default: return "auto"
        }
    }

    static func language(_ selection: String, appCode: String = Language.code) -> String {
        let selected = selectedLanguage(selection)
        if selected != "auto" { return selected }
        return appCode == "zh" ? "zh-CN" : appCode == "ja" ? "ja-JP" : "en-US"
    }

    func open() {
        active = true
        app.voiceBoundary.observe(self) { $0.close() }
    }

    func close() {
        active = false
        app.voiceBoundary.remove(self)
        stop()
        clearText()
        message = nil
    }

    private func clearText() {
        latest = nil
        previous = nil
        showingPrevious = false
    }

    func stop() {
        job?.cancel()
        job = nil
        player?.stop()
        player = nil
        elapsed = 0
        if phase != .deleting { phase = .idle }
    }

    func verify() async {
        guard current, phase != .deleting else { return }
        do { _ = try await library.file(for: clip) } catch {
            guard !Task.isCancelled, current, phase != .deleting else { return }
            stop()
            available = false
            clearText()
            message = L("This recording is no longer available.")
        }
    }

    private func file() async throws -> URL {
        try Task.checkCancellation()
        guard current else { throw CancellationError() }
        let url: URL
        do { url = try await library.file(for: clip) } catch { throw VeyFault.invalidFile }
        try Task.checkCancellation()
        guard current else { throw CancellationError() }
        return url
    }

    func togglePlayback() {
        guard current, !busy, phase != .opening else { return }
        if let player, phase == .playing {
            player.pause()
            let offset = player.seconds
            stop()
            elapsed = min(clip.seconds, max(0, offset))
            phase = .paused
            return
        }
        let offset = elapsed
        let remaining = clip.seconds - offset
        message = nil
        phase = .opening
        job = Task { [weak self] in
            do {
                guard let url = try await self?.file() else { return }
                try Task.checkCancellation()
                VoiceReader.shared.stop()
                let audio = try RecordingOutput(url: url)
                self?.player = audio
                try audio.play(from: offset) { [weak self, weak audio] success in
                    guard let self, let audio, self.player === audio else { return }
                    self.stop()
                    if !success { self.message = L("Couldn’t play this recording.") }
                }
                guard !Task.isCancelled else { return }
                self?.phase = .playing
                // The system can lose the delegate callback on an audio reset.
                let deadline = ContinuousClock.now.advanced(by: .seconds(remaining + 5))
                while self != nil {
                    try await Task.sleep(for: .milliseconds(200))
                    guard let self else { break }
                    guard self.current else { self.stop(); return }
                    guard ContinuousClock.now < deadline else { throw VeyFault.unavailable }
                    self.elapsed = min(self.clip.seconds, max(0, audio.seconds))
                }
                audio.stop()
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.stop()
                self.message = L("Couldn’t play this recording.")
            }
        }
    }

    private func validate(_ target: RecordingDestination) throws {
        try Task.checkCancellation()
        guard current, phase == .recognizing, RecordingDestination.selected(app, clip: clip) == target else {
            throw CancellationError()
        }
    }

    private func remote(_ target: RecordingDestination, language: String) async throws -> String {
        let url = try await file()
        try validate(target)
        var route = try app.prefs.route(target.service)
        guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
        // One explicit tap authorizes one upload through this route, even when
        // the proxy profile normally allows retrying without the proxy.
        route.directOnProxyAuth = false
        let previous = route.beforeResume
        route.beforeResume = { [weak self] in
            try await previous?()
            guard let self else { throw CancellationError() }
            _ = try await self.file()
            try await self.validate(target)
        }
        return try await MediaEngine.transcribe(url, route: route, language: language)
    }

    func retry(language selection: String, destination: RecordingDestination? = nil) {
        guard current, !busy else { return }
        if let destination, destination != RecordingDestination.selected(app, clip: clip) { return }
        stop()
        let language = Self.language(selection)
        message = nil
        phase = .recognizing
        job = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled {
                    self.phase = .idle
                    self.job = nil
                }
            }
            do {
                let value: String
                if let destination {
                    value = try await self.remote(destination, language: language)
                } else {
                    value = try await FileSpeech.recognize(
                        language: language, quality: self.app.prefs.onDeviceSpeechQuality
                    ) { try await self.file() }
                }
                _ = try await self.file()
                if let destination { try self.validate(destination) }
                guard value.utf8.count <= Self.textLimit else { throw NetworkFault.tooLarge }
                let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !result.isEmpty else { throw VeyFault.native("speech_empty") }
                self.showResult(result)
            } catch {
                guard !Task.isCancelled, self.current, !(error is CancellationError) else { return }
                self.message = Self.failure(error)
            }
        }
    }

    private static func failure(_ error: Error) -> String {
        switch error as? VeyFault {
        case .native("speech_empty"): return L("No speech was recognized.")
        case .native("speech_permission"):
            return L("Allow speech recognition in system settings for on-device dictation.")
        case .native("local_speech"):
            return L("On-device dictation is unavailable for this language. Choose an installed language.")
        case .native("local_timeout"): return L("On-device transcription timed out. Try again.")
        default: return describe(error)
        }
    }

    // Keep one alternative in this review only. Prefer corrections, even
    // when the user switched to the other version before trying again.
    private func showResult(_ result: String) {
        let versions = [displayed, showingPrevious ? latest : previous].compactMap { $0 }
        let matches = { (version: Version) in version.text.utf8.elementsEqual(result.utf8) }
        let alternatives = versions.filter {
            !matches($0) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        previous = alternatives.first(where: \.edited) ?? alternatives.first
        latest = Version(text: result, edited: versions.contains { $0.edited && matches($0) })
        showingPrevious = false
    }

    func showPrevious(_ selected: Bool) {
        guard current, !busy, previous != nil else { return }
        showingPrevious = selected
    }

    func edit(_ text: String) {
        guard current, !busy, var version = displayed, !version.text.utf8.elementsEqual(text.utf8) else { return }
        guard text.utf8.count <= Self.textLimit else {
            message = L("This file or response exceeds the size limit.")
            return
        }
        version.text = text
        version.edited = true
        if showingPrevious { previous = version } else { latest = version }
        message = nil
    }

    func use(_ accept: @escaping (VoiceClip, String) -> Bool, done: @escaping () -> Void) {
        guard current, !busy, !words.isEmpty else { return }
        stop()
        phase = .applying
        job = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                _ = try await self.file()
                self.phase = .idle
                self.job = nil
                if accept(self.clip, self.words) {
                    self.close()
                    done()
                } else {
                    self.message = L("Couldn’t add the transcript to this draft. You can still copy it.")
                }
            } catch {
                guard !Task.isCancelled, self.current else { return }
                self.stop()
                self.message = L("This recording is no longer available.")
            }
        }
    }

    func delete(removed: @escaping (VoiceClip) -> Void) {
        guard current, phase != .deleting, phase != .applying else { return }
        stop()
        phase = .deleting
        // Once confirmed, finish deleting even if the sheet is dismissed.
        Task {
            do {
                let url = try await library.file(for: clip)
                try await library.discard(url)
                available = false
                clearText()
                removed(clip)
            } catch {
                phase = .idle
                message = L("Couldn’t delete the recording. Try again.")
            }
        }
    }
}
