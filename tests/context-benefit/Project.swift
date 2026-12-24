// SPDX-License-Identifier: MIT
// Synthetic data only. No endpoint is contacted. All outgoing model bodies are
// intercepted in process and passed separately to the same on-device engine.
import Foundation

enum Vault { static func read(_ id: String) throws -> String { fatalError("No credentials in this study") } }
extension ChatTransport {
    typealias Connectors = Capture
    typealias Wire = Capture
}

private actor Transcript {
    static let shared = Transcript()
    private(set) var requests: [Data] = []
    private(set) var choices = 0
    func reset() { requests.removeAll(); choices = 0 }
    func approve(_ decision: Decision) -> Bool {
        precondition(decision.capacityChange)
        choices += 1
        return true
    }
    func capture(_ request: Data) { requests.append(request) }
}
enum Capture {
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse { fatalError("No streaming or networking") }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await route.beforeResume?()
        precondition(route.apiKey.isEmpty && route.proxyURL == nil && request.httpBody != nil)
        precondition(["short", "long"].contains(route.id))
        await Transcript.shared.capture(request.httpBody!)
        return Data(#"{"choices":[{"message":{"role":"assistant","content":"captured"},"finish_reason":"stop"}]}"#.utf8)
    }
}

@main struct Project {
    static func service(_ name: String, capacity: Int) -> Service {
        var model = Service.preset(.chat, "openai")
        model.id = name
        model.name = name
        model.model = "vey-local"
        model.baseURL = "https://" + name + ".example/v1"
        model.useTools = false
        model.stream = false
        model.extra = #"{"max_completion_tokens":128,"temperature":0}"#
        model.contextWindow = capacity
        model.priority = name == "short" ? 0 : 1
        return model
    }

    static func main() async throws {
        let input = try Native.object(Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
        let root = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let db = LocalStore(at: root.appendingPathComponent("projection.sqlite"),origin:"synthetic")
        var output = [Object]()
        for (i,row) in input.objects("cases").enumerated() {
            let chat = Conversation(id:"test-\(i)",title:"Synthetic")
            let messages = row.objects("messages").enumerated().map { n,m in
                Message(id:"m-\(i)-\(n)",role:m.string("role"),text:m.string("content"),time:10000+n)
            }
            guard let last=messages.last, last.role=="user", !last.text.isEmpty else { throw VeyFault.malformed }
            try await db.persist(chat,messages:messages)
            for arm in ["S","R","W"] {
                let short=service("short",capacity:1024)
                let long=service("long",capacity:4096)
                var p=Preferences()
                p.services=[short,long]
                p.selectedChat = arm=="W" ? long.id : short.id
                p.routeLonger = arm=="R"
                p.contextBudget=3072
                p.depth=2
                p.autoFallback=false
                p.enabledTools=false
                p.builtInSearch=false
                p.useMemory=false
                p.useDocuments=false
                p.retrieveEarlier=false
                let state=Transcript.shared
                await state.reset()
                let agent=Agent(prefs:p,store:db,events:{ _ in },allow:{ await state.approve($0) })
                let turn=UserTurn(conversation:chat,history:[last],research:false,image:nil,mime:nil)
                try await agent.run(turn)
                let requests=await state.requests
                let approvals=await state.choices
                guard requests.count==1 else { throw VeyFault.malformed }
                let body=try Native.object(requests[0])
                guard body.integer("max_completion_tokens")==128, body["tools"]==nil, body.string("model")=="vey-local",
                    !body.flag("stream"), body["temperature"] as? Double == 0 else { throw VeyFault.config }
                output.append(["id":row.string("id"),"arm":arm,"approvals":approvals,"body":body])
            }
        }
        try Data(Native.json(output).utf8).write(to:root.appendingPathComponent("projections.json"),options:.atomic)
        print("Recorded",output.count,"isolated projections.")
    }
}
