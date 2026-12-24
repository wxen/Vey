// SPDX-License-Identifier: MIT
import Foundation
import AVFoundation

/// The delegate belongs to one player. A delayed completion cannot deactivate
/// a new reader, recorder, or call after the old player is cancelled.
private final class PlaybackEnd: NSObject, AVAudioPlayerDelegate {
    let finished: @MainActor @Sendable () -> Void
    init(_ finished: @escaping @MainActor @Sendable () -> Void) { self.finished = finished }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [finished] in finished() }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [finished] in finished() }
    }
}

@MainActor final class VoiceReader {
    static let shared = VoiceReader()
    private var synthesizer: AVSpeechSynthesizer?
    private var player: AVAudioPlayer?
    private var completion: PlaybackEnd?
    private var task: Task<Void, Never>?
    private var generation: UInt64 = 0
    #if os(iOS)
        private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    #endif

    func stop() {
        generation &+= 1
        task?.cancel()
        task = nil
        stopPlayer()
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
    }

    func say(
        _ text: String, prefs: Preferences, forceLocal: Bool = false,
        onUnavailable: @escaping @MainActor () -> Void = {}
    ) {
        stop()
        let id = generation
        guard !forceLocal, !prefs.isLocalTurn, let service = prefs.ordered(.speech).first else {
            speakLocal(text, onUnavailable: onUnavailable)
            return
        }
        task = Task { [weak self] in
            guard !Task.isCancelled, self?.generation == id else { return }
            defer { if self?.generation == id { self?.task = nil } }
            do {
                let route = try prefs.route(service)
                try Task.checkCancellation()
                let data = try await MediaEngine.speak(text.prefixString(8000), route: route)
                try Task.checkCancellation()
                guard let self, self.generation == id else { return }
                try self.startPlayer(data)
            } catch {
                guard let self, self.generation == id, !Task.isCancelled, !(error is CancellationError) else {
                    return
                }
                self.speakLocal(text, onUnavailable: onUnavailable)
            }
        }
    }

    private func speakLocal(_ text: String, onUnavailable: @MainActor () -> Void) {
        let language = Language.code == "zh" ? "zh-CN" : Language.code == "ja" ? "ja-JP" : "en-US"
        guard let voice = InstalledVoice.resolve(language) else {
            onUnavailable()
            return
        }
        let speech = AVSpeechUtterance(string: text)
        speech.voice = voice
        speech.prefersAssistiveTechnologySettings = false
        let synth = AVSpeechSynthesizer()
        synthesizer = synth
        synth.speak(speech)
    }

    func play(_ data: Data) throws {
        stop()
        try startPlayer(data)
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
            let id = generation
            completion = PlaybackEnd { [weak self] in
                guard let self, self.generation == id else { return }
                self.stopPlayer()
            }
            audio.delegate = completion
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
