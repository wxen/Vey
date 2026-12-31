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

/// A retry can replace only the exact dictation insertion it owns. No
/// asynchronous recognition result may overwrite a keyboard edit.
struct DictationInsertion: Equatable {
    let before: String
    let words: String
    var after: String { before + (before.isEmpty ? "" : " ") + words }
    func applies(to draft: String) -> Bool { draft.utf8.elementsEqual(after.utf8) }
    static func proposal(text: String, draft: String, previous: Self?, replace: Bool) -> Self? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        // A submitted message leaves an empty editor. Explicitly accepting
        // a new result starts a fresh draft without resurrecting its old prefix.
        if replace, !draft.isEmpty, let previous {
            guard previous.applies(to: draft) else { return nil }
            return Self(before: previous.before, words: words)
        }
        return Self(before: draft, words: words)
    }
}

/// Published separately so a meter tick cannot invalidate the editor or transcript.
@MainActor @Observable
final class DictationMeter {
    private(set) var seconds = 0.0
    private(set) var level = 0.0
    private(set) var peak = 0.0
    private(set) var stalled = false
    private(set) var writeFailed = false
    private(set) var liveState: DictationTake.LiveState?
    var hasFrames: Bool { seconds > 0 }
    @ObservationIgnored private var lastAdvance = 0.0

    func reset(now: Double) {
        seconds = 0; level = 0; peak = 0
        stalled = false; writeFailed = false; liveState = nil; lastAdvance = now
    }

    func refresh(_ take: DictationTake, now: Double) {
        let link = take.liveState
        if liveState != link { liveState = link }
        let sample = take.meter
        if sample.seconds > seconds {
            seconds = sample.seconds
            lastAdvance = now
            level = sample.level
            peak = sample.peak
            stalled = false
        } else if now - lastAdvance > 0.55 {
            if level != 0 { level = 0 }
            if now - lastAdvance > 1.25 && !stalled { stalled = true }
        }
        if take.writeFailed && !writeFailed { writeFailed = true }
    }
}

/// Holds no service or transcript. A successful save does not move the file
/// out from under the pending one-shot request.
struct DictationDeposit: Sendable {
    let library: RecordingLibrary
    let take: DictationTake
    let mode: String
    let language: String
    let temporary: Bool

    func retain(interrupted: Bool) async throws -> VoiceClip {
        await take.finalize()
        return try await library.keep(take.url, mode: mode, language: language,
                                      partial: interrupted || take.writeFailed)
    }

    func discard() async throws { try await library.discard(take.url) }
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
    private(set) var fileMode = false
    private(set) var releasePending = false
    var interruptedWhileHolding: Bool { releasePending && heldProblem != nil }
    private(set) var limited = false
    private(set) var startedPulse: UInt64 = 0
    private(set) var stoppedPulse: UInt64 = 0
    let meter = DictationMeter()
    private(set) var recent: VoiceClip?
    private(set) var recoveryMessage: String?
    private(set) var recoveryText = ""
    private(set) var unconfirmed = ""
    @ObservationIgnored private(set) var insertionOwner: String?
    var failure: String?

    @ObservationIgnored private var temporaryURL: URL?
    @ObservationIgnored private var recordedBy: RecordingLibrary?
    @ObservationIgnored private var deposit: DictationDeposit?
    @ObservationIgnored private var recoverRevision: UInt64 = 0
    @ObservationIgnored private var metering: Task<Void, Never>?
    @ObservationIgnored private var heard = false
    @ObservationIgnored private var saved: VoiceClip?
    @ObservationIgnored private var heldProblem: String?
    @ObservationIgnored private weak var boundary: VoiceBoundary?
    @ObservationIgnored private var source: (any DictationSource)?
    @ObservationIgnored private var waitForRelease = false
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var complete: ((String) -> Void)?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var cleanup: Task<Void, Never>?

    static func language(_ value: String, app: String) -> String {
        if value != "auto" { return value }
        return app == "zh" ? "zh-CN" : app == "ja" ? "ja-JP" : "en-US"
    }

    /// The generic multilingual alias can lack Chinese hint support. Never
    /// make an implicit Chinese locale into an unsupported request field.
    static func fluxHint(_ choice: String, app: String, model: String) -> String {
        guard choice == "auto", model.hasPrefix("flux-general-multi") else { return choice }
        let language = Self.language(choice, app: app)
        if language.hasPrefix("zh") && !model.hasPrefix("flux-general-multi-v1.5") { return "auto" }
        return language
    }

