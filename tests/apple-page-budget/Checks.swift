// SPDX-License-Identifier: MIT
import Foundation

enum Vault {
    static func read(_ key: String) throws -> String { fatalError("No account may be used") }
}
extension ChatTransport {
    typealias Connectors = Fixture
    typealias Wire = Fixture
}
extension Connectors { typealias Wire = WebResponder }

/// Only declared fixtures can answer model and tool requests. Successful
/// searches are normalized by the production SDK and pages by the HTML reader.
private actor Network {
    static let shared = Network()
    var calls = [Data]()
    var bodySizes = [Int]()
    var notices = [String]()
    var output = ""
    var workers = 0
    var searches = 0
    var reads = 0
    var clock = false
    var width = 1800
    var prompts = 0
    var branch = "default"
    func reset(_ workers: Int, _ width: Int, _ branch: String) {
        calls = []; bodySizes = []; notices = []; output = ""; self.workers = workers
        clock = workers == 2; self.width = width; self.branch = branch
        searches = 0; reads = 0; prompts = 0
    }
    func notice(_ event: TurnEvent) {
        switch event {
        case .notice(let text), .detail(let text): notices.append(text)
        case .delta(let text): output += text
        default: break
        }
    }
    func grant(_ item: Decision) -> Bool { prompts += 1; return false }
    func getStatus() -> ([Data], [Int], [String], String, Int, Int, Int) {
        (calls, bodySizes, notices, output, searches, reads, prompts)
    }
    static func url(_ i: Int) -> String { "https://example.org/report-" + String(i) }
    func web(_ request: URLRequest) throws -> Data {
        let address = request.url!
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        if address.path == "/search" {
            let search = searches; searches += 1
            precondition(address.host == "api.tavily.com" && search < 2)
            let target = (workers == 0 ? [9251, 9210] : [7558, 9667])[search]
            var rows: [Object] = (0..<5).map { i in
                ["url": Self.url(i + 1 + 5 * search), "title": "Transit notes", "text": "x"]
            }
            let empty = try WebEvidence.search(rows).body
            let extra = target - empty.utf8.count
            for i in rows.indices {
                rows[i]["text"] = String(repeating: "a", count: 1 + extra / 5 + (i < extra % 5 ? 1 : 0))
            }
            let normal = try WebEvidence.search(rows).body
            precondition(normal.utf8.count == target)
            bodySizes.append(normal.utf8.count)
            return try JSONSerialization.data(withJSONObject: [
                "results": rows.map { row in
                    ["url": row.string("url"), "title": row.string("title"), "content": row.string("text")]
                }
            ])
        }
        let read = reads
        reads += 1
        precondition(request.url?.absoluteString == Self.url(read + 1) && request.httpMethod == "GET")
        let target = ((workers == 0 ? read == 1 : read == 0) ? 12500 : 11758)
        let lead = "Lead-\(read) "
        let unit = branch == "escaped" ? "朝🏝️\"\\" : "x"
        let after = " Tail-\(read)"
        var body = lead
        while body.utf8.count + unit.utf8.count + after.utf8.count < (target > 12000 ? 11940 : target) {
            body += unit
        }
        body +=
            String(repeating: "x", count: (target > 12000 ? 11940 : target) - body.utf8.count - after.utf8.count)
            + after
        if target > 12000 { body += String(repeating: "z", count: target - body.utf8.count) }
        let html = "<article>" + body + "</article>"
        let actual = try WebEvidence.page(html)
        bodySizes.append(actual.text.utf8.count)
        return Data(html.utf8)
    }
    func answer(_ request: URLRequest) throws -> Data {
        let input = request.httpBody!
        let body = try Native.object(input)
        let responses = body.string("model") == "gpt-6.3-astra"
        precondition(responses || body.string("model") == "deepseek-flash")
        let sequence = calls.count
        calls.append(input)
        func tool(_ id: String, _ name: String, _ args: Object) throws -> Object {
            ["id": id, "type": "function", "function": ["name": name, "arguments": try Native.json(args)]]
        }
        var calls = [Object]()
        var text = ""
        let phase = sequence - workers
        if phase < 0 {
            text = "Independent observation " + String(sequence) + " " + String(repeating: "t", count: width)
        } else if branch.hasPrefix("denied") {
            let turns = branch == "denied-twice" || branch == "denied-ignore" ? 2 : 1
            if phase < turns {
                for i in 0..<(branch == "denied-pair" ? 2 : 1) {
                    calls.append(try tool("blocked-\(phase)-\(i)", "web_search", ["query": "Verification code 123456"]))
                }
            } else if branch == "denied-ignore" {
                precondition(phase == turns)
                calls.append(try tool("must-not-run", "web_search", ["query": "Library hours"]))
            } else { text = "Unavailable." }
        } else if phase == 0 {
            if branch == "tiny" {
                let prompt = String(repeating: "case ", count: 700)
                calls.append(try tool("not-funded", "web_search", ["query": prompt]))
                calls.append(try tool("not-funded-2", "page_read", ["url": Self.url(1)]))
            } else {
                for i in 1...3 {
                    let prompt =
                        i == 3
                        ? "Verification code 123456"
                        : "Library hours \(i)"
                            + (workers == 0 ? String(repeating: " at listed branches", count: 20) : "")
                    calls.append(try tool("s\(i)", "web_search", ["query": prompt]))
                }
                if clock { calls.append(try tool("clock", "local_time", [:])) }
            }
        } else if phase == 1 {
            for i in 1...2 { calls.append(try tool("r\(i)", "page_read", ["url": Self.url(i)])) }
            if workers == 0 {
                for i in 4...5 {
                    let prompt = "Verification code 12345\(i)" + String(repeating: " at listed branches", count: 20)
                    calls.append(try tool("s\(i)", "web_search", ["query": prompt]))
                }
            } else {
                calls.append(try tool("r3", "page_read", ["url": Self.url(11)]))
            }
        } else {
            text = "Verified."
        }
        if responses {
            var items: [Object] = calls.map { item in
                let fn = item.object("function")
                return ["type": "function_call", "name": fn.string("name"), "arguments": fn.string("arguments"),
                        "call_id": item.string("id"), "status": "completed"]
            }
            if !text.isEmpty {
                items.append(["type": "message", "role": "assistant", "status": "completed",
                              "content": [["type": "output_text", "text": text]]])
            }
            let result: Object = ["status": "completed", "output": items,
                                  "usage": ["input_tokens": 739, "output_tokens": 400]]
            guard body.flag("stream") else { return try JSONSerialization.data(withJSONObject: result) }
            var frames: [Object] = items.enumerated().map { index, item in
                ["type": "response.output_item.done", "output_index": index, "item": item]
            }
            frames.append(["type": "response.completed", "response": result])
            return Data(try frames.map { "data: " + (try Native.json($0)) + "\n\n" }.joined().utf8)
        }
        var row: Object = ["role": "assistant", "content": text]
        if !calls.isEmpty { row["tool_calls"] = calls }
        let choice: Object = ["message": row, "finish_reason": calls.isEmpty ? "stop" : "tool_calls"]
        let usage = ["prompt_tokens": workers == 0 ? 739 : 2701, "completion_tokens": 400]
        return try JSONSerialization.data(withJSONObject: ["choices": [choice], "usage": usage] as Object)
    }
}
enum WebResponder {
    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse)
    {
        try await route.beforeResume?()
        return (
            try await Network.shared.web(request),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
    }
}
enum Fixture {
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse
    {
        let reply = try await fetch(request, route: route, limit: 2_000_000)
        if route.provider == "openai-responses" {
            for offset in stride(from: 0, to: reply.count, by: 53) {
                try await receive(reply.subdata(in: offset..<min(offset + 53, reply.count)))
            }
            return HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        }
        let raw = try Native.object(reply)
        let choice = raw.objects("choices")[0]
        var delta = choice.object("message")
        let calls = delta.objects("tool_calls")
        if !calls.isEmpty {
            delta["tool_calls"] = calls.enumerated().map { index, call -> Object in
                var copy = call
                copy["index"] = index
                return copy
            }
        }
        let frame: Object = [
            "choices": [["index": 0, "delta": delta, "finish_reason": choice.string("finish_reason")] as Object],
            "usage": raw.object("usage"),
        ]
        let bytes = Data(("data: " + (try Native.json(frame)) + "\n\ndata: [DONE]\n\n").utf8)
        for index in stride(from: 0, to: bytes.count, by: 17) {
            try await receive(bytes.subdata(in: index..<min(index + 17, bytes.count)))
        }
        return HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await route.beforeResume?()
        return try await Network.shared.answer(request)
    }
}

