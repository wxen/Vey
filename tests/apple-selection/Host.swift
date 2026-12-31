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

    struct Boundary { var revision: UInt64 = 0; var dictating = false }
    struct TextReview {
        let id = UUID()
        var name = "Fixture"
        let text: String
        let attached: String
        var selection: NSRange?
        var focus: NSRange?
        var isExcerpt: Bool { selection != nil }
    }
    enum Composition { case chat }
    struct Attachment { var characterLabel = "" }
    var draft = "" { didSet { editorRevision &+= 1 } }
    var editorRevision: UInt64 = 0
    var voiceBoundary = Boundary()
    var attachment: Attachment?
    var mode = Composition.chat
    var enabledTools = false
    func canUpdateAttachment(_ review: TextReview) -> Bool { !changingChat && !voiceBoundary.dictating }
    func keepAttachmentSelection(_ range: NSRange, in review: TextReview, focus: NSRange? = nil) -> Bool {
        preconditionFailure("Search cannot change the attachment")
    }
    func restoreAttachment(_ review: TextReview) -> Bool {
        preconditionFailure("Search cannot restore the original")
    }
}
func L(_ key: String) -> String { key }
enum Platform {
    static func copy(_ text: String) { preconditionFailure("Selection tests must not write to the clipboard") }
}
