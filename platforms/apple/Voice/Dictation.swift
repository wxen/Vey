// SPDX-License-Identifier: MIT
import Foundation
import Observation

/// Revocation is synchronous on the session's main actor. In-flight work can
/// stop before SwiftUI next renders, even if the selected ID changes back.
@MainActor @Observable
final class VoiceBoundary {
    private struct Listener {
        weak var owner: AnyObject?
        let stop: @MainActor () -> Void
    }

    private(set) var revision: UInt64 = 0
    @ObservationIgnored private var listeners = [ObjectIdentifier: Listener]()

    /// In-progress speech input is an unsent change, unlike voice playback.
    var dictating: Bool { listeners.values.contains { $0.owner is Dictation } }

    func observe<T: AnyObject>(_ owner: T, stop: @escaping @MainActor (T) -> Void) {
        listeners = listeners.filter { $0.value.owner != nil }
        listeners[ObjectIdentifier(owner)] = Listener(owner: owner) { [weak owner] in
            if let owner { stop(owner) }
        }
    }

    func remove(_ owner: AnyObject) {
        listeners.removeValue(forKey: ObjectIdentifier(owner))
    }

    func revoke() {
        revision &+= 1
        let active = listeners.values
        listeners.removeAll()
        for listener in active { listener.stop() }
    }
}

enum DictationEvent: Sendable {
    case interim(String)
    case complete(String)
    case failed(Error)
}

typealias DictationUpdate = @MainActor @Sendable (DictationEvent) -> Void

/// Each press owns a new source. No callback can be rebound to another conversation.
protocol DictationSource: Sendable {
    func start(update: @escaping DictationUpdate) async throws
    func pauseCapture() async
    func finish() async throws -> String?
    func invalidate()
    func close() async
}

/// Cancel synchronously, including while an actor is awaiting OS authorization.
final class DictationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var valid = true
    private var tasks = [Task<Void, Never>]()
    func track(_ task: Task<Void, Never>) {
        lock.lock()
        let active = valid
        if active { tasks.append(task) }
        lock.unlock()
        if !active { task.cancel() }
    }
    func invalidate() {
        lock.lock()
        valid = false
        let pending = tasks
        tasks.removeAll()
        lock.unlock()
        for task in pending { task.cancel() }
    }
    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if !valid { throw CancellationError() }
    }
}

@MainActor @Observable
final class Dictation {
    private enum Phase { case idle, preparing, listening, held, finishing }

    private var phase = Phase.idle
    var preparing: Bool { phase == .preparing }
    var recording: Bool { phase == .listening || phase == .held }
    var transcribing: Bool { phase == .preparing || phase == .finishing }
    private(set) var partial = ""
    private(set) var streaming = false
    private(set) var releasePending = false
    var failure: String?

    @ObservationIgnored private weak var boundary: VoiceBoundary?
    @ObservationIgnored private var source: (any DictationSource)?
    @ObservationIgnored private var waitForRelease = false
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var complete: ((String) -> Void)?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var cleanup: Task<Void, Never>?

    /// Set the pending state before returning to the gesture. A quick release can
    /// now cancel authorization even if the task has not started executing.
    func begin(
        prefs: Preferences, waitForRelease: Bool? = nil, localOnly: Bool = false,
        boundary: VoiceBoundary? = nil, complete: @escaping (String) -> Void
    ) {
        guard phase == .idle else { return }
        do {
            let selected: any DictationSource
            let stream: Bool
            if !localOnly && prefs.speechMode == "remote" {
                guard let service = prefs.ordered(.transcription).first else { throw VeyFault.noProvider }
                let route = try prefs.route(service)
                guard route.provider == "deepgram" else { throw VeyFault.config }
                guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
                stream = route.model.hasPrefix("flux-")
                if stream {
                    selected = FluxSpeech(route: route, locale: prefs.voiceLanguage)
                } else {
                    selected = AppleSpeech(mode: .file(route))
                }
            } else {
                stream = false
                let system = Language.code == "zh" ? "zh-CN" : Language.code == "ja" ? "ja-JP" : "en-US"
                selected = AppleSpeech(
                    mode: .local(
                        language: prefs.voiceLanguage == "auto" ? system : prefs.voiceLanguage,
                        quality: prefs.onDeviceSpeechQuality))
            }
            VoiceReader.shared.stop()
            begin(
                source: selected, streaming: stream,
                waitForRelease: waitForRelease ?? (prefs.voiceGesture == "hold"),
                boundary: boundary, complete: complete)
        } catch {
            failure = message(for: error)
        }
    }