@main struct Run {
    /// Exercise all model request projections, including the final follow-up.
    /// Parallel workers receive compact synthetic text. Unavailable mock calls
    /// are denied locally, producing the exact response envelope without I/O.
    static func main() async throws {
        let args = CommandLine.arguments
        let store = LocalStore(at: URL(fileURLWithPath: args[1]), origin: "fixture")
        try await boundaries(store)
        for provider in ["openai-responses", "deepseek"] {
            for stream in [false, true] {
                try await exercise(store, provider, stream)
                try await denied(store, provider, stream)
            }
        }
        print("Tool receipts, immutable history, source retention, short budgets and final synthesis passed.")
    }

    static func denied(_ store: LocalStore, _ provider: String, _ stream: Bool) async throws {
        for kind in ["denied-once", "denied-pair", "denied-twice", "denied-ignore"] {
            var model = Service.preset(.chat, provider)
            model.stream = stream
            var source = Service.preset(.search, "tavily")
            source.webTrial = true
            var prefs = Preferences()
            prefs.services = [model, source]
            prefs.selectedChat = model.id
            prefs.choose(.binding(source), for: .search)
            prefs.incremental = true
            prefs.maxRounds = 8
            let conversation = Conversation(title: "Search outcome")
            let user = Message(role: "user", text: "Check the library hours.")
            try await store.persist(conversation, messages: [user])
            let turn = UserTurn(conversation: conversation, history: [user], research: false, image: nil, mime: nil)
            let log = Network.shared
            await log.reset(0, 0, kind)
            let agent = Agent(prefs: prefs, store: store, events: { await log.notice($0) }, allow: { await log.grant($0) })
            do {
                try await agent.run(turn)
                precondition(kind != "denied-ignore")
            } catch VeyFault.native("limit") {
                precondition(kind == "denied-ignore")
            }
            let (requests, _, _, text, queries, pages, prompts) = await log.getStatus()
            let single = kind == "denied-once"
            precondition(queries == 0 && pages == 0 && prompts == (single ? 1 : 2))
            precondition(requests.count == (single || kind == "denied-pair" ? 2 : 3))
            let last = try Native.object(requests.last!)
            let closed = provider == "openai-responses" ? last.string("tool_choice") == "none" : !last.keys.contains("tools")
            precondition(closed != single)
            precondition(text == (kind == "denied-ignore" ? "" : "Unavailable."))
        }
    }

