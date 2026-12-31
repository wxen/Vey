// SPDX-License-Identifier: MIT
import Foundation
import AVFoundation
import Observation

/// A failed player can still deliver an event after the local fallback starts.
/// Only the delegate currently owned by the reader may end playback.
@MainActor private final class PlaybackEnd: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    let finished: (PlaybackEnd) -> Void
    init(_ finished: @escaping (PlaybackEnd) -> Void) { self.finished = finished }

    private nonisolated func finish() {
        Task { @MainActor [weak self] in
            if let self { self.finished(self) }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { finish() }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { finish() }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) { finish() }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) { finish() }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance
    ) { finish() }
}

@MainActor @Observable
final class VoiceReader {
    static let shared = VoiceReader()
    private var reading: (id: String, automatic: Bool)?
    var readingID: String? { reading?.id }

    @ObservationIgnored private var synthesizer: AVSpeechSynthesizer?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var completion: PlaybackEnd?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt64 = 0
    #if os(iOS)
        @ObservationIgnored private var interruption: NSObjectProtocol?
        @ObservationIgnored private var previous: (
            AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions
        )?
    #endif

    func stopAutomatic() {
        if reading?.automatic == true { stop() }
    }

    func stop() {
        generation &+= 1
        reading = nil
        task?.cancel()
        task = nil
        #if os(iOS)
            if let interruption {
                NotificationCenter.default.removeObserver(interruption)
                self.interruption = nil
            }
        #endif
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        stopPlayer()
    }

    /// A second tap cancels the same reply even before its service request begins.
    func say(
        _ text: String, messageID: String, prefs: Preferences, forceLocal: Bool = false, automatic: Bool = false,
        localNotice: String? = nil,
        onUnavailable: @escaping @MainActor () -> Void = {}
    ) {
        if !automatic && readingID == messageID {
            stop()
            return
        }
        stop()
        reading = (messageID, automatic)
        observeInterruption()
        let id = generation
        let service = forceLocal || prefs.isLocalTurn ? nil : prefs.ordered(.speech).first
        task = Task { [weak self] in
            guard !Task.isCancelled, self?.generation == id else { return }
            defer { if self?.generation == id { self?.task = nil } }
            if let service {
                do {
                    let route = try prefs.route(service)
                    try Task.checkCancellation()
                    // Preserve the exact provider boundary, including Markdown.
                    // Removing markup before clipping could disclose a later part of the reply.
                    let data = try await MediaEngine.speak(text.prefixString(8000), route: route)
                    try Task.checkCancellation()
                    guard let self, self.generation == id else { return }
                    try self.startPlayer(data)
                    return
                } catch {
                    guard let self, self.generation == id else { return }
                    if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                        self.stop()
                        return
                    }
                }
            }
            guard !Task.isCancelled, self?.generation == id else { return }
            let words = await Self.localReading(text, notice: localNotice)
            // A second tap, a different reply or a voice interruption can
            // supersede this job while Markdown is being processed.
            guard let self, !Task.isCancelled, self.generation == id else { return }
            guard !words.isEmpty else { self.stop(); return }
            self.speakLocal(words, onUnavailable: onUnavailable)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #endif
    nonisolated static func localReading(_ text: String, notice: String?) async -> String {
        guard !Task.isCancelled else { return "" }
        let words = ReplyMarkdown.readingText(text)
        return notice.map { $0 + "\n\n" + words } ?? words
    }

    private func observeInterruption() {
        #if os(iOS)
            let id = generation
            interruption = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
            ) { [weak self] event in
                let type = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type != AVAudioSession.InterruptionType.ended.rawValue else { return }
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    self.stop()
                }
            }
        #endif
    }

    private func makeDelegate() -> PlaybackEnd {
        let delegate = PlaybackEnd { [weak self] source in
            guard let self, self.completion === source else { return }
            self.stop()
        }
        completion = delegate
        return delegate
    }

    private func speakLocal(_ text: String, onUnavailable: @MainActor () -> Void) {
        let language = Language.code == "zh" ? "zh-CN" : Language.code == "ja" ? "ja-JP" : "en-US"
        guard let voice = InstalledVoice.resolve(language) else {
            stop()
            onUnavailable()
            return
        }
        let speech = AVSpeechUtterance(string: text)
        speech.voice = voice
        speech.prefersAssistiveTechnologySettings = false
        let synth = AVSpeechSynthesizer()
        synthesizer = synth
        synth.delegate = makeDelegate()
        synth.speak(speech)
        // Unlike AVAudioPlayer.play(), speak() has no success result. Allow a
        // delayed start, then clear a rejected utterance without a delegate event.
        if !synth.isSpeaking {
            let id = generation
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.generation == id, self.synthesizer?.isSpeaking == false else { return }
                self.stop()
            }
        }
    }

    func play(_ data: Data) throws {
        stop()
        observeInterruption()
        do { try startPlayer(data) } catch {
            stop()
            throw error
        }
    }

    private func startPlayer(_ data: Data) throws {
        do {
            let audio = try AVAudioPlayer(data: data)
            #if os(iOS)
                let session = AVAudioSession.sharedInstance()
                previous = (session.category, session.mode, session.categoryOptions)
                try session.setCategory(.playback, mode: .spokenAudio)
                try session.setActive(true)
            #endif
            audio.delegate = makeDelegate()
            player = audio
            guard audio.play() else { throw VeyFault.unavailable }
        } catch {
            stopPlayer()
            throw error
        }
    }

    private func stopPlayer() {
        player?.delegate = nil
        player?.stop()
        player = nil
        completion = nil
        #if os(iOS)
            if let previous {
                self.previous = nil
                let session = AVAudioSession.sharedInstance()
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            }
        #endif
    }
}
