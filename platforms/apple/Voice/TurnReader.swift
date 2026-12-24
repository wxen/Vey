// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

/// One playback object per answer. The delegate for an interrupted turn cannot
/// complete, stop, or change the audio session owned by a newer answer.
@MainActor
final class TurnReader: NSObject, VoicePlayback, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private var player: AVAudioPlayer?
    private var synthesizer: AVSpeechSynthesizer?
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = false
    #if os(iOS)
        private var interruption: NSObjectProtocol?
        private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    #endif

    func play(_ text: String, output: TurnPlan.Playback, language: String) async throws {
        guard !finished, continuation == nil else { throw CancellationError() }
        try Task.checkCancellation()
        let bytes: Data?
        switch output {
        case .text: return
        case .system: bytes = nil
        case .service(let route):
            bytes = try await MediaEngine.speak(text, route: route)
        }
        try Task.checkCancellation()
        guard !finished else { throw CancellationError() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                continuation = waiter
                do {
                    try Task.checkCancellation()
                    #if os(iOS)
                        let session = AVAudioSession.sharedInstance()
                        previous = (session.category, session.mode, session.categoryOptions)
                        try session.setCategory(.playback, mode: .spokenAudio)
                        try session.setActive(true)
                        interruption = NotificationCenter.default.addObserver(
                            forName: AVAudioSession.interruptionNotification,
                            object: session, queue: nil
                        ) { [weak self] _ in
                            Task { @MainActor in self?.finish(VeyFault.unavailable) }
                        }
                    #endif
                    if let bytes {
                        let audio = try AVAudioPlayer(data: bytes)
                        player = audio
                        audio.delegate = self
                        guard audio.play() else { throw VeyFault.unavailable }
                    } else {
                        guard let voice = InstalledVoice.resolve(language) else { throw VeyFault.unavailable }
                        let speech = AVSpeechSynthesizer()
                        let utterance = AVSpeechUtterance(string: text)
                        utterance.voice = voice
                        utterance.prefersAssistiveTechnologySettings = false
                        synthesizer = speech
                        speech.delegate = self
                        speech.speak(utterance)
                    }
                } catch { finish(error) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stop() }
        }
    }

    func stop() { finish(CancellationError()) }

    private func finish(_ error: Error? = nil) {
        guard !finished else { return }
        finished = true
        player?.delegate = nil
        player?.stop()
        player = nil
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        #if os(iOS)
            if let interruption {
                NotificationCenter.default.removeObserver(interruption)
                self.interruption = nil
            }
            if let previous {
                self.previous = nil
                let session = AVAudioSession.sharedInstance()
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            }
        #endif
        let waiter = continuation
        continuation = nil
        if let error { waiter?.resume(throwing: error) } else { waiter?.resume() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.finish(flag ? nil : VeyFault.unavailable) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in self?.finish(VeyFault.unavailable) }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in self?.finish() }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in self?.finish(CancellationError()) }
    }
}