    static func exercise(_ store: LocalStore, _ provider: String, _ stream: Bool) async throws {
        let responses = provider == "openai-responses"
        for branch in ["default", "escaped", "wide", "tiny"] {
            for size in [0, 2, 3] {
                var model = Service.preset(.chat, provider); model.stream = stream
                var source = Service.preset(.search, "tavily"); source.webTrial = true
                var prefs = Preferences(); prefs.services = [model, source]; prefs.selectedChat = model.id
                for use in WebUse.allCases { prefs.choose(.binding(source), for: use) }
                prefs.choose(.builtin, for: .read)
                prefs.contextBudget = branch == "tiny" ? 2500 : (branch == "wide" ? 50000 : 24576)
                prefs.incremental = stream
                prefs.diagnostics = true; prefs.theme.showToolActivity = true
                let question =
                    size == 0 ? "Verify one date." : (size == 2 ? "多角度核对证据" : "Three independent reviews")
                let plan = ResearchPlan().resolved(for: question)
                precondition(plan.automatic && plan.count == size)
                var conversation = Conversation(title: "Report")
                if size == 0 {
                    conversation.instructions = String(repeating: "i", count: branch == "tiny" ? 64 : 1419)
                }
                let user = Message(role: "user", text: question)
                try await store.persist(conversation, messages: [user])
                let turn = UserTurn(
                    conversation: conversation, history: [user], research: size > 0, image: nil, mime: nil,
                    researchPlan: plan)
                let log = Network.shared
                await log.reset(size, branch == "tiny" ? 42 : (size == 2 ? 3410 : 2257), branch)
                let agent = Agent(
                    prefs: prefs, store: store, events: { await log.notice($0) }, allow: { await log.grant($0) }
                )
                do {
                    try await agent.run(turn)
                    precondition(branch != "tiny")
                } catch VeyFault.native("context_followup") {
                    precondition(branch == "tiny")
                }
                let (belong, sizes, notices, text, queries, pages, prompts) = await log.getStatus()
                if branch == "tiny" {
                    precondition(belong.count == size + 1 && queries == 0 && pages == 0 && prompts == 0)
                    continue
                }
                precondition(belong.count == size + 3 && queries == 2 && pages == 2 && text == "Verified.")
                precondition(prompts == (size == 0 ? 3 : 2))
                precondition(sizes == (size == 0 ? [9251, 9210, 11758, 12059] : [7558, 9667, 12059, 11758]))
                let modelPackets = try belong.suffix(3).map { try Native.object($0) }
                let menu = try Native.json(modelPackets[0].objects("tools"))
                let final = modelPackets[2]
                let expected =
                    ["s1", "s2", "s3"] + (size == 2 ? ["clock"] : [])
                    + ["r1", "r2"] + (size == 0 ? ["s4", "s5"] : ["r3"])
                let byID: [String: String]
                let closed = responses ? final.string("tool_choice") == "none" : !final.keys.contains("tools")
                let attached = !responses && closed ? 2 : 3
                for (phase, packet) in modelPackets.prefix(attached).enumerated() {
                    let current = try Native.json(packet.objects("tools"))
                    precondition(current == menu && !packet.objects("tools").isEmpty)
                    if phase < 2 { precondition(!packet.keys.contains("tool_choice")) }
                }
                if !responses && closed {
                    let rows = final.objects("messages")
                    precondition(rows.last?.string("role") == "user" && rows.count == 2)
                    let body = rows.last!.string("content")
                    let encoded = body.components(separatedBy: "\n")[1]
                    let records = try JSONSerialization.jsonObject(with: Data(encoded.utf8)) as! [Object]
                    precondition(records.count == expected.count && body.contains(question))
                    byID = Dictionary(uniqueKeysWithValues: zip(expected, records.map { $0.string("result") }))
                } else {
                    let key = responses ? "input" : "messages"
                    let earlier = modelPackets[1].objects(key), all = final.objects(key)
                    let before = try Native.json(earlier)
                    let replay = try Native.json(Array(all.prefix(earlier.count)))
                    precondition(before == replay)
                    let issued = responses
                        ? all.filter { $0.string("type") == "function_call" }.map { $0.string("call_id") }
                        : all.flatMap { $0.objects("tool_calls").map { $0.string("id") } }
                    let actual = all.filter {
                        responses ? $0.string("type") == "function_call_output" : $0.string("role") == "tool"
                    }
                    let ids = actual.map { $0.string(responses ? "call_id" : "tool_call_id") }
                    precondition(ids == issued && ids == expected)
                    byID = Dictionary(uniqueKeysWithValues: zip(ids, actual.map { $0.string(responses ? "output" : "content") }))
                }
                for (i, id) in ["s1", "s2"].enumerated() {
                    let content = byID[id]!
                    let rows = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [Object]
                    precondition(content.utf8.count == sizes[i] && rows?.count == 5)
                }
                for id in size == 0 ? ["s3", "s4", "s5"] : ["s3", "r3"] {
                    precondition(byID[id]?.utf8.count == 39)
                }
                let note = L("Page excerpts were shortened to fit the remaining context.")
                let count = notices.filter { $0 == note }.count
                let shortened = count == 1
                precondition(count <= 1)
                if branch == "escaped" || (branch == "default" && size > 0) { precondition(shortened) }
                if branch == "wide" { precondition(!shortened && !closed) }
                if shortened { precondition(closed) }
                for (index, id) in ["r1", "r2"].enumerated() {
                    let value = byID[id]!
                    precondition(value.contains("Lead-\(index)") && value.contains("Tail-\(index)"))
                    precondition(!value.contains("�"))
                    if shortened {
                        precondition(
                            value.contains(Network.url(index + 1))
                                && value.contains("[excerpt shortened locally]"))
                    } else {
                        precondition(value.utf8.count == sizes[index + 2])
                    }
                }
                let estimated = notices.first { $0.contains("estimated input tokens") } ?? ""
                print(
                    provider, "Workers", size, branch, stream ? "SSE" : "JSON", estimated, "page bytes",
                    byID["r1"]!.utf8.count, byID["r2"]!.utf8.count)
            }
        }
    }

