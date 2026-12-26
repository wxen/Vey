// SPDX-License-Identifier: MIT
import Foundation

/// A real Responses codec with a fully local stream. No SDK call can use
/// a key outside this fixture or open a socket.
actor CreditFixture {
    static let shared = CreditFixture()
    private var mode = ""
    private var routes = [String]()
    private var output = ""
    private var switched = 0

    func start(_ mode: String) {
        self.mode = mode
        routes = []
        output = ""
        switched = 0
    }

    func note(_ event: TurnEvent) {
        if case .delta(let text) = event { output += text }
        if case .notice(let text) = event, text == L("Quota reached. Trying the backup key.") { switched += 1 }
    }

    func check() {
        let swapped = ["recover", "both"].contains(mode)
        let expected = swapped ? ["first", "second"] : (mode == "after-tool" ? ["first", "first"] : ["first"])
        precondition(routes == expected && switched == (swapped ? 1 : 0), mode)
        precondition(output == (mode == "recover" ? "Complete." : (mode == "visible" ? "Visible." : "")), mode)
    }

    func respond(_ request: URLRequest, _ route: ServiceRoute) async throws -> Data {
        try await route.beforeResume?()
        guard let data = request.httpBody, request.url?.absoluteString == "https://api.openai.com/v1/responses",
              route.provider == "openai-responses", ["balance-first", "balance-second"].contains(route.apiKey),
              request.value(forHTTPHeaderField: "Authorization") == "Bearer " + route.apiKey
        else { fatalError("Unexpected credential or destination") }
        routes.append(String(route.apiKey.dropFirst("balance-".count)))
        let requestBody = try Native.object(data)
        let streaming = requestBody.flag("stream")
        precondition(routes.count <= 2 && requestBody["store"] as? Bool == false)
        if mode == "after-tool" && routes.count > 1 {
            let last = requestBody.objects("input").last!
            precondition(last.string("call_id") == "amount" && last.string("output") == "42")
        }
        var frames = [Object]()
        let result: Object
        if mode == "recover" && routes.count == 2 {
            let reply: Object = ["role": "assistant", "type": "message", "status": "completed",
                                 "content": [["type": "output_text", "text": "Complete."]]]
            result = ["status": "completed", "output": [reply]]
        } else if mode == "after-tool" && routes.count == 1 {
            let call: Object = ["type": "function_call", "call_id": "amount", "name": "calculate",
                                "status": "completed", "arguments": try Native.json(["expression": "6*7"])]
            result = ["status": "completed", "output": [call]]
        } else {
            if mode == "visible" {
                frames.append(["type": "response.output_text.delta", "output_index": 0, "content_index": 0,
                               "item_id": "item", "delta": "Visible."])
            }
            let error = ["code": mode == "other" ? "invalid_request" : "credit_balance_exhausted",
                         "type": mode == "other" ? "invalid_request_error" : "insufficient_quota",
                         "message": "Never classify or display a free-form claim of insufficient_quota."]
            result = ["status": "failed", "error": error]
        }
        if !streaming { return try JSONSerialization.data(withJSONObject: result) }
        let kind = result.string("status") == "completed" ? "response.completed" : "response.failed"
        frames.append(["type": kind, "response": result])
        return Data(try frames.map { "data: " + (try Native.json($0)) + "\n\n" }.joined().utf8)
    }
}

extension Integration {
    static func creditChecks() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".quota"), origin: "fixture")
        let fixture = CreditFixture.shared
        for stream in [true, false] {
            for kind in ["recover", "both", "other", "one", "after-tool", "visible"] {
                if !stream && kind == "visible" { continue }
                var service = Service.preset(.chat, "openai-responses")
                service.keyID = "balance-first"
                service.alternateKeyID = kind == "one" ? nil : "balance-second"
                service.stream = stream
                var prefs = Preferences()
                prefs.services = [service]
                prefs.selectedChat = service.id
                prefs.autoFallback = false
                prefs.incremental = true
                let turn = UserTurn(conversation: Conversation(title: "Fixture"),
                                    history: [Message(role: "user", text: "What is the total?")],
                                    research: false, image: nil, mime: nil, staged: true)
                await fixture.start(kind)
                let agent = Agent(prefs: prefs, store: store, events: { await fixture.note($0) },
                                  allow: { _ in preconditionFailure("Unexpected action") })
                do {
                    try await agent.run(turn, commit: {})
                    precondition(kind == "recover")
                } catch let fault as VeyFault {
                    precondition(fault == .native(kind == "other" ? "provider_error" : "quota"), kind)
                }
                await fixture.check()
            }
        }
        print("Direct Responses credit depletion, backup selection, late failures and no-replay checks passed.")
    }
}
