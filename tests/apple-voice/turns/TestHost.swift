// Only synthetic identities and credentials can be resolved in this isolated target.
import Foundation

func uuid() -> String { UUID().uuidString.lowercased() }

enum Vault {
    static func read(_ id: String) throws -> String {
        guard ["chat", "asr", "tts", "proxy"].contains(id) else { throw VeyFault.keychain }
        return "fixture-" + id
    }
}

enum Home {
    static func directory() throws -> URL { throw VeyFault.database }
}

@MainActor final class VoiceReader {
    static let shared = VoiceReader()
    func stop() {}
}

/// ChatTransport's non-streaming branch calls this fixture in place of the network.
/// Replies contain inert text only. No user data or credentials leave the process.
enum Connectors {
    actor Captures {
        private(set) var requests = [URLRequest]()
        func append(_ request: URLRequest) { requests.append(request) }
    }
    static let capture = Captures()
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        guard request.url?.host == "model.example" else { throw NetworkFault.originMismatch }
        await capture.append(request)
        return Data(
            #"{"choices":[{"message":{"role":"assistant","content":"An offline answer."},"finish_reason":"stop"}]}"#
                .utf8)
    }
}