    /// Regular calls and turns don't opt in. The composer reserves a protected
    /// destination before acquiring the microphone, never a second audio stream.
    func begin(
        prefs: Preferences, waitForRelease: Bool? = nil, localOnly: Bool = false,
        boundary: VoiceBoundary? = nil, library: RecordingLibrary? = nil, temporary: Bool = false,
        streamNova: Bool = false, complete: @escaping (String) -> Void
    ) {
        guard phase == .idle else { return }
        let language = Self.language(prefs.voiceLanguage, app: Language.code)
        let hold = waitForRelease ?? (prefs.voiceGesture == "hold")
        do {
            let factory: @MainActor (DictationTake?) -> any DictationSource
            let mode: String
            if !temporary && !localOnly && prefs.speechMode == "remote" {
                guard let service = prefs.ordered(.transcription).first else { throw VeyFault.noProvider }
                let route = try prefs.route(service)
                guard route.provider == "deepgram" else { throw VeyFault.config }
                guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
                if streamNova {
                    guard NovaSpeech.supports(model: route.model, baseURL: route.baseURL) else { throw VeyFault.config }
                    mode = "nova"
                    factory = { NovaSpeech(route: route, locale: language, take: $0) }
                } else if route.model.hasPrefix("flux-") {
                    mode = "flux"
                    let hint = Self.fluxHint(prefs.voiceLanguage, app: Language.code, model: route.model)
                    factory = { FluxSpeech(route: route, locale: hint, take: $0) }
                } else {
                    mode = "file"
                    factory = { AppleSpeech(mode: .file(route), language: language, take: $0) }
                }
            } else {
                mode = "local"
                let quality = prefs.onDeviceSpeechQuality
                factory = { AppleSpeech(mode: .local(language: language, quality: quality), take: $0) }
            }
            VoiceReader.shared.stop()
            open(library: library, mode: mode, language: language, temporary: temporary, waitForRelease: hold,
                 boundary: boundary, make: factory, complete: complete)
        } catch {
            failure = message(for: error)
        }
    }

    func start(
        prefs: Preferences, localOnly: Bool = false, boundary: VoiceBoundary? = nil,
        complete: @escaping (String) -> Void
    ) async {
        guard phase == .idle, !Task.isCancelled else { return }
        begin(prefs: prefs, localOnly: localOnly, boundary: boundary, complete: complete)
        let active = operation
        await withTaskCancellationHandler { await active?.value } onCancel: { active?.cancel() }
    }

    func begin(
        source: any DictationSource, streaming: Bool = false, waitForRelease: Bool = false,
        limit: Duration = .seconds(55), boundary: VoiceBoundary? = nil,
        complete: @escaping (String) -> Void
    ) {
        open(library: nil, mode: streaming ? "flux" : "local", language: "auto", temporary: false,
             waitForRelease: waitForRelease, limit: limit, boundary: boundary,
             supplied: source, make: { _ in source }, complete: complete)
    }

    func open(
        library: RecordingLibrary?, mode: String, language: String, temporary: Bool, waitForRelease: Bool,
        limit: Duration = .seconds(55), boundary: VoiceBoundary?, supplied: (any DictationSource)? = nil,
        make: @escaping @MainActor (DictationTake?) -> any DictationSource,
        complete: @escaping (String) -> Void
    ) {
        guard phase == .idle else { return }
        self.boundary = boundary
        boundary?.observe(self) { capture in
            capture.interrupt()
            capture.dismissRecovery()
            capture.failure = nil
        }
        generation &+= 1
        let token = generation
        let previous = cleanup
        source = supplied
        self.complete = complete
        streaming = mode == "flux" || mode == "nova"
        fileMode = mode == "file"
        self.waitForRelease = waitForRelease
        partial = ""; failure = nil; heldProblem = nil; saved = nil
        limited = false; releasePending = false; heard = false
        meter.reset(now: ProcessInfo.processInfo.systemUptime)
        phase = .preparing
        operation = Task { [weak self] in
            await previous?.value
            do {
                guard self?.generation == token else { return }
                try Task.checkCancellation()
                var owner: DictationDeposit?
                if let library {
                    let url: URL
                    do {
                        url = try await library.reserve(fileExtension: mode == "file" ? "m4a" : "wav",
                                                        temporary: temporary)
                    } catch { throw VeyFault.native("recording_storage") }
                    guard let self, self.generation == token, !Task.isCancelled else {
                        try? await library.discard(url)
                        return
                    }
                    let item = DictationDeposit(library: library, take: DictationTake(url: url),
                                                mode: mode, language: language, temporary: temporary)
                    owner = item
                    self.deposit = item
                }
                guard let self, self.generation == token else { return }
                let capture = supplied ?? make(owner?.take)
                self.source = capture
                try await capture.start { [weak self] event in self?.receive(event, token: token) }
                try Task.checkCancellation()
                guard self.generation == token, self.phase == .preparing else { return }
                self.phase = .listening
                if let owner { self.watch(owner.take, token: token) }
                self.stopTask = Task { [weak self] in
                    do { try await Task.sleep(for: limit) } catch { return }
                    guard let self, self.generation == token, self.phase == .listening else { return }
                    self.limited = true
                    if self.waitForRelease {
                        self.releasePending = true
                        self.stopWatching()
                        await capture.pauseCapture()
                    } else { self.finish() }
                }
            } catch {
                guard let self, self.generation == token, self.phase != .held else { return }
                self.fail(error)
            }
        }
    }

