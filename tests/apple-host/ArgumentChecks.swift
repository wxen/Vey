// SPDX-License-Identifier: MIT
import Foundation

private actor ArgumentFixture {
    let schema: Object
    let peerRejects: Bool
    let method: String
    var reviews = [String]()
    var requests = [String]()

    init(_ schema: Object, peerRejects: Bool, method: String) {
        self.schema = schema
        self.peerRejects = peerRejects
        self.method = method
    }

    func review(_ decision: Decision, accept: Bool) -> Bool {
        precondition(decision.name == method)
        reviews.append(decision.preview)
        return accept
    }

    func delivery() -> ([String], [String]) { (reviews, requests) }

    func reply(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let body = request.httpBody, let target = request.url else { throw VeyFault.malformed }
        let rpc = try Native.object(body)
        let result: Object
        switch rpc.string("method") {
        case "server/discover":
            result = ["capabilities": ["tools": ["listChanged": false]]]
        case "tools/list":
            result = ["tools": [["name": method, "inputSchema": schema]]]
        case "tools/call":
            let params = rpc.object("params")
            precondition(params.string("name") == method)
            requests.append(try Native.json(params.object("arguments")))
            result = ["isError": peerRejects, "content": [["type": "text", "text": peerRejects ? "rejected" : "found"]]]
        default: throw VeyFault.malformed
        }
        let packet: Object = ["jsonrpc": "2.0", "id": rpc.integer("id"), "result": result]
        let response = HTTPURLResponse(url: target, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (try JSONSerialization.data(withJSONObject: packet), response)
    }
}

extension Checks {
    static func argumentChecks() async throws {
        let service = Service(id: "external", name: "Fixture", kind: .mcp, provider: "mcp", baseURL: "https://mcp.example/tools")
        var prefs = Preferences()
        prefs.services = [service]
        let db = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".arguments"), origin: "test")
        let choices: [Object] = [["required": ["id"]], ["required": ["query"]]]
        let id: Object = ["id": "example-id"], query: Object = ["query": "example-query"]
        let both = id.merging(query) { lhs, _ in lhs }
        let unknown: [Object] = [["required": ["id"]], ["patternProperties": ["^query$": false]]]
        func check(_ key: String, _ alternatives: [Object], _ args: Object, allow: Bool = true,
                   invalid: String? = nil, peerRejects: Bool = false, retry: Bool = false,
                   method: String = "find") async throws {
            let schema: Object = ["type": "object", "properties": ["id": ["type": "string"], "query": ["type": "string"]],
                                  key: alternatives, "additionalProperties": false]
            let fixture = ArgumentFixture(schema, peerRejects: peerRejects, method: method)
            let peer = MCPPeer(try prefs.route(service), transport: { request, _ in try await fixture.reply(request) })
            let catalog = try Native.object(await peer.definitions(key: nil))
            let available = ToolBench.additionalTools(catalog.objects("tools"), from: service)
            let menu = try ToolDiscovery.selection("A short greeting", from: available)
            var bench = ToolBench(prefs: prefs, store: db, memories: [], documents: [],
                events: { _ in }, allow: { await fixture.review($0, accept: allow) }, exchangeID: uuid())
            bench.peers[service.id] = peer
            bench.selected = menu.objects("tools")
            bench.bindings = menu.object("bindings")
            precondition(bench.selected.count == 1)
            let projected = try Native.json(bench.selected[0].object("inputSchema"))
            let declared = try Native.json(schema)
            precondition(projected == declared)
            let name = bench.selected[0].string("name")
            var messages: [Object] = [["role": "user", "content": "Find a record."]]
            func turn(_ call: Object) async throws -> ToolDelivery {
                let assistant: Object = ["role": "assistant", "content": "", "calls": [call]]
                messages.append(assistant)
                let next = try Native.agent(["op": "advance", "messages": messages])
                let pending = next.objects("pending")
                precondition(next.string("action") == "tools" && pending.count == 1 && !bench.canBegin(call))
                var batch = try FollowUpBatch(assistant: assistant, pending: pending, capacity: 4096, bench: bench)
                let delivery = try await bench.run(pending[0])
                try batch.append(delivery, at: 0)
                let projected = try batch.finish(capacity: 4096)
                precondition(!projected.shortened && projected.messages.count == 2)
                let reply = projected.messages[1]
                precondition(reply.string("tool_call_id") == call.string("id") && reply.string("content") == delivery.content)
                messages.append(reply)
                let resume = try Native.agent(["op": "advance", "messages": messages])
                precondition(resume.string("action") == "model")
                return delivery
            }
            let call: Object = ["name": name, "id": uuid(), "arguments": args]
            let result = try await turn(call)
            let (reviews, requests) = await fixture.delivery()
            if let invalid {
                precondition(reviews.isEmpty && requests.isEmpty)
                precondition(result.outcome == .unavailable && !result.enteredHandler && !result.approvalMissing)
                precondition(result.content.hasPrefix("This call did not run. "))
                precondition(result.content.contains(invalid) && !result.content.contains("example-"))
                if retry {
                    let corrected: Object = ["name": name, "id": uuid(), "arguments": id]
                    let next = try await turn(corrected)
                    precondition(next.outcome == .completed && next.enteredHandler)
                    let (revised, delivered) = await fixture.delivery()
                    let expected = try Native.json(id)
                    precondition(revised == [expected] && delivered == revised)
                }
            } else {
                let expected = try Native.json(args)
                precondition(reviews == [expected] && requests == (allow ? [expected] : []))
                let outcome: ToolOutcome = peerRejects ? .unavailable : allow ? .completed : .declined
                precondition(result.outcome == outcome)
                precondition(result.enteredHandler == allow && result.approvalMissing == !allow)
                if allow { precondition(result.content == (peerRejects ? "Tool error. rejected" : "found")) }
                let repeated = try await bench.run(call)
                let (afterReviews, afterRequests) = await fixture.delivery()
                precondition(repeated.outcome == .duplicate && reviews == afterReviews && requests == afterRequests)
            }
        }
        try await check("oneOf", choices, id)
        try await check("oneOf", choices, query, allow: false)
        try await check("oneOf", choices, [:], invalid: "No oneOf")
        try await check("oneOf", choices, both, invalid: "Multiple oneOf", retry: true)
        try await check("anyOf", choices, both)
        try await check("anyOf", choices, [:], invalid: "anyOf")
        try await check("anyOf", choices, ["id": 5], invalid: "type")
        // An unresolved alternative still requires review. The server can reject the call.
        try await check("oneOf", unknown, id, peerRejects: true)
        // A server may reuse the local method name and return its own failure.
        try await check("oneOf", choices, id, peerRejects: true, method: "calculate")
        try await check("oneOf", unknown, both)
        try await check("oneOf", unknown, query, allow: false)
        print("MCP argument checks, consent, peer decisions and corrected follow-ups passed")
    }
}
