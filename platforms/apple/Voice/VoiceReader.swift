import Foundation
import AVFoundation

@MainActor final class VoiceReader: NSObject, AVAudioPlayerDelegate {
    static let shared = VoiceReader()
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?
    func stop() {
        task?.cancel(); task = nil
        player?.stop(); player = nil
        synthesizer.stopSpeaking(at: .immediate)
    }
    func say(_ text: String, prefs: Preferences, forceLocal: Bool = false) {
        stop()
        if !forceLocal, let service = prefs.ordered(.speech).first {
            task = Task { [weak self] in
                do {
                    let data = try await MediaEngine.speak(text.prefixString(8000), route: prefs.route(service))
                    try Task.checkCancellation()
                    try self?.play(data)
                } catch { if !Task.isCancelled { self?.speakLocal(text) } }
            }
        } else {
            speakLocal(text)
        }
    }
    private func speakLocal(_ text: String) {
        let speech = AVSpeechUtterance(string: text)
        speech.voice = AVSpeechSynthesisVoice(
            language: Language.code == "zh" ? "zh-CN" : Language.code == "ja" ? "ja-JP" : "en-US")
        synthesizer.speak(speech)
    }
    func play(_ data: Data) throws {
        #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        #endif
        player = try AVAudioPlayer(data: data)
        player?.delegate = self
        player?.play()
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