    private func watch(_ take: DictationTake, token: UInt64) {
        meter.reset(now: ProcessInfo.processInfo.systemUptime)
        metering = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.generation == token, self.phase == .listening, !self.releasePending else { return }
                self.sample(take)
                do { try await Task.sleep(for: .milliseconds(100), tolerance: .milliseconds(15)) } catch { return }
            }
        }
    }

    private func sample(_ take: DictationTake) {
        meter.refresh(take, now: ProcessInfo.processInfo.systemUptime)
        if !heard, meter.hasFrames { heard = true; startedPulse &+= 1 }
    }

    private func stopWatching() {
        if metering != nil, let take = deposit?.take { sample(take) }
        metering?.cancel()
        metering = nil
        if heard { stoppedPulse &+= 1; heard = false }
    }

    func finish() {
        if phase == .preparing { cancel(); return }
        if phase == .held {
            if let heldProblem { settle(keep: true, issue: heldProblem, interrupted: true, preview: partial) }
            else { commit(partial) }
            return
        }
        guard phase == .listening, let source else { return }
        phase = .finishing
        stopWatching()
        stopTask?.cancel()
        stopTask = nil
        let token = generation, reservation = deposit
        operation = Task { [weak self] in
            do {
                try Task.checkCancellation()
                if let reservation {
                    // Save a recoverable recording before an upload can start. No recording
                    // leaves the device on discard or if the caller lost its original scope.
                    await source.pauseCapture()
                    try Task.checkCancellation()
                    guard self?.generation == token, self?.phase == .finishing else { return }
                    do {
                        let clip = try await reservation.retain(interrupted: false)
                        guard self?.generation == token, self?.phase == .finishing else { return }
                        self?.saved = clip
                    } catch {
                        throw VeyFault.native(reservation.take.meter.seconds > 0
                            ? "recording_preservation" : "no_recording")
                    }
                }
                try Task.checkCancellation()
                let result = try await source.finish()
                try Task.checkCancellation()
                guard let self, self.generation == token, self.phase == .finishing else { return }
                if result == nil && reservation?.mode == "local" {
                    // An Apple on-device request can finish its timeout with
                    // tentative words only. Keep the clip for explicit review.
                    self.settle(keep: true, issue: L("No final transcript arrived."), preview: self.partial)
                } else {
                    self.commit(result ?? self.partial)
                }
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
            let final = text.isEmpty && deposit == nil ? partial : text
            if waitForRelease && phase != .finishing {
                partial = final
                holdUntilRelease()
            } else { commit(final) }
        case .failed(let error): fail(error)
        }
    }
    private func holdUntilRelease() {
        phase = .held
        releasePending = true
        stopWatching()
        stopTask?.cancel()
        stopTask = nil
        releaseSource()
    }

    private func message(for error: Error) -> String {
        switch error as? VeyFault {
        case .permission: return L("Allow microphone access in system settings to dictate.")
        case .native("speech_permission"):
            return L("Allow speech recognition in system settings for on-device dictation.")
        case .native("local_speech"):
            return L("On-device dictation is unavailable for this language. Choose an installed language.")
        case .native("recording_storage"):
            return L("Recording storage is unavailable. The microphone did not start.")
        case .native("recording_preservation"):
            return L("Could not save playable audio. Check the available storage.")
        case .native("no_recording"):
            return L("No playable audio was captured. Check the microphone and try again.")
        case .native("no_speech"), .native("speech_empty"): return L("No speech was recognized.")
        default: return describe(error)
        }
    }

    private func fail(_ error: Error) {
        let issue = (error is CancellationError || Task.isCancelled) ? nil : message(for: error)
        if deposit != nil && phase == .listening && waitForRelease && issue != nil {
            heldProblem = issue
            holdUntilRelease()
        } else {
            settle(keep: true, issue: issue, interrupted: phase == .listening || phase == .preparing,
                   preview: partial)
        }
    }

    private func commit(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let callback = complete
        let recordingID = deposit?.take.url.deletingPathExtension().lastPathComponent
        settle(keep: true, transcript: words, issue: words.isEmpty ? L("No speech was recognized.") : nil,
               preview: words.isEmpty ? partial : "")
        if !words.isEmpty {
            insertionOwner = recordingID
            callback?(words)
        }
    }

    /// Intentional cancellation is the only operation that discards the current
    /// take. A route change stops the old source without retrying it elsewhere.
    func cancel() { settle(keep: false) }
    func interrupt() {
        let issue = phase == .finishing ? L("Transcription stopped.") : L("Recording interrupted.")
        settle(keep: true, issue: deposit == nil ? nil : issue, interrupted: phase != .finishing)
    }

    func acceptRetry(_ words: String, for clip: VoiceClip) {
        guard clip == recent else { return }
        insertionOwner = clip.id
        recoveryText = words
        recoveryMessage = nil
        unconfirmed = ""
    }

    nonisolated static func recognitionFailure(_ error: NSError) -> VeyFault {
        switch (error.domain, error.code) {
        case ("kAFAssistantErrorDomain", 1110): return .native("speech_empty")
        case ("kAFAssistantErrorDomain", 1700): return .native("speech_permission")
        case ("kLSRErrorDomain", 102), ("kLSRErrorDomain", 201): return .native("local_speech")
        default: return .unavailable
        }
    }

    func dismissRecovery() {
        recoverRevision &+= 1
        if let temporaryURL, let owner = recordedBy {
            Task { try? await owner.discard(temporaryURL) }
        }
        recent = nil
        temporaryURL = nil
        recordedBy = nil
        recoveryMessage = nil
        recoveryText = ""
        unconfirmed = ""
        insertionOwner = nil
    }

    private func settle(
        keep: Bool, transcript: String = "", issue: String? = nil,
        interrupted: Bool = false, preview: String = ""
    ) {
        guard phase != .idle else { return }
        // Cleanup can outlive the observer. A later revision must never
        // surface an old error or recording in a different input session.
        let owner = boundary, boundaryRevision = owner?.revision
        // A new accepted insertion must never share the preceding clip's
        // shortcut, even if releasing the new source takes another turn.
        if keep && !transcript.isEmpty && deposit != nil { dismissRecovery() }
        boundary?.remove(self)
        boundary = nil
        generation &+= 1
        let token = generation, revision = recoverRevision
        let file = deposit, committed = saved
        stopWatching()
        phase = .idle
        streaming = false
        fileMode = false
        releasePending = false
        operation?.cancel(); operation = nil
        stopTask?.cancel(); stopTask = nil
        complete = nil
        partial = ""
        heldProblem = nil
        deposit = nil; saved = nil
        releaseSource()
        guard let file else {
            if keep { failure = issue }
            return
        }
        let previous = cleanup
        cleanup = Task { [weak self] in
            await previous?.value
            await file.take.finalize()
            if !keep {
                do { try await file.discard() } catch {
                    if self?.generation == token, owner?.revision == boundaryRevision,
                       self?.recoverRevision == revision { self?.failure = L("Could not delete this recording.") }
                }
                return
            }
            let clip: VoiceClip
            do {
                if let committed { clip = committed }
                else { clip = try await file.retain(interrupted: interrupted) }
            } catch {
                if file.temporary || file.take.meter.seconds == 0 { try? await file.discard() }
                if let self, self.generation == token, self.recoverRevision == revision,
                   owner?.revision == boundaryRevision {
                    self.failure = issue ?? L("Could not save playable audio. Check the available storage.")
                }
                return
            }
            // A new press waits on this cleanup before it may start a source.
            // If that press is discarded, the preceding recording must still be
            // recoverable. Draft edits, deletion, expiry and revocation still win.
            let available = (try? await file.library.file(for: clip)) != nil
            guard let self, self.recoverRevision == revision, owner?.revision == boundaryRevision else {
                if clip.temporary { try? await file.discard() }
                return
            }
            guard available else {
                if self.generation == token { self.failure = L("This recording is no longer available.") }
                return
            }
            self.dismissRecovery()
            if !transcript.isEmpty { self.insertionOwner = clip.id }
            self.recent = clip
            self.recordedBy = file.library
            self.temporaryURL = clip.temporary ? clip.url : nil
            self.recoveryText = transcript
            self.unconfirmed = String(preview.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8192))
            self.recoveryMessage = issue
        }
    }

    private func releaseSource() {
        if let source {
            source.invalidate()
            self.source = nil
            let previous = cleanup
            cleanup = Task {
                await previous?.value
                await source.close()
            }
        }
    }

    deinit {
        operation?.cancel(); stopTask?.cancel(); metering?.cancel()
        let pending = cleanup
        let file = deposit
        let capture = source
        capture?.invalidate()
        if capture != nil || file != nil {
            Task {
                await pending?.value
                await capture?.close()
                if let file {
                    if file.temporary { try? await file.discard() }
                    else { _ = try? await file.retain(interrupted: true) }
                }
            }
        }
        if let temporaryURL, let owner = recordedBy {
            Task { try? await owner.discard(temporaryURL) }
        }
    }
}

extension Preferences {
    /// Older presets used the long spelling. Network input is selected separately.
    var onDeviceSpeechQuality: Bool { speechMode != "fast" && speechMode != "performance" }
}
