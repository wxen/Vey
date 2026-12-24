// Minimal settings types for offline voice tests. No keychain, audio session or microphone access.
import Foundation

enum TestKind { case transcription }
struct Preferences {
    var speechMode = "remote"
    var voiceLanguage = "auto"
    var voiceGesture = "tap"
    func ordered(_ kind: TestKind) -> [ServiceRoute] { [] }
    func route(_ route: ServiceRoute) throws -> ServiceRoute { route }
}
@MainActor
final class VoiceReader {
    static let shared = VoiceReader()
    func stop() {}
}