    /// Compatibility entry for asynchronous callers.
    func start(
        prefs: Preferences, localOnly: Bool = false, boundary: VoiceBoundary? = nil,
        complete: @escaping (String) -> Void
    ) async {
        guard phase == .idle, !Task.isCancelled else { return }
        begin(prefs: prefs, localOnly: localOnly, boundary: boundary, complete: complete)
        let active = operation
        await withTaskCancellationHandler {
            await active?.value
        } onCancel: {
            active?.cancel()
        }
    }

    func begin(
        source: any DictationSource, streaming: Bool = false, waitForRelease: Bool = false,
        limit: Duration = .seconds(55), boundary: VoiceBoundary? = nil,
        complete: @escaping (String) -> Void
    ) {
        guard phase == .idle else { return }
        self.boundary = boundary
        boundary?.observe(self) { capture in
            capture.cancel()
            capture.failure = nil
        }
        generation &+= 1
        let token = generation
        let previous = cleanup
        self.source = source
        self.complete = complete
        self.streaming = streaming
        self.waitForRelease = waitForRelease
        partial = ""
        failure = nil
        phase = .preparing
        operation = Task { [weak self] in
            await previous?.value
            do {
                try Task.checkCancellation()
                try await source.start { [weak self] event in
                    self?.receive(event, token: token)
                }
                try Task.checkCancellation()
                guard let self, self.generation == token, self.phase == .preparing else { return }
                self.phase = .listening
                self.stopTask = Task { [weak self] in
                    do { try await Task.sleep(for: limit) } catch { return }
                    guard let self, self.generation == token, self.phase == .listening else { return }
                    if self.waitForRelease {
                        // The duration limit may stop capture but cannot approve a pending upload.
                        self.releasePending = true
                        await source.pauseCapture()
                    } else {
                        self.finish()
                    }
                }
            } catch {
                guard let self, self.generation == token, self.phase != .held else { return }
                self.fail(error)
            }
        }
    }

    func finish() {
        if phase == .preparing {
            cancel()
            return
        }
        if phase == .held {
            commit(partial)
            return
        }
        guard phase == .listening, let source else { return }
        phase = .finishing
        stopTask?.cancel()
        stopTask = nil
        let token = generation
        operation = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await source.finish()
                try Task.checkCancellation()
                guard let self, self.generation == token, self.phase == .finishing else { return }
                self.commit(result ?? self.partial)
            } catch {
                guard let self, self.generation == token, self.phase != .held else { return }
                self.fail(error)
            }
        }
    }

    private func receive(_ event: DictationEvent, token: UInt64) {
        guard token == generation, phase != .idle, phase != .held else { return }
        switch event {
        case .interim(let text): partial = text
        case .complete(let text):
            let final = text.isEmpty ? partial : text
            if waitForRelease && phase != .finishing {
                // Speech can end before a finger lifts. Keep the result tentative
                // so sliding away still discards it without touching the draft.
                partial = final
                phase = .held
                releasePending = true
                stopTask?.cancel()
                stopTask = nil
                releaseSource()
            } else {
                commit(final)
            }
        case .failed(let error): fail(error)
        }
    }

    private func message(for error: Error) -> String {
        switch error as? VeyFault {
        case .permission: return L("Allow microphone access in system settings to dictate.")
        case .native("speech_permission"):
            return L("Allow speech recognition in system settings for on-device dictation.")
        case .native("local_speech"):
            return L("On-device dictation is unavailable for this language. Choose an installed language.")
        case .native("no_speech"): return L("No speech was recognized.")
        default: return describe(error)
        }
    }

    private func fail(_ error: Error) {
        if !(error is CancellationError) && !Task.isCancelled { failure = message(for: error) }
        cancel()
    }

    private func commit(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let callback = complete
        cancel()
        if words.isEmpty { failure = L("No speech was recognized.") } else { callback?(words) }
    }

    func cancel() {
        boundary?.remove(self)
        boundary = nil
        generation &+= 1
        phase = .idle
        streaming = false
        releasePending = false
        operation?.cancel()
        operation = nil
        stopTask?.cancel()
        stopTask = nil
        complete = nil
        partial = ""
        releaseSource()
    }

    private func releaseSource() {
        if let source {
            source.invalidate()
            self.source = nil
            let previous = cleanup
            // Do not hand a running audio session to a subsequent press.
            cleanup = Task {
                await previous?.value
                await source.close()
            }
        }
    }

    deinit {
        operation?.cancel()
        stopTask?.cancel()
        if let capture = source {
            capture.invalidate()
            Task { await capture.close() }
        }
    }
}

extension Preferences {
    /// Older presets used the long spelling. Network input is selected separately.
    var onDeviceSpeechQuality: Bool { speechMode != "fast" && speechMode != "performance" }
}
