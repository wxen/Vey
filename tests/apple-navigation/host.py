# SPDX-License-Identifier: MIT
"""Exercise the production navigation paths with an isolated database and no app, network or credentials."""
from pathlib import Path
import sys

apple = Path("platforms/apple")
session = (apple / "App/Session.swift").read_text()
actions = (apple / "App/VeyApp.swift").read_text()
intake = (apple / "Integrations/ShareDraftView.swift").read_text()
review = (apple / "App/Disclosure.swift").read_text()
sync = Path("tests/apple-sync/TestHost.swift").read_text()
def take(source, start, end):
    i = source.index(start)
    return source[i:source.index(end, i)]

host = sync[:sync.index("@MainActor @Observable final class Session")]
host = host.replace("invalidFile, disabled", "invalidFile, disabled, unavailable")
# Navigation uses the composer records through PendingPrompt. Keep the
# separate stream renderer and its network adapter out of this host.
host += take(session, "enum Panel:", "struct PendingPrompt {")
host += take(session, "struct PendingPrompt {", "\n}") + "\n}\n"
host += "import CryptoKit\n"
host += take(review, "extension Preferences {", "struct DeliveryReview:")
host += """
func L(_ key: String) -> String { key }
struct ResearchPlan { var hasCustomAngle = false }
struct ResearchReviews { mutating func clear() {} }
struct Boundary { var dictating = false }
@MainActor final class UserDefaults {
    static let standard = UserDefaults()
    var items = [String: String]()
    func string(forKey key: String) -> String? { items[key] }
    func removeObject(forKey key: String) { items.removeValue(forKey: key) }
}
extension DraftInbox {
    func receiveText(_ text: String) throws { try offer(SharedDraft.plain(text)) }
}
@MainActor final class Session {
    let store: LocalStore
    var prefs = Preferences()
    var panel: Panel?
    var current = Conversation(title: "")
    var conversations = [Conversation]()
    var messages = [Message]()
    var preparing = false
    var running = false
    var reviewingLibrary: String?
    var noteUseRevision = 0
    var decision: String?
    var delivery: String?
    var attachment: Attachment?
    var mode = Composition.chat
    var researchPlan = ResearchPlan()
    var researchReviews = ResearchReviews()
    // Presence sentinels only. The navigation path is responsible for clearing
    // both slots. The research-mode fixture exercises their full contents.
    var previousTools: Bool?
    var finishedTools: Bool?
    var fileTicket = uuid()
    var token = uuid()
    var loadingToken = uuid()
    var keyboardFocus = 0
    var focusedMessage: String?
    var hasOlder = false
    var canvasText = ""
    var generated = [(String, String)]()
    var voiceBoundary = Boundary()
    var stopped = 0
    var voiceRevocations = 0
    var error: Error?
    init(_ db: LocalStore) { store = db }
    func stop() { if running { stopped += 1 } }
    func resetTurn() { running = false; token = uuid(); reviewingLibrary = nil }
    func stopVoice() { voiceRevocations += 1; voiceBoundary.dictating = false }
    func fail(_ issue: Error) { error = issue }
    func refresh() async { conversations = (try? await store.threads()) ?? [] }
"""
host += take(session,"    /// Text stays in this Session.","    var mode = Composition.chat")
host += take(session,"    var chatPreferences:","    var chatReady:")
host += take(session,"    var maySend: Bool","    init()")
host += take(session,"    private func leaveCurrent(","    func persist(")
host += "}\n"
host += session[session.index("// MARK: - Chat navigation"):]
organization = (apple / "App/Organization.swift").read_text()
host += take(organization, "extension Message {", "extension Session {")
host += "extension Session {\n" + take(organization, "    struct ExportSource:", "    func saveService(") + "}\n"
host += "extension Session {\n" + take(organization, "    var canOwnChatNoteChoices:", "    func compress(") + "}\n"
host += take(actions, "extension Session {", "struct DraftIntent:")
host += take(intake, "extension Session {", "private struct DraftPresentation:")
host += """
extension Session {
    var boundaryUnderTest: DraftBoundary { intakeBoundary }
    var mayAcceptShare: Bool { acceptsIntake }
}
"""
Path(sys.argv[1]).write_text(host)
