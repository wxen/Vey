// SPDX-License-Identifier: MIT
// Synthetic text only. Media operations are never authorized. No network or keychain access.
import Foundation

enum Vault { static func read(_ id: String) throws -> String { fatalError("No credentials in routing fixtures") } }
extension ChatTransport {
    typealias Connectors = Intercept
    typealias Wire = Intercept
}

private actor Trace {
    static let shared = Trace()
    var firstBody: Object?
    var reply: Object = [:]
    var decisions = [Object]()
    var attempts = 0
    var media = 0
    func reset(_ value: Object) {
        reply = value
        firstBody = nil
        decisions = []
        attempts = 0
        media = 0
    }
    func review(_ request: Decision) -> Bool {
        decisions.append(["tool": request.name, "target": request.destination, "preview": request.preview])
        return false
    }
    func send(_ body: Object) throws -> Data {
        attempts += 1
        if attempts == 1 {
            firstBody = body
            if !reply.isEmpty { return Data(try Native.json(reply).utf8) }
        }
        // Local placeholder to finish the intercepted exchange only. No second request leaves this process.
        guard attempts <= 2 else { throw VeyFault.malformed }
        return Data(#"{"choices":[{"message":{"role":"assistant","content":"end of fixture"},"finish_reason":"stop"}]}"#.utf8)
    }
    func event(_ event: TurnEvent) {
        if case .media = event { media += 1 }
    }
    func receipt() throws -> Object {
        guard let body = firstBody, media == 0 else { throw VeyFault.malformed }
        return ["body":body, "reviews": decisions, "mediaOutputCount":media, "captured":attempts]
    }
}
enum Intercept {
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse { fatalError("No stream") }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await route.beforeResume?()
        guard route.id == "route-test", route.apiKey.isEmpty && route.proxyURL == nil,
              let body = request.httpBody, body.count <= 65_536 else { throw VeyFault.config }
        return try await Trace.shared.send(Native.object(body))
    }
}

@main struct Routes {
    static func main() async throws {
        guard CommandLine.arguments.count == 5 else { throw VeyFault.config }
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = URL(fileURLWithPath: CommandLine.arguments[2])
        let arms = Array(CommandLine.arguments[3])
        let file = CommandLine.arguments[4]
        let responses: Object = file == "-" ? [:] : try Native.object(Data(contentsOf: URL(fileURLWithPath:file)))
        let cases = try Native.object(Data(contentsOf: fixtures)).objects("cases")
        let db = LocalStore(at: root.appendingPathComponent("traces.sqlite"), origin: "synthetic")
        var traces = [Object]()
        for item in cases {
            for label in arms {
                guard "IVAF".contains(label) else { throw VeyFault.config }
                let id = item.string("id") + "-" + String(label)
                let chat = Conversation(id: "chat-" + id, title: "Synthetic")
                let msg = Message(id: "ask-" + id, role: "user", text: item.string("question"), time: 50000)
                try await db.persist(chat, messages: [msg])
                var text = Service.preset(.chat, "deepseek")
                text.id = "route-test"
                text.useTools = true
                text.stream = false
                text.extra = #"{"max_tokens":1024}"#
                var still = Service.preset(.image, "openai-image")
                still.id = "image-slot"
                still.name = "Still provider"
                var clip = Service.preset(.video, "google-video")
                clip.id = "video-slot"
                clip.name = "Clip provider"
                var p = Preferences()
                p.services = [text]
                if label != "V" { p.services.append(still) }
                if label != "I" { p.services.append(clip) }
                p.selectedChat = text.id
                p.autoFallback = false
                p.builtInSearch = false
                for use in WebUse.allCases { p.choose(.disabled, for: use) }
                p.enabledTools = true
                p.maxRounds = 3
                p.depth = 1
                p.description = "native"
                p.contextBudget = 8192
                p.useMemory = false
                p.useDocuments = false
                p.retrieveEarlier = false
                let state = Trace.shared
                await state.reset(responses.object(id))
                let worker = Agent(prefs:p,store:db,events:{ await state.event($0) },
                                   allow:{ await state.review($0) })
                let turn = UserTurn(conversation:chat,history:[msg],research:false,image:nil,mime:nil)
                var clean = true
                do { try await worker.run(turn) } catch { clean = false }
                var record = try await state.receipt()
                record["id"] = item.string("id")
                record["arm"] = String(label)
                record["clean"] = clean
                traces.append(record)
            }
        }
        try Data(Native.json(traces).utf8).write(to:root.appendingPathComponent("requests.json"))
        print("Captured",traces.count,"routes with zero authorized actions")
    }
}
