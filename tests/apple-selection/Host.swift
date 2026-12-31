// SPDX-License-Identifier: MIT
import Foundation
import Observation

struct Message {
    var id = "m1"
    var role = "assistant"
    var text: String
    var pageNotice: String?
}
struct Conversation {
    var id = "t1"
    var privateMode = false
}
@MainActor @Observable final class Session {
    struct Preferences { struct Theme { let textSize = 17.0 }; let theme = Theme() }
    var prefs = Preferences()
    var current = Conversation()
    var messages: [Message] = []
    var composerEpoch = "epoch-one"
    var changingChat = false
}
func L(_ key: String) -> String { key }
enum Platform {
    static func copy(_ text: String) { preconditionFailure("Selection tests must not write to the clipboard") }
}
