// SPDX-License-Identifier: MIT
// Reconstruct only the settings signed off before a reply. No service is connected.
import CryptoKit
import Foundation

enum Vault {
    static func read(_ key: String) throws -> String { throw VeyFault.keychain }
}

@main struct Project {
    static func main() async throws {
        let here = URL(fileURLWithPath: "tests/decision-study")
        let tasks = try Native.object(Data(contentsOf: here.appendingPathComponent("design/cases.json")))
            .objects("cases")
        let rows = try Native.object(Data(contentsOf: here.appendingPathComponent("observations.json")))
            .objects("answers")
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1]), origin: "offline")
        #if ALTERNATE
            let variant = "alternate"
        #else
            let variant = "current"
        #endif
        var checked = 0
        for (label, provider, name) in [
            ("sonnet", "anthropic", "claude-sonnet-5-6"),
            ("astra", "openai-responses", "gpt-6.3-astra"),
        ] {
            var s = Service.preset(.chat, provider)
            s.model = name
            s.useTools = false
            s.baseURL = "https://fixture.invalid/v1"
            var prefs = Preferences()
            prefs.enabledTools = false
            prefs.services = [try s.validated()]
            prefs.selectedChat = s.id
            let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
            for task in tasks {
                guard let question = (task["turns"] as? [String])?.first,
                    let row = rows.first(where: {
                        $0.string("case") == task.string("id") && $0.string("arm") == label + "-" + variant
                    })
                else { throw VeyFault.config }
                let turn = UserTurn(
                    conversation: Conversation(title: "", privateMode: true),
                    history: [Message(role: "user", text: question)], research: false, image: nil, mime: nil)
                let (projection, _, _) = try await agent.prepare(turn, routes: prefs.ordered(.chat))
                let text = projection.string("system")
                let values: Object = [
                    "system": text, "messages": projection.objects("messages"),
                    "depth": projection.string("depth"), "model": name,
                ]
                let request = try Native.json(values)
                func fingerprint(_ s: String) -> String {
                    SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
                }
                let publicRecord = row.object("api")
                guard publicRecord.string("promptDigest") == fingerprint(text),
                    publicRecord.string("digest") == fingerprint(request),
                    publicRecord.string("plannedDepth") == projection.string("depth")
                else { throw VeyFault.malformed }
                checked += 1
            }
        }
        guard checked == 24 else { throw VeyFault.malformed }
        print(variant, checked, "offline projections matched")
    }
}