    static func boundaries(_ store: LocalStore) async throws {
        var model = Service.preset(.chat, "deepseek")
        model.stream = false
        var prefs = Preferences()
        prefs.services = [model]
        var bench = ToolBench(
            prefs: prefs, store: store, memories: [], documents: [], events: { _ in }, allow: { _ in false },
            exchangeID: uuid())
        bench.chat = model
        try await bench.setup("Verify this report.", research: false)
        let url = Network.url(1)
        let header = "Source URL\n" + url + "\n\n"
        let divider = "\n[excerpt shortened locally]\n"
        let report = String(repeating: "🌿", count: 2000)
        let tool = "page_read"
        func result(_ id: String, _ name: String, _ body: String, page: Bool) -> ToolDelivery {
            ToolDelivery(
                id: id, name: name, content: body, outcome: .completed, evidence: RequestEvidence(),
                web: page ? .page(shortened: false) : nil, localPageURL: page ? url : nil)
        }
        func project(_ inputs: [ToolDelivery], capacity: Int, final: Int? = nil, remote: Bool = false) throws
            -> [Object]
        {
            var b = bench
            if remote { b.bindings[tool] = ["name": tool, "source": "fixture"] }
            let actions: [Object] = inputs.map { ["id": $0.id, "name": $0.name, "arguments": ["url": url]] }
            let assistant: Object = ["role": "assistant", "content": "Evidence", "calls": actions]
            var packet = try FollowUpBatch(assistant: assistant, pending: actions, capacity: capacity, bench: b)
            for (i, value) in inputs.enumerated() { try packet.append(value, at: i) }
            let projected = try packet.finish(capacity: final ?? capacity)
            let cost = try ContextPlan.toolAllowance(projected.messages)
            precondition(projected.charge == cost && cost <= (final ?? capacity))
            precondition(projected.messages.dropFirst().map { $0.string("tool_call_id") } == inputs.map(\.id))
            let original = try Native.json(assistant)
            let echoed = try Native.json(projected.messages[0])
            precondition(original == echoed)
            return Array(projected.messages.dropFirst())
        }
        func shouldStop(_ inputs: [ToolDelivery], remote: Bool = false, ceiling: Int = 1900) throws {
            do {
                _ = try project(inputs, capacity: ceiling, remote: remote);
                preconditionFailure("Unchanged result did not fit")
            } catch VeyFault.native("context_followup") {}
        }
        let first = result("first", tool, header + report, page: true)
        let second = result("second", tool, report, page: true)
        let short = result("short", tool, "A compact source.", page: true)
        let both = [first, second, short]
        try shouldStop(both, ceiling: 420)
        try shouldStop([first], remote: true)
        try shouldStop([first, result("remote", "connector", "MCP", page: false)])
        try shouldStop([first, result("video", "video_generate", "done", page: false)])
        try shouldStop([result("unverified", tool, report, page: false)])
        for content in [try Native.json([["text": report]]), try Native.json(["body": report])] {
            try shouldStop([result("json", "web_search", content, page: false)])
            try shouldStop([result("json", tool, content, page: true)])
            try shouldStop([result("json", tool, header + "[Page excerpt shortened]\n" + content, page: true)])
        }
        let untouched = try project(both, capacity: 20000)
        for i in both.indices { precondition(untouched[i].string("content") == both[i].content) }
        var sensitive = first
        sensitive.localPageURL = url + "?query=private"
        try shouldStop([sensitive])
        var altered = first
        altered.localPageURL = nil
        try shouldStop([altered])
        let changed = try project(both, capacity: 20000, final: 1950)
        precondition(changed.last?.string("content") == short.content)
        var accepted = 0
        for maximum in stride(from: 1100, through: 8800, by: 37) {
            let projected: [Object]
            do { projected = try project(both, capacity: maximum) } catch VeyFault.native("context_followup") {
                continue
            }
            accepted += 1
            var lengths = [Int]()
            for item in projected.prefix(2) {
                var raw = item.string("content")
                if raw.hasPrefix(header) { raw.removeFirst(header.count) }
                raw = raw.replacingOccurrences(of: divider, with: "").replacingOccurrences(of: "…", with: "")
                precondition(raw.utf8.count >= 1024 && !raw.contains("�"))
                lengths.append(raw.utf8.count)
            }
            precondition(abs(lengths[0] - lengths[1]) <= header.utf8.count + 8)
            precondition(projected.last?.string("content") == short.content)
        }
        precondition(accepted > 150)
        print("Context sweep", accepted, "admitted budgets retained at least 1,024 original bytes per long source.")
    }
}
