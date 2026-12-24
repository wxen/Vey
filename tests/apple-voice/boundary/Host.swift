// SPDX-License-Identifier: MIT
// In-memory test host only. No physical input, output, keychain, or network.
import Foundation
import SwiftUI

func uuid() -> String { UUID().uuidString }
extension String { func prefixString(_ n: Int) -> String { String(prefix(n)) } }

enum Vault {
    static func read(_ id: String) throws -> String {
        guard ["chat", "asr", "tts"].contains(id) else { throw VeyFault.keychain }
        return uuid()
    }
}
enum Home {
    static func directory() throws -> URL { throw VeyFault.database }
}
enum Connectors {
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        throw VeyFault.config
    }
}
struct VoiceConversation {
    var id = uuid()
    var privateMode = false
    var deviceOnly = false
    var modelID: String?
}
@MainActor @Observable final class Session {
    var prefs = Preferences()
    var current = VoiceConversation()
    var draft = ""
    let voiceBoundary = VoiceBoundary()
    var chatPreferences: Preferences {
        prefs.forChat(preferred: current.modelID ?? prefs.selectedChat, requireLocal: current.deviceOnly)
    }
    var selected: Service? {
        chatPreferences.ordered(.chat, preferred: current.modelID ?? prefs.selectedChat).first
    }
    var localChatOnly: Bool {
        current.deviceOnly || selected?.isLocalChat == true
    }
}
struct Destination: View {
    enum Target { case services }
    init(_ target: Target) {}
    var body: some View { EmptyView() }
}
