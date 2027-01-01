// SPDX-License-Identifier: MIT
import Foundation

// An isolated host for the real Apple planner, approval, fan-out and synthesis.
enum Vault {
    static func read(_ id: String) throws -> String {
        if id == "balance-first" || id == "balance-second" { return id }
        if id == "fixture-sustained" { return "offline-sustained" }
        if id == "fixture-web-key" { return "synthetic-online" }
        if id == "fixture-web-proxy" { return "https://test:example@proxy.example:443" }
        fatalError("Unexpected credential access")
    }
}
extension ChatTransport {
    typealias Connectors = Fixture
    typealias Wire = Fixture
}
actor Fixture {
    static let shared = Fixture()
    private var replies = [String]()
    private var calls = [Data]()
    private var usage = 0
    private var beforeReply: (@MainActor @Sendable () -> Void)?
    func reset(_ replies: [String], beforeReply: (@MainActor @Sendable () -> Void)? = nil) {
        self.beforeReply = beforeReply
        self.replies = replies
        calls = []
        usage = 0
    }
    func countUsage(_ event: TurnEvent) {
        if case .usage = event { usage += 1 }
    }
    func result() -> ([Data], Int) { (calls, usage) }
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse {
        let bytes: Data
        if route.apiKey == "synthetic-online" {
            let row = try Native.object(await shared.reply(request,route:route)).objects("choices")[0]
            var delta = row.object("message")
            if !delta.objects("tool_calls").isEmpty {
                delta["tool_calls"] = delta.objects("tool_calls").enumerated().map { n,item -> Object in
                    var copy = item
                    copy["index"] = n
                    return copy
                }
            }
            let chunks: [Object] = [
                ["choices":[["delta":delta,"index":0] as Object]],
                ["choices":[["delta":Object(),"finish_reason":row.string("finish_reason"),"index":0] as Object]],
            ]
            let frames = try chunks.map { "data: " + (try Native.json($0)) + "\r\n\r\n" }.joined()
            bytes = Data((frames + "data: [DONE]\r\n\r\n").utf8)
        } else if route.apiKey.hasPrefix("balance-") {
            bytes = try await CreditFixture.shared.respond(request, route)
        } else {
            guard route.apiKey == "offline-sustained" else { fatalError("Unexpected simulated stream") }
            bytes = try await LongFixture.shared.respond(request, route: route)
        }
        // Deliberately split UTF-8, SSE framing and the continuation marker.
        for start in stride(from:0, to:bytes.count, by:7) {
            try await receive(bytes.subdata(in:start..<min(start+7,bytes.count)))
        }
        return HTTPURLResponse(url:request.url!, statusCode:200, httpVersion:nil, headerFields:nil)!
    }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        if route.apiKey.hasPrefix("balance-") { return try await CreditFixture.shared.respond(request, route) }
        if route.apiKey == "offline-sustained" {
            return try await LongFixture.shared.respond(request, route: route)
        }
        return try await shared.reply(request, route: route)
    }
    func reply(_ request: URLRequest, route: ServiceRoute) async throws -> Data {
        let bearer = request.value(forHTTPHeaderField: "Authorization")
        let expected = ["deepseek":"api.deepseek.com","openai":"api.openai.com"][route.provider]
        let synthetic = expected != nil && route.apiKey == "synthetic-online"
            && bearer == "Bearer synthetic-online" && request.url?.host == expected
        guard let data = request.httpBody, synthetic || (route.apiKey.isEmpty && bearer == nil),
            !replies.isEmpty else { fatalError("Unexpected retry or credential") }
        calls.append(data)
        let value = replies.removeFirst()
        if let change = beforeReply {
            beforeReply = nil
            await change()
        }
        if value == "url-cancelled" { throw URLError(.cancelled) }
        if value == "context" { throw NetworkFault.contextLimit }
        if value == "rate" { throw NetworkFault.http(429) }
        if value.hasPrefix("compare:") {
            var tools = [Object]()
            for op in value.dropFirst(8).split(separator:",") {
                let read = op == "p1" || op == "p2"
                let args: [String:String] = read ? (route.provider == "deepseek" ? ["ref":String(op)]
                    : ["url":op == "p1" ? WebResponder.target : WebResponder.other]) : ["query":"\(op) hours"]
                tools.append(["id":"id-\(calls.count)-\(tools.count)","type":"function",
                              "function":["name":read ? "page_read":"web_search","arguments":try Native.json(args)]])
            }
            let message: Object = ["role":"assistant","tool_calls":tools]
            return try JSONSerialization.data(withJSONObject:
                ["choices":[["message":message,"finish_reason":"tool_calls"] as Object]])
        }
        if ["lookup","reviewed-lookup","read","read-ref"].contains(value) {
            let search = value == "lookup" || value == "reviewed-lookup"
            let args = try Native.json(search ? ["query": value == "lookup" ? "Library hours" : "OTP 123456"] :
                (value == "read-ref" ? ["ref": "p1"] : ["url": WebResponder.target]))
            let tool: Object = ["id": value + String(calls.count), "type": "function",
                                "function": ["name": search ? "web_search" : "page_read", "arguments": args]]
            let part: Object = ["role": "assistant", "tool_calls": [tool]]
            return try JSONSerialization.data(withJSONObject:
                ["choices": [["message": part, "finish_reason": "tool_calls"] as Object]])
        }
        if ["half-tool", "half-end", "just-fits", "too-large", "invalid-text"].contains(value) {
            let count = value == "just-fits" ? 524286 : (value == "too-large" ? 1048580 : 524288)
            let text = value == "invalid-text" ? "NUL\u{0}marker" : String(repeating: "x", count: count)
            var part: Object = ["role": "assistant", "content": text]
            if value == "half-tool" {
                let function = ["name": "calculate", "arguments": #"{"expression":"21*2"}"#]
                part["tool_calls"] = [["id": "budget-tool", "type": "function", "function": function] as Object]
            } else if value == "half-end" || value == "just-fits" {
                let received = try Native.object(data).objects("messages").last
                precondition(received?.string("tool_call_id") == "budget-tool" && received?.string("content") == "42")
            }
            let choice: Object = ["message": part, "finish_reason": value == "half-tool" ? "tool_calls" : "stop"]
            return try JSONSerialization.data(withJSONObject: ["choices": [choice]])
        }
        if value == "shared-passage" {
            let call: Object = ["id": "excerpt-a", "type": "function", "function": [
                "name": "document_find", "arguments": #"{"query":"LanternHall"}"#]]
            let assistant: Object = ["role": "assistant", "tool_calls": [call]]
            let row: Object = ["message": assistant, "finish_reason": "tool_calls"]
            return try JSONSerialization.data(withJSONObject: ["choices": [row]])
        }
        if value == "unoffered" {
            let tool: Object = ["id":"missing-slot","type":"function","function":[
                "name":"memory_search","arguments":#"{"query":"UNAVAILABLE_SENTINEL"}"#]]
            return try JSONSerialization.data(withJSONObject:["choices":[["message":["role":"assistant","tool_calls":[tool]] as Object,
                                                                         "finish_reason":"tool_calls"] as Object]])
        }
        if value == "cached-reply" || value == "cache-request" {
            precondition(route.provider == "anthropic" && request.url?.path.hasSuffix("/v1/messages") == true)
            let read = value == "cached-reply" ? 1380 : 0
            let usage: Object = ["cache_creation_input_tokens": 1380 - read, "cache_read_input_tokens": read,
                                 "input_tokens": 32, "output_tokens": 12]
            let content: Object = value == "cached-reply"
                ? ["type":"text", "text":"18"]
                : ["type":"tool_use","id":"synthetic","name":"calculate","input":["expression":"3*6"]]
            let response: Object = ["role":"assistant", "type":"message", "usage":usage, "content":[content],
                                    "stop_reason": read == 0 ? "tool_use" : "end_turn"]
            return try JSONSerialization.data(withJSONObject:response)
        }
        if value == "worker-thinking-only" {
            let usage: Object = ["completion_tokens": 2048, "completion_tokens_details": ["reasoning_tokens": 2048]]
            let choice: Object = ["message": ["role":"assistant", "content":""], "finish_reason":"length"]
            return try JSONSerialization.data(withJSONObject:["choices":[choice], "usage":usage] as Object)
        }
        if value == "reasoning-only" || value == "capped-call" {
            let usage: Object = ["prompt_tokens":192, "completion_tokens":8192,
                                 "completion_tokens_details":["reasoning_tokens":8192]]
            var message: Object = ["role":"assistant","content":""]
            if value == "capped-call" {
                let fragment: Object = ["id":"unfinished","function":["name":"calculate","arguments":"{"]]
                message["tool_calls"] = [fragment]
                message["textOnlyLimit"] = true
            }
            let choice: Object = ["message":message, "finish_reason":"length"]
            return try JSONSerialization.data(withJSONObject:["choices":[choice], "usage":usage] as Object)
        }
        if value == "capped-empty" {
            let usage = ["prompt_tokens": 192, "completion_tokens": 8192,
                         "prompt_cache_hit_tokens": 128, "prompt_cache_miss_tokens": 64]
            let choice: Object = ["message":["role":"assistant","content":""], "finish_reason":"length"]
            return try JSONSerialization.data(withJSONObject:["choices":[choice], "usage":usage] as Object)
        }
        if value == "calculator" {
            let tool: Object = ["id":"fixture","type":"function","function":["name":"calculate","arguments":#"{"expression":"3*6"}"#]]
            return try JSONSerialization.data(withJSONObject:["choices":[["message":["role":"assistant","tool_calls":[tool]] as Object,
                                                                         "finish_reason":"tool_calls"] as Object]])
        }
        if value == "interrupted" { throw NetworkFault.response }
        if value == "canceled" { throw CancellationError() }
        var out: Object
        if route.provider == "openai-responses" {
            out = ["status":"incomplete", "output": [], "incomplete_details":["reason":value]]
        } else {
            var part: [String:String] = ["role":"assistant", "content": value == "stop" ? "verified" : ""]
            if value.hasPrefix("note:") { part["content"] = String(value.dropFirst(5)) }
            if value == "partial" { part["content"] = "DO-NOT-MERGE" }
            if value == "denied" { part["refusal"] = "declined" }
            let reason = value.hasPrefix("note:") ? "stop" : (["partial","denied"].contains(value) ? "length" : value)
            out = ["choices":[["message":part, "finish_reason":reason] as Object]]
        }
        return try JSONSerialization.data(withJSONObject: out)
    }
}

@main struct Integration {
    @MainActor static func confirmations() throws {
        let app = Session()
        var flash = Service.preset(.chat, "deepseek")
        flash.id = "flash"
        let pro = Service.preset(.chat, "anthropic")
        app.prefs.services = [flash, pro]
        app.prefs.selectedChat = flash.id
        app.mode = .research
        app.researchPlan.search = false
        app.researchPlan.count = 2
        app.researchPlan.worker = .fast
        let approved = try app.disclosure(.research)!
        precondition(approved.worker?.limit == 2048 && approved.worker?.effort == "thinking.type = disabled")
        app.researchPlan.count = 1
        let narrowed = try app.disclosure(.research)!
        precondition(narrowed.fingerprint != approved.fingerprint)
        app.delivery = approved
        app.approve(approved, remember: true)
        precondition(app.lastPlan == nil && app.prefs.approvals.isEmpty)
        app.researchPlan.count = 2
        app.researchPlan.worker = .standard
        let standard = try app.disclosure(.research)!
        precondition(standard.fingerprint != approved.fingerprint)
        app.delivery = approved
        app.approve(approved, remember: true)
        precondition(app.lastPlan == nil)
        app.researchPlan.worker = .extended
        app.researchPlan.angles[0] = "Secret custom question"
        let customized = try app.disclosure(.research)!
        precondition(!customized.fingerprint.contains("Secret custom question"))
        app.researchPlan.angles[0] = "Edited question"
        app.delivery = customized
        app.approve(customized, remember: true)
        precondition(app.lastPlan == nil)
        app.chooseModel(pro.id)
        precondition(app.researchPlan.worker == .standard && app.researchPlan.angles[0] == "Edited question")
        precondition(!app.researchPlan.search)
        app.chooseModel(flash.id)
        app.researchPlan.worker = .fast
        app.prefs.services[0].extra = #"{"max_completion_tokens":1900}"#
        precondition(app.researchPlan.worker == .standard)
        let custom = try app.disclosure(.research)!
        precondition(custom.worker?.limit == 1900 && custom.fingerprint != standard.fingerprint)
        app.prefs.services[0].extra = #"{"max_tokens":1931}"#
        app.delivery = custom
        app.approve(custom, remember: false)
        precondition(app.lastPlan == nil)
        app.prefs.services[0].extra = ""
        app.researchPlan.angles[0] = ""
        app.prefs.confirmEveryTime = false
        app.researchPlan.worker = .fast
        app.prefs.approvals = [approved.fingerprint]
        app.send()
        precondition(app.lastPlan == nil && app.delivery?.worker?.mode == .fast)
        app.prefs.approvals = []
        app.approve(app.delivery!, remember: true)
        precondition(app.lastPlan?.worker == .fast && app.researchPlan.worker == .standard)
        precondition(app.prefs.approvals.isEmpty && !app.researchPlan.search)
        app.researchPlan.worker = .extended
        app.mode = .chat
        precondition(app.researchPlan == ResearchPlan())
        print("Approval rejects stale count, mode, angle and cap. Model changes preserve source restrictions. One-turn mode consumed.")
    }

    static func test(_ mode: ResearchWorkerMode, research: Bool = true, custom: Int? = nil,
                     provider: String = "deepseek", replies: [String], count: Int = 3, failure: VeyFault? = nil) async throws {
        var model = Service.preset(.chat, provider)
        model.stream = false
        model.useTools = false
        if let custom { model.extra = "{\"max_completion_tokens\":\(custom)}" }
        var prefs = Preferences()
        prefs.useDocuments = false
        prefs.useMemory = false
        prefs.enabledTools = false
        prefs.builtInSearch = false
        prefs.services = [model]
        prefs.contextBudget = 8192
        prefs.depth = 3
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1]), origin: "fixture")
        let agent = Agent(prefs: prefs, store: store,
                          events: { await Fixture.shared.countUsage($0) }, allow: { _ in false })
        var plan = ResearchPlan()
        plan.search = false
        plan.count = count
        plan.worker = mode
        let turn = UserTurn(conversation: Conversation(title: "Offline", privateMode: true),
                            history: [Message(role: "user", text: "Check a synthetic fact.")],
                            research: research, image: nil, mime: nil, researchPlan: plan)
        await Fixture.shared.reset(replies)
        do {
            try await agent.run(turn)
            precondition(failure == nil)
        } catch let fault as VeyFault {
            precondition(fault == failure, "Unexpected fault \(fault)")
        } catch is CancellationError {
            precondition(replies == ["canceled"])
        }
        let (calls, usage) = await Fixture.shared.result()
        precondition(calls.count == replies.count)
        precondition(usage == replies.filter { !["interrupted", "canceled"].contains($0) }.count)
        if provider == "deepseek" {
            for (idx, data) in calls.enumerated() {
                let body = try Native.object(data)
                let worker = research && idx < count
                let limit = custom ?? (worker ? mode.limit : 16384)
                precondition(body.integer("max_tokens") == limit)
                precondition(body["max_completion_tokens"] == nil)
                if worker && mode == .fast {
                    precondition(body.object("thinking").string("type") == "disabled")
                    precondition(body["reasoning_effort"] == nil)
                } else {
                    precondition(body.object("thinking").string("type") == "enabled")
                    precondition(body.string("reasoning_effort") == "high")
                }
                if !worker {
                    precondition(!String(decoding: data, as: UTF8.self).contains("DO-NOT-MERGE"))
                }
            }
        }
        print("Passed", provider, mode.rawValue, research ? "research" : "single", replies.joined(separator: ","), calls.count, usage)
    }

    @MainActor static func replyStreamChecks() async throws {
        var handoff = TextDeliveryBuffer(displayPaced: true)
        precondition(handoff.take("  ", end: false, now: 1) == nil)
        precondition(handoff.take("初", end: false, now: 1.001) == "  初")
        precondition(handoff.take("始", end: false, now: 1.002) == "始")
        precondition(handoff.take("", end: true, now: 1.003) == nil)

        let reply = ReplyStream()
        func visible() -> String { reply.blocks.map(\.value).joined() + reply.tail }
        func drain(_ target: String) async throws {
            for _ in 0..<250 {
                if visible().utf8.count == target.utf8.count { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            precondition(reply.text.utf8.elementsEqual(target.utf8))
            precondition(visible().utf8.elementsEqual(target.utf8))
            precondition(reply.blocks.allSatisfy { $0.value.utf8.count <= 2600 })
        }

        reply.append("初")
        precondition(visible() == "初")
        reply.append("始")
        try await drain("初始")  // No further network event is needed.
        // Keep the exact prefix while avoiding blank pulses before visible text.
        for (pad, glyph) in [(String(repeating: " ", count: 24), "初"),
                             (String(repeating: "　", count: 8), "👨‍👩‍👧‍👦"),
                             (String(repeating: "\u{200B}", count: 8), "e\u{301}")] {
            reply.reset()
            var split = TextDeliveryBuffer(displayPaced: true)
            for value in [pad, pad, glyph] {
                if let text = split.take(value, end: false, now: 1) { reply.append(text) }
            }
            precondition(visible().utf8.elementsEqual((pad + pad + glyph).utf8))
        }
        let waiting = Session()
        waiting.updateActivity(.route("fixture"))
        for prefix in ["\u{200B}", "\u{2060}", "\u{FEFF}", "\u{200D}", "\u{FE0F}", "\u{2066}\u{2069}"] {
            waiting.updateActivity(.delta(prefix))
            precondition(waiting.phase == L("Working on your request"))
            reply.reset(prefix)
            precondition(visible().isEmpty && reply.text.utf8.elementsEqual(prefix.utf8))
            reply.append("文")
            precondition(visible().utf8.elementsEqual((prefix + "文").utf8))
        }
        waiting.updateActivity(.delta("👩🏽‍💻"))
        precondition(waiting.phase.isEmpty)
        reply.reset()
        // Preserve the per-pulse byte budget even for a very long blank
        // prefix. No network event is needed to stop the fallback indicator.
        for padding in [" ", "　", "\u{200B}"] {
            let text = String(repeating: padding, count: 4096) + "初👩🏽‍💻"
            reply.reset(text)
            precondition(reply.showingOnlyPrefix && !ReplyVisibility.hasText(visible()))
            try await drain(text)
            precondition(!reply.showingOnlyPrefix && ReplyVisibility.hasText(visible()))
            reply.reset(text)
            precondition(reply.showingOnlyPrefix)
            reply.cancelPreview()
            precondition(!reply.showingOnlyPrefix)
        }
        reply.reset()
        let long = String(repeating: " ", count: 640) + String(repeating: "x", count: 960)
        reply.append(long)
        precondition(visible().contains("x") && visible().utf8.count <= 1536)
        try await drain(long)
        let marks = "\u{200B}Q" + String(repeating: "\u{301}", count: 4096)
        reply.reset(marks)
        precondition(visible().utf8.count <= 1539 && marks.utf8.starts(with: visible().utf8))
        try await drain(marks)
        reply.reset()
        let code = String(repeating: "let value = 42  // e\u{301} 👩🏽‍💻 漢字\n", count: 150)
        let sample = "```swift\n" + code + "```\n\nEnglish 中文 日本語 👩🏽‍💻 e\u{0301}"
        for scalar in sample.unicodeScalars { reply.append(String(scalar)) }
        try await drain(sample)
        guard let first = reply.blocks.first else { preconditionFailure("Expected a stable code block") }
        let prefix = String(first.value.dropFirst("```swift\n".count))
        precondition((prefix + reply.codeRemainder(after: 0)).utf8.elementsEqual(code.utf8))
        // The copy action uses the original message. Check the bytes again
        // after a real SQLite save and re-open without touching the clipboard.
        let url = URL(fileURLWithPath: CommandLine.arguments[1] + ".stream-visible")
        let thread = Conversation(title: "Render test")
        let messages = [Message(role: "user", text: "Sample", time: 1),
                        Message(role: "assistant", text: reply.text, time: 2)]
        let key = messages[1].id
        do {
            let store = LocalStore(at: url, origin: "first")
            try await store.persist(thread, messages: messages)
        }
        let reopened = LocalStore(at: url, origin: "second")
        let page = try await reopened.messageWindow(thread: thread.id, endingAt: key, extended: false, bytes: 64_000)
        let stored = page.records?.last?.data
        precondition(stored?.id == key && stored?.text.utf8.elementsEqual(sample.utf8) == true)
        print("Formatted text, code copy source and an independent SQLite read matched byte for byte.")
        reply.reset()
        let burst = String(repeating: "海", count: 32_768)
        reply.append(burst)
        precondition(reply.text == burst && !visible().isEmpty && visible().utf8.count <= 1539)
        let stopped = visible()
        reply.cancelPreview()
        try await Task.sleep(for: .milliseconds(50))
        precondition(visible() == stopped && reply.text == burst)
        reply.reset()
        reply.append("New turn")
        try await Task.sleep(for: .milliseconds(25))
        precondition(visible() == "New turn")
        // A batched provider can pause for hundreds of milliseconds. Show
        // something immediately, then drain via the clock with no next packet.
        reply.reset()
        let family = "👨‍👩‍👧‍👦"
        let grouped = family + String(repeating: "海", count: 30)
        reply.append(grouped)
        precondition(visible().hasPrefix(family) && visible().utf8.count < 36)
        precondition(reply.text.utf8.elementsEqual(grouped.utf8))
        try await drain(grouped)
        reply.reset()
        reply.append(String(repeating: "界", count: 36))
        let partial = visible()
        reply.cancelPreview()
        try await Task.sleep(for: .milliseconds(80))
        precondition(visible() == partial && reply.text.utf8.count == 108)
        reply.reset("Fresh")
        precondition(visible() == "Fresh")
        try await Task.sleep(for: .milliseconds(70))
        precondition(visible() == "Fresh")
        print("Immediate handoff, idle flush, code fences, graphemes, stop and reset passed.")
    }

    static func main() async throws {
        try await correctionInclusion()
        try localReceipts()
        try await activityReceipts()
        try await pageNoticeWindow()
        try await cacheChecks()
        try await replyStreamChecks()
        try await creditChecks()
        try await sustainedChecks()
        try await configuredToolChecks()
        try await replyStorageChecks()
        try await automaticChecks()
        try await countOnlyChecks()
        try await workerScopeChecks()
        try await automaticWebChecks()
        try await publicAccessChecks()
        try await stagedDraftChecks()
        try await stagedContextChecks()
        try await capacityEdges()
        try await contextChecks()
        try confirmations()
        try await webRouting()
        try await deepSeekRouting()
        try await repeatedReadChecks()
        try await recipientChecks()
        try await pageReferenceChecks()
        try await terminalAnswerChecks()
        try await replyBudgetChecks()
        try await memoryControls()
        try await automaticMemoryDiagnostics()
        try await pendingWebApproval()
        try await researchWebRestrictions()
        try await researchWebScope()
        try await libraryChecks()
        try await followUp()
        try await reviewLifecycle()
        try await attachmentSelection()
        for mode in [ResearchWorkerMode.standard, .extended, .fast] {
            try await test(mode, replies: ["stop","stop","stop","stop"])
            try await test(mode, research: false, replies: ["stop"])
            try await test(mode, replies: ["length","partial","length"], failure: .native("research_output_limit"))
        }
        try await test(.standard, custom: 3501, replies: ["stop","stop","stop","stop"])
        try await test(.extended, replies: ["stop","partial","length","stop"])
        try await test(.fast, replies: ["length","denied","interrupted"], failure: .native("provider_refused"))
        try await test(.fast, replies: ["length","interrupted","partial"], failure: .unavailable)
        try await test(.fast, replies: ["canceled"], count: 1)
        try await test(.fast, replies: ["content_filter"], count: 1, failure: .native("provider_refused"))
        try await test(.standard, provider: "openai-responses", replies: ["max_output_tokens"], count: 1, failure: .native("research_output_limit"))
        try await test(.extended, provider: "openai-responses", replies: ["content_filter"], count: 1, failure: .native("provider_refused"))
        try await test(.standard, provider: "openai-responses", replies: ["other"], count: 1, failure: .unavailable)
    }
}

extension Integration {
    static func cacheChecks() async throws {
        let standard = Service.preset(.chat, "anthropic")
        let relay = "https://api.openai-proxy.org/anthropic/v1"
        var known = standard
        known.baseURL = relay + "/messages"
        precondition(known.chatRoot == relay && known.automaticMessageCache)
        var custom = known
        custom.baseURL = "https://relay.example/anthropic/v1/messages"
        precondition(!custom.automaticMessageCache && custom.chatRoot == custom.baseURL)
        let restored = try JSONDecoder().decode(Service.self, from:JSONEncoder().encode(known))
        precondition(restored == known && restored.messageCache == nil)
        var other = Service.preset(.chat, "deepseek")
        other.messageCache = .conversation
        precondition(!other.supportsMessageCache)
        func policy(_ m: Service, _ other:Bool = false, _ external:Bool = false) -> MessageCacheMode? {
            m.cachePolicy(privateMode:false,research:false,customInstructions:false,externalTools:external,
                          originalRecipient:!other)
        }
        precondition(policy(other) == nil && policy(known, true) == nil && policy(known, false, true) == nil)
        for root in [relay+".spoof", "https://api.openai-proxy.org.example/anthropic/v1", relay+"/other",
                     "http://127.0.0.1:1234/v1"] {
            var copy = known
            copy.baseURL = root
            precondition(policy(copy) == nil)
        }
        var off = known
        off.messageCache = .off
        var whole = custom
        whole.baseURL = "https://relay.example/anthropic/v1"
        whole.messageCache = .conversation
        let optIn = try JSONDecoder().decode(Service.self, from: JSONEncoder().encode(whole))
        precondition(optIn == whole && policy(optIn) == .conversation && policy(whole,true) == nil)
        precondition(whole.cachePolicy(privateMode:false,research:true,customInstructions:false,externalTools:false,
                                       originalRecipient:true) == nil)
        let usage = ReportedUsage(["inputTokens":32,"cachedTokens":1380,"cacheWriteTokens":0],provider:"anthropic")
        precondition(usage.cached == 1380 && usage.writes == 0 && usage.input == 1412 && usage.ordinary == 32)
        let cases:[(Service,Bool,String,MessageCacheMode?)] = [
            (standard,false,"",.prefix),(known,false,"",.prefix),(known,false,"Private preference",nil),
            (off,false,"",nil),(whole,false,"",.conversation),(whole,true,"",nil),(known,true,"",nil)]
        for (var service,temporary,instructions,mode) in cases {
            service.stream = false
            var prefs = Preferences()
            prefs.services = [service]
            prefs.selectedChat = service.id
            prefs.builtInSearch = false
            prefs.customPrompt = instructions
            let store = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]), origin:"cache")
            let host = Agent(prefs:prefs,store:store,events:{await Fixture.shared.countUsage($0)},allow:{_ in false})
            let turn = UserTurn(conversation:Conversation(title:"Test",privateMode:temporary),
                                history:[Message(role:"user",text:"Calculate 3 * 6.")],
                                research:false,image:nil,mime:nil,staged:true)
            await Fixture.shared.reset(["cache-request", "cached-reply"])
            try await host.run(turn, commit: {})
            let (sent,reported) = await Fixture.shared.result()
            precondition(sent.count == 2 && reported == 2)
            let bodies = try sent.map {try Native.object($0)}
            for body in bodies {
                precondition(!body.objects("tools").isEmpty)
                precondition((body.object("cache_control").string("type") == "ephemeral") == (mode == .conversation))
                if mode != nil {
                    let system = body.objects("system")
                    precondition(system.count == 1 && system[0].object("cache_control").string("type") == "ephemeral")
                    precondition(!system[0].string("text").contains("Calculate 3"))
                } else {
                    precondition(body["cache_control"] == nil && !body.string("system").isEmpty)
                }
            }
            let schemas = try bodies.map {try Native.json($0.objects("tools"))}
            let anchors = try bodies.map {try Native.json($0.objects("system"))}
            precondition(schemas[0] == schemas[1] && anchors[0] == anchors[1])
        }
        print("Messages cache boundaries, two-request tool use, privacy, custom roots and usage passed.")
    }

    static func workerScopeChecks() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".scope"), origin: "fixture")
        let question = "Three independent reviews\n石英站 9–12 日の開館時間、\"17:00\" って？"
        let scoped = "Report one decisive finding or gap for your angle in at most 70 words. "
            + "Keep source IDs, units and key exceptions. Leave the overall judgment to the parent."
        for mode in ["explicit", "source", "partial", "alias", "ordinary", "auto", "one", "two", "angle",
                     "typedDefault", "extended", "fast", "search", "memory", "knowledge", "otherModel",
                     "otherHost", "customCap", "small", "otherProvider", "sustained"] {
            var service = Service.preset(.chat, "deepseek")
            service.stream = false
            var prefs = Preferences()
            var plan = ResearchPlan()
            plan.count = 3
            switch mode {
            case "alias": service.model = "deepseek-v4-flash"
            case "otherModel": service.model = "deepseek-v4-pro"
            case "otherProvider": service.provider = "openai"; service.baseURL = "https://fixture.invalid/v1"
            case "otherHost": service.baseURL = "https://fixture.invalid/v1"
            case "customCap": service.extra = #"{"max_tokens":2048}"#
            case "small": service.contextWindow = 4096
            case "auto": plan = ResearchPlan().resolved(for: question)
            case "one": plan.count = 1
            case "two": plan.count = 2
            case "angle": plan.angles[1] = "Compare the last departures."
            case "typedDefault": plan.angles[0] = ResearchPlan.defaults[0]
            case "extended": plan.worker = .extended
            case "fast": plan.worker = .fast
            case "search": plan.search = false
            case "memory": plan.memory = false
            case "knowledge": plan.knowledge = false
            case "sustained": prefs.sustainedTokens = 32768
            default: break
            }
            prefs.services = [service]
            prefs.selectedChat = service.id
            prefs.enabledTools = false
            prefs.useMemory = false
            prefs.useDocuments = true
            let excerpt = mode == "source" ? "EXCERPT-原文 [S9] \"17:00\"\n二行目" : nil
            let history = [Message(role: "user", text: "PRIOR-QUESTION"),
                           Message(role: "assistant", text: "PRIOR-REPLY"),
                           Message(role: "user", text: question, filename: excerpt == nil ? nil : "Station.txt",
                                   attachmentExcerpt: excerpt)]
            if mode == "auto" { precondition(plan.automatic && plan.count == 3) }
            let research = mode != "ordinary"
            let jobs = try research ? plan.jobs(question: question) : []
            let turn = UserTurn(conversation: Conversation(title: "Fixture", privateMode: true), history: history,
                                research: research, image: nil, mime: nil, researchPlan: plan)
            let expected = ["explicit", "source", "partial", "alias"].contains(mode)
            let agent = Agent(prefs: prefs, store: store, events: { event in
                if case .researchReview(let review) = event {
                    precondition(review.topics == turn.researchPlan.topics)
                    precondition(review.successCount == jobs.count - (mode == "partial" ? 1 : 0))
                }
            }, allow: { _ in preconditionFailure("Unexpected permission") })
            var answers = Array(repeating: "stop", count: jobs.count + 1)
            if mode == "partial" { answers[0] = "partial" }
            await Fixture.shared.reset(answers)
            try await agent.run(turn)
            let (calls, _) = await Fixture.shared.result()
            precondition(calls.count == answers.count, mode)
            let main = String(decoding: calls.last!, as: UTF8.self)
            precondition(main.contains("PRIOR-REPLY") && !main.contains(scoped) && !main.contains("DO-NOT-MERGE"))
            var angles = Set<String>()
            for data in calls.dropLast() {
                let packet = try Native.object(data)
                let messages = packet.objects("messages")
                precondition(messages.count == 2 && messages[0].string("role") == "system")
                precondition(messages[0].string("content") == (expected ? scoped : jobs[0].string("system")), mode)
                let body = messages[1].string("content")
                let json = try Native.object(Data(body.prefix { $0 != "\n" }.utf8))
                precondition(json.string("question") == question && angles.insert(json.string("angle")).inserted)
                precondition(!body.contains("PRIOR-REPLY") && packet.objects("tools").isEmpty)
                if let excerpt { precondition(body.contains("[S1]") && body.contains(excerpt)) }
                if expected {
                    precondition(packet.integer("max_tokens") == 2048 && packet.string("reasoning_effort") == "high")
                    precondition(packet.object("thinking").string("type") == "enabled")
                }
            }
            if research { precondition(angles == Set(plan.topics)) }
        }
        print("Worker instruction scope, evidence, caps and partial report handling passed.")
    }
    @MainActor static func automaticChecks() async throws {
        var model = Service.preset(.chat, "deepseek")
        model.stream = false
        let app = Session()
        app.prefs.services = [model]
        app.prefs.selectedChat = model.id
        app.mode = .research
        app.draft = "你有哪些工具？"
        let direct = try app.disclosure(.research)!
        let plan = direct.research!
        precondition(plan.automatic && plan.count == 0 && plan.valid && plan.topics.isEmpty && plan.readLinks)
        precondition(!direct.needsConfirmation(strict:false, nextModel:false, remembered:[]))
        let jobs = try plan.jobs(question: app.draft)
        precondition(jobs.isEmpty && plan.costSummary.contains("· 1"))
        app.researchPlan.count = 3
        let manual = try app.disclosure(.research)!
        precondition(manual.research?.count == 3 && manual.fingerprint != direct.fingerprint)
        app.approve(direct, remember: false)
        precondition(app.lastPlan == nil)
        app.researchPlan = ResearchPlan()
        let approved = try app.disclosure(.research)!
        app.send()
        precondition(app.delivery == nil && app.lastPlan == approved.research && app.pendingPrompt != nil)
        let folder = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathExtension("automatic")
        let store = LocalStore(at: folder, origin: "fixture")
        let thread = Conversation(title: "Tool selection", privateMode: true)
        var prefs = Preferences()
        prefs.services = [model]
        prefs.selectedChat = model.id
        let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
        for query in ["你有哪些工具？", "你在这里能做些什么？", "What tools can you use?", "What can I ask you to do?",
                      "使えるツールを教えて", "ここでは何を頼めますか？"] {
            for research in [false, true] {
                let turn = UserTurn(conversation: thread, history: [Message(role: "user", text: query)],
                                    research: research, image: nil, mime: nil)
                await Fixture.shared.reset(["stop"])
                try await agent.run(turn)
                let (calls, _) = await Fixture.shared.result()
                precondition(calls.count == 1)
                let packet = try Native.object(calls[0])
                let names = Set(packet.objects("tools").map { $0.object("function").string("name") })
                precondition(names.isSuperset(of: ["calculate", "web_search", "page_read","calendar_list","local_time"]))
                precondition(names.isDisjoint(with: ["memory_search", "document_find", "image_generate"]))
            }
        }
        var history = [Message]()
        var prefix = ""
        for query in ["你好", "18 * 24", "今天的新闻"] {
            history.append(Message(role: "user", text: query))
            let turn = UserTurn(conversation: thread, history: history, research: false, image: nil, mime: nil)
            await Fixture.shared.reset(["stop"])
            try await agent.run(turn)
            let (calls, _) = await Fixture.shared.result()
            precondition(calls.count == 1)
            let packet = try Native.object(calls[0])
            let tools = packet.objects("tools")
            let system = packet.objects("messages").first?.string("content") ?? ""
            let names = tools.map { $0.object("function").string("name") }
            precondition(Set(names) == ["calculate", "local_time", "page_read", "web_search", "calendar_list"]
                         && system.contains("web_search"))
            let thisPrefix = try Native.json(["system": system, "tools": tools])
            precondition(prefix.isEmpty || prefix == thisPrefix)
            prefix = thisPrefix
            history.append(Message(role: "assistant", text: "verified"))
        }
        for (query, expected) in [("Verify one date.", 0), ("多角度核对证据", 2), ("Three independent reviews", 3)] {
            let active = ResearchPlan().resolved(for: query)
            precondition(active.automatic && active.count == expected)
            let turn = UserTurn(conversation: thread, history: [Message(role: "user", text: query)],
                                research: true, image: nil, mime: nil, researchPlan: active)
            await Fixture.shared.reset(Array(repeating: "stop", count: expected + 1))
            try await agent.run(turn)
            let (calls, _) = await Fixture.shared.result()
            precondition(calls.count == expected + 1)
            for call in calls.dropLast() {
                let request = try Native.object(call)
                precondition(request.objects("tools").isEmpty)
            }
        }
        let workload = "多角度核对证据，看看延期有多大影响。"
        let auto = UserTurn(conversation:thread,history:[Message(role:"user",text:workload)],
                            research:true,image:nil,mime:nil)
        await Fixture.shared.reset(["partial","length","stop"])
        try await agent.run(auto)
        let (recovered,_)=await Fixture.shared.result()
        precondition(recovered.count == 3)
        let reply=String(decoding:recovered.last!,as:UTF8.self)
        precondition(reply.contains(workload) && reply.contains("No independent analysis completed.")
            && !reply.contains("DO-NOT-MERGE") && !reply.contains("unverified reports"))
        for fault in ["denied","interrupted"] {
            await Fixture.shared.reset(["length",fault])
            do { try await agent.run(auto);preconditionFailure("A refusal or transport error must not trigger a fresh answer") }
            catch let e as VeyFault {
                precondition(e == (fault=="denied" ? .native("provider_refused") : .unavailable))
            }
            let (stopped,_) = await Fixture.shared.result()
            precondition(stopped.count == 2)
        }
        print("All-length automatic plan used its one authorized primary call. Mixed failures stopped.")
        func prepare(_ text: String, _ options: Preferences) async throws -> ToolBench {
            let turn = UserTurn(conversation: thread, history: [Message(role: "user", text: text)],
                                research: false, image: nil, mime: nil)
            let host = Agent(prefs: options, store: store, events: { _ in }, allow: { _ in false })
            return try await host.prepare(turn, routes: [options.services[0]]).2
        }
        for query in ["现在几点了？今天星期几？别联网。","What time is it? Offline only.", "今日は何曜日？オフラインで。"] {
            let clock = try await prepare(query, prefs)
            precondition(clock.availableTools.contains("local_time"))
            precondition(clock.canBegin(["name":"local_time"]))
            let result = try await clock.run(["id":uuid(),"name":"local_time","arguments":Object()])
            let data = try Native.object(Data(result.content.utf8))
            precondition(result.outcome == .completed && Set(data.keys) == ["date","weekday","time"])
            precondition(result.web == nil && !result.content.contains(TimeZone.current.identifier))
            let bad = try await clock.run(["id":uuid(),"name":"local_time","arguments":["zone":"Asia/Tokyo"]])
            precondition(bad.outcome == .unavailable)
        }
        for text in ["What time can I visit the library?", "今天的新闻", "受付は何曜日？"] {
            let unrelated = try await prepare(text, prefs)
            precondition(unrelated.selected.contains { $0.string("name") == "local_time" })
            precondition(unrelated.availableTools.contains("calendar_list"))
        }
        let noClock = try await prepare("What time is it? Do not use tools.", prefs)
        precondition(!noClock.canBegin(["name":"local_time"]) && noClock.selected.isEmpty)
        let midnight = Date(timeIntervalSince1970:1_704_067_200)
        for (offset,day,weekday,time) in [(0,"2024-01-01","Monday","00:00:00"),(-3600,"2023-12-31","Sunday","23:00:00"),
                                          (20700,"2024-01-01","Monday","05:45:00")] {
            let raw=try DeviceClock.read(at:midnight,zone:TimeZone(secondsFromGMT:offset)!)
            let value=try Native.object(Data(raw.utf8))
            precondition(value.string("date")==day && value.string("weekday")==weekday && value.string("time")==time)
        }
        print("Direct clock requests used no calendar, location or web. No-tool opt-out and date boundaries passed.")
        let mixed = try await prepare("Search the web, read https://example.com and calculate 18 * 24.", prefs)
        let offered = Set(mixed.selected.map { $0.string("name") })
        precondition(offered.isSuperset(of: ["calculate", "web_search", "page_read"]))
        let denied = try await mixed.run(["id": "deny", "name": "web_search", "arguments": ["query": "fixture"]])
        precondition(denied.outcome == .declined)
        let local = try await mixed.run(["id": "allow", "name": "calculate", "arguments": ["expression": "18 * 24"]])
        precondition(local.outcome == .completed && local.content.contains("432"))
        let noTools = try await prepare("Do not use tools. Write a greeting.", prefs)
        precondition(noTools.selected.isEmpty && noTools.availableTools.isEmpty && noTools.peers.isEmpty)
        let offline = try await prepare("Offline only. Calculate 18 * 24.", prefs)
        precondition(Set(offline.selected.map { $0.string("name") }) == ["calculate", "local_time", "calendar_list"])
        let longControl = String(repeating: "上下文", count: 3100) + "，请不要联网。" + String(repeating: "more", count: 2500)
        let restricted = try ToolDiscovery.selection(longControl, from: Native.tools(["op":"catalog"]).objects("tools"))
        precondition(!ToolDiscovery.permitsNetwork(restricted.object("hints")))
        precondition(restricted.object("bindings")["web_search"] == nil)
        let noWeb = try await prepare("Do not search. Calculate 18 * 24.", prefs)
        precondition(Set(noWeb.availableTools).isDisjoint(with: ["web_search", "page_read"]))
        precondition(noWeb.selected.contains { $0.string("name") == "calculate" })
        prefs.choose(.disabled, for: .search)
        prefs.choose(.disabled, for: .read)
        let limited = try await prepare("What tools can you use?", prefs)
        precondition(Set(limited.availableTools).isDisjoint(with: ["web_search", "page_read"]))
        prefs.services[0].useTools = false
        let disabled = try await prepare("What tools can you use?", prefs)
        precondition(disabled.selected.isEmpty && disabled.availableTools.isEmpty)
        print("Independent planning, approved counts, multilingual tool availability, combinations and opt-outs passed.")
    }
}

extension Integration {
    @MainActor static func memoryControls() async throws {
        let db = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1] + ".scope"),origin:"scope")
        let model = Service.preset(.chat,"deepseek")
        var prefs = Preferences()
        prefs.services = [model]
        prefs.selectedChat = model.id
        prefs.memoryModel = model.id
        prefs.singleTimeline = true
        prefs.useMemory = true
        prefs.autoRemember = true
        prefs.useDocuments = true
        prefs.customPrompt = "SAVED-PREFERENCE"
        var thread = Conversation(title:"Scope")
        thread.checkpoint = "EARLIER-SUMMARY"
        thread.instructions = "THREAD-PREFERENCE"
        prefs.longID = thread.id
        let old = Message(role:"user",text:"OLDER-QUESTION",time:200,attachmentExcerpt:"OLD-FILE")
        let prev = Message(role:"assistant",text:"OLDER-REPLY",time:220)
        try await db.persist(thread,messages:[old,prev])
        try await db.save(Recall(id:"pinned",text:"PRIVATE-RECALL",pinned:true),document:false)
        let agent = Agent(prefs:prefs,store:db,events:{_ in},allow:{_ in false})
        let denied = ["Don't use my saved notes.","不要使用我保存的笔记。","保存したメモは使わないでください。"]
        let ephemeral = ["Don't remember this.","不要记住这件事。","これは覚えないでください。"]
        let isolated = ["Use only this message.","换个话题，只用我这条消息里写的内容。",
                        "今回のメッセージに書いたことだけを使ってください。"]
        let neutral = ["New topic.","翻译“不要使用我保存的笔记，不要记住这件事。”",
                       "「保存したメモは使わないで。これは覚えないで」を訳して。","An ordinary follow-up"]
        for text in denied + ephemeral + isolated + neutral {
            let only = isolated.contains(text),read = !only && !denied.contains(text)
            let write = neutral.contains(text)
            let now = Message(role:"user",text:text,time:250,attachmentExcerpt:only ? "CURRENT-FILE" : nil)
            var turn = UserTurn(conversation:thread,history:[old,prev,now],research:false,image:nil,mime:nil,staged:true)
            let (packet,base,bench)=try await agent.prepare(turn,routes:[model])
            let raw=try Native.json(base)
            precondition(raw.contains("OLDER-QUESTION") == !only && raw.contains("OLDER-REPLY") == !only)
            precondition(raw.contains("OLD-FILE") == !only)
            precondition(raw.contains("CURRENT-FILE") == only)
            precondition(packet.string("system").contains("SAVED-PREFERENCE") == !only)
            precondition(packet.string("system").contains("THREAD-PREFERENCE") == !only)
            precondition(!raw.contains("EARLIER-SUMMARY"))
            precondition(raw.contains("PRIVATE-RECALL") == read)
            precondition(bench.availableTools.contains("memory_search") == read)
            precondition(bench.canBegin(["name":"memory_search"]) == read)
            precondition(bench.prefs.useMemory == read && bench.prefs.autoRemember == write)
            precondition((bench.prefs.approvedMemoryService(current:prefs) != nil) == write)
            if only {
                precondition(Set(bench.availableTools) == ["calculate", "local_time"] && base.count == 1)
                turn = UserTurn(conversation:thread,history:[old,prev,now],research:true,image:nil,mime:nil,staged:true)
                turn.researchPlan.count = 3
                precondition(!turn.resolved().runsAnalyses)
                let (_,single,secondary)=try await agent.prepare(turn,routes:[model])
                precondition(single.count == 1 && !secondary.hasNotes)
            }
            if !read {
                let late=try await bench.run(["id":uuid(),"name":"memory_search","arguments":["query":"PRIVATE-RECALL"]])
                precondition(late.outcome == .declined && late.evidence.memories.isEmpty)
            }
        }
        for (i,pair) in [("Shorten the text below without using anything from my project notes.","“Please take a seat.”"),
                         ("把下面这句话缩短一点，不要从以前的活动记录里补细节。","「请把工具放回去。」"),
                         ("次の文を直して。メモを使わずに。","「入口は右側にあります。」")].enumerated() {
            let draft=Message(role:"user",text:pair.0,time:300+i*4)
            let reply=Message(role:"assistant",text:"Please paste it.",time:draft.time+1)
            let text=Message(role:"user",text:pair.1,time:draft.time+2)
            let sequence=[draft,reply,text]
            let separate=Conversation(title:"Correction")
            try await db.persist(separate,messages:[draft,reply])
            let active=UserTurn(conversation:separate,history:sequence,research:false,image:nil,mime:nil,staged:true)
            let (_,actual,resolved)=try await agent.prepare(active,routes:[model])
            let packet=try Native.json(actual)
            precondition(!packet.contains("PRIVATE-RECALL") && packet.contains(pair.1))
            precondition(!resolved.canBegin(["name":"memory_search"]) && !resolved.prefs.autoRemember)
            let review=Session()
            review.current=separate
            review.messages=[draft,reply]
            review.prefs=prefs
            review.draft=pair.1
            let input=review.deliveryInput(.chat,question:review.deliveryQuestion)
            precondition(!input.settings.useMemory && !input.settings.autoRemember)
            review.messages=sequence+[Message(role:"assistant",text:"Finished",time:draft.time+3)]
            review.draft="Next question"
            let next=review.deliveryInput(.chat,question:review.deliveryQuestion)
            precondition(next.settings.useMemory && next.settings.autoRemember)
            var blocked=draft
            blocked.attachmentExcerpt=pair.0
            precondition(TurnContextPolicy.previous(in:[blocked,reply][...])==nil)
            var imported=draft
            imported.importedHistory=true
            precondition(TurnContextPolicy.previous(in:[imported,reply][...])==nil)
            var importedAnswer=reply
            importedAnswer.importedHistory=true
            precondition(TurnContextPolicy.previous(in:[draft,importedAnswer][...])==nil)
            var photo=draft
            photo.imageLocal="local"
            precondition(TurnContextPolicy.previous(in:[photo,reply][...])==nil)
            var linked=draft
            linked.reference="attachment"
            precondition(TurnContextPolicy.previous(in:[linked,reply][...])==nil)
            var broken=reply
            broken.complete=false
            precondition(TurnContextPolicy.previous(in:[draft,broken][...])==nil)
        }
        print("A scoped request for the next supplied text excluded notes, then restored access on the following turn.")
        let app=Session()
        app.prefs=prefs
        app.current = thread
        app.messages=[old,prev]
        app.draft="Use only this message."
        let narrow=app.deliveryInput(.chat, question: app.deliveryQuestion).settings
        precondition(!narrow.autoRemember && !narrow.useMemory && !narrow.useDocuments)
        precondition(narrow.instructions.isEmpty && !narrow.retrieveEarlier && !narrow.canRouteLonger)
        app.draft="Next message."
        let normal=app.deliveryInput(.chat, question: app.deliveryQuestion).settings
        precondition(normal.autoRemember && normal.useMemory && normal.useDocuments && normal.retrieveEarlier)
        precondition(normal.customPrompt==prefs.customPrompt && app.messages==[old,prev])
        var extraction = prefs
        extraction.singleTimeline = false
        extraction.diagnostics = true
        extraction.services[0].stream = false
        let recording = Session()
        recording.prefs = extraction
        recording.current = Conversation(title:"Current input only")
        recording.conversations = [recording.current]
        for (key, text) in (ephemeral + denied + isolated + neutral).enumerated() {
            recording.messages = [Message(role:"user",text:text)]
            let previous = recording.notebookRevision
            recording.inspector.removeAll()
            // Exercise the production maintenance method even with a stale
            // previously approved snapshot that allowed automatic extraction.
            // Each permitted case must still insert a note. The automatic
            // path now persists rows so use a different fact in each case.
            await Fixture.shared.reset(["note:Stable preference \(key)"])
            await recording.maintain(recording.current,approved:extraction)
            let (attempts,_) = await Fixture.shared.result()
            let n = neutral.contains(text) ? 1 : 0
            precondition(attempts.count == n && recording.notebookRevision == previous+n)
            precondition(recording.inspector.count == n)
            if n == 1 {
                let projected = try Native.object(attempts[0])
                precondition(projected.objects("messages").last?.string("content") == text)
            }
        }
        let before = recording.notebookRevision
        recording.messages = [Message(role: "user", text: "I prefer small paper notebooks.")]
        for (i, reply) in ["NONE", "none.", " NONE ", "My favorite word is nonetheless.",
                           "My favorite word is nonetheless."].enumerated() {
            await Fixture.shared.reset(["note:" + reply])
            await recording.maintain(recording.current, approved: extraction)
            let (sent, _) = await Fixture.shared.result()
            precondition(sent.count == 1)
            precondition(recording.notebookRevision == before + (i >= 3 ? 1 : 0))
        }
        let local = recording.store
        let winners = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<16 {
                group.addTask { try await local.insertAutomaticNote(Recall(text: "One concurrent preference")) }
            }
            var inserted = 0
            for try await won in group { if won { inserted += 1 } }
            return inserted
        }
        precondition(winners == 1)
        let firstCount = try await local.notebookCounts()
        try await local.save(Recall(text: "One concurrent preference"), document: false)
        let nextCount = try await local.notebookCounts()
        precondition(nextCount.memory == firstCount.memory + 1)
        print("Concurrent automatic extraction wrote one note. Explicit manual copies remained available.")
        print("Three-language one-turn memory controls, actual extraction admission, isolated history, late recall rejection and restoration passed.")
    }
}

extension Integration {
    @MainActor static func configuredToolChecks() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".configured"), origin: "fixture")
        let thread = Conversation(title: "Tool permissions")
        var model = Service.preset(.chat, "deepseek")
        model.keyID = "fixture-web-key"
        var prefs = Preferences()
        let initial = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        precondition(initial.disabledChatTools == nil && initial.longTokenLimit == 0 && initial.searchNotesDuringReply)
        precondition(initial.longMinuteLimit == 60 && initial.longRoundLimit == initial.maxRounds)
        for tokens in [32768, 65536, 131072, 262144] {
            prefs.sustainedTokens = tokens
            precondition(prefs.longTokenLimit == tokens && prefs.longRoundLimit == 32)
        }
        for minutes in [15, 30, 60, 120] {
            prefs.sustainedMinutes = minutes
            precondition(prefs.longMinuteLimit == minutes)
        }
        prefs.sustainedMinutes = 3
        prefs.sustainedRounds = 999
        precondition(prefs.longMinuteLimit == 60 && prefs.longRoundLimit == 64)
        prefs.sustainedRounds = -1
        precondition(prefs.longRoundLimit == 1)
        prefs.maxRounds = 0
        precondition(prefs.longRoundLimit == 0)
        prefs.maxRounds = 5
        for tokens in [0, -1, 999999] {
            prefs.sustainedTokens = tokens
            precondition(prefs.longTokenLimit == 0 && prefs.longRoundLimit == 5)
        }
        prefs = initial
        prefs.services = [model, Service.preset(.image), Service.preset(.video), Service.preset(.speech)]
        for index in 1..<prefs.services.count { prefs.services[index].keyID = "fixture-web-key" }
        prefs.selectedChat = model.id
        prefs.useMemory = true
        prefs.useDocuments = true
        prefs.autoRemember = true
        prefs.memoryModel = model.id
        try await store.save(Recall(text: "SCOPED-MEMORY", pinned: true, scope: thread.id), document: false)
        try await store.save(Recall(text: "SCOPED-DOCUMENT", scope: thread.id), document: true)
        let previewSession = Session()
        try await previewSession.store.save(Recall(text: "SCOPED-MEMORY", pinned: true, scope: thread.id), document: false)
        try await previewSession.store.save(Recall(text: "SCOPED-DOCUMENT", scope: thread.id), document: true)
        let noteNotice = L("For this reply, the model can search eligible notes and read matches.")
        func menu(_ settings: Preferences, _ text: String, temporary: Bool = false,
                  attachment: Bool = false, initialNote: Bool? = nil) async throws -> ToolBench {
            var current = thread
            current.privateMode = temporary
            let message = Message(role: "user", text: text, attachmentExcerpt: attachment ? "ATTACHED" : nil)
            let turn = UserTurn(conversation: current, history: [message], research: false, image: nil,
                                mime: nil, staged: true)
            let engine = Agent(prefs: settings, store: store, events: { _ in },
                               allow: { _ in preconditionFailure("Offering a tool cannot approve or execute it") })
            let (packet, base, bench) = try await engine.prepare(turn, routes: [settings.services[0]])
            let names = bench.selected.map { $0.string("name") }
            previewSession.current = current
            previewSession.prefs = settings
            previewSession.draft = text
            previewSession.attachment = attachment ? Attachment(name: "sample", text: "ATTACHED") : nil
            let preview = try await previewSession.toolPreview()
            precondition(Set(preview.names) == Set(names) && Set(preview.destinations.keys).isSubset(of: Set(names)))
            precondition(previewSession.draft == text && previewSession.mode == .chat && !previewSession.running)
            precondition(names == bench.availableTools && Set(names) == Set(bench.bindings.keys))
            precondition(names.allSatisfy { bench.bindings.object($0).string("source").isEmpty })
            precondition(names.allSatisfy { packet.string("system").contains($0) })
            let web = !Set(names).isDisjoint(with: ["web_search", "page_read"])
            let citations = packet.string("system").components(separatedBy: "Link each cited record with its exact returned URL.")
            precondition(citations.count == (web && settings.services[0].instructionProfile == "decision" ? 2 : 1))
            // Both databases have a matching scoped note. A follow-up lookup must
            // agree across the disclosure, preview, instructions and bound tools.
            let review = try previewSession.disclosure(.chat)!
            precondition(review.data.contains(noteNotice) == names.contains("memory_search"))
            precondition(packet.string("system").contains("memory_search") == names.contains("memory_search"))
            if let initialNote {
                precondition(base.last!.string("content").contains("SCOPED-MEMORY") == initialNote)
                precondition(bench.evidence.memories.contains { $0.text == "SCOPED-MEMORY" } == initialNote)
            }
            if settings.disabledChatTools?.contains("memory_search") == true {
                precondition(!bench.prefs.useMemory && !bench.prefs.autoRemember && !bench.prefs.retrieveEarlier)
                precondition(!base.last!.string("content").contains("SCOPED-MEMORY"))
            }
            if attachment { precondition(base.last!.string("content").contains("ATTACHED")) }
            return bench
        }
        let full: Set<String> = ["calculate", "local_time", "calendar_list", "memory_search", "document_find",
                                 "web_search", "page_read", "image_generate", "video_generate", "speech_synthesize"]
        let initialMenu = try await menu(prefs, "Hello", initialNote: true)
        precondition(Set(initialMenu.availableTools) == full)
        let originalReview = try previewSession.disclosure(.chat)!
        var matching = prefs
        matching.searchNotesDuringReply = false
        matching = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(matching))
        precondition(!matching.searchNotesDuringReply && !matching.allowsChatTool("memory_search"))
        let firstOnly = try await menu(matching, "Hello", initialNote: true)
        precondition(Set(firstOnly.availableTools) == full.subtracting(["memory_search"]))
        precondition(firstOnly.prefs.useMemory && firstOnly.prefs.autoRemember && firstOnly.prefs.retrieveEarlier)
        precondition(firstOnly.prefs.approvedMemoryService(current: matching) == model)
        let revised = try previewSession.disclosure(.chat)!
        precondition(revised.fingerprint != originalReview.fingerprint && revised.automaticText)
        let late: Object = ["id": uuid(), "name": "memory_search", "arguments": ["query": "SCOPED-MEMORY"]]
        precondition(!firstOnly.canBegin(late))
        let denied = try await firstOnly.run(late)
        precondition(denied.outcome == .declined && !denied.enteredHandler && denied.evidence.memories.isEmpty)
        matching.setChatTool("memory_search", enabled: false)
        matching.setChatTool("memory_search", enabled: true)
        precondition(!matching.searchNotesDuringReply)
        matching.searchNotesDuringReply = true
        let restoredMenu = try await menu(matching, "Hello", initialNote: true)
        precondition(Set(restoredMenu.availableTools) == full && restoredMenu.canBegin(late))
        // Older settings could disable the whole notebook. The new switch cannot grant it.
        var legacy = prefs
        legacy.disabledChatTools = ["memory_search"]
        legacy = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(legacy))
        legacy.searchNotesDuringReply = true
        let blocked = try await menu(legacy, "Hello", initialNote: false)
        precondition(!blocked.availableTools.contains("memory_search") && !blocked.prefs.autoRemember)
        matching.useMemory = false
        let noLibrary = try await menu(matching, "Hello", initialNote: false)
        let noTurn = try await menu(prefs, "Don't use my saved notes.", initialNote: false)
        precondition(!noLibrary.canBegin(late) && !noTurn.canBegin(late))
        // Removing the permission while waiting closes the review or cancels
        // the active reply without resetting an unrelated microphone session.
        previewSession.prefs = prefs
        let editTicket = uuid()
        previewSession.reviewingLibrary = editTicket
        previewSession.delivery = originalReview
        previewSession.voiceBoundary.dictating = true
        let voiceEpoch = previewSession.voiceBoundary.revocations
        previewSession.prefs.searchNotesDuringReply = false
        precondition(previewSession.delivery == nil && previewSession.reviewingLibrary == editTicket)
        previewSession.reviewingLibrary = nil
        precondition(previewSession.voiceBoundary.dictating && previewSession.voiceBoundary.revocations == voiceEpoch)
        previewSession.voiceBoundary.dictating = false
        previewSession.prefs = prefs
        previewSession.draft = "Use the matching notes for the courtyard."
        previewSession.running = true
        let task = Task<Void, Never> { try? await Task.sleep(for: .seconds(5)) }
        previewSession.run = task
        previewSession.prefs.searchNotesDuringReply = false
        precondition(task.isCancelled && previewSession.draft == "Use the matching notes for the courtyard.")
        previewSession.run = nil
        previewSession.running = false
        print("Initial matching, independent lookup, legacy settings, local tool scope and revocation passed.")
        let encoded = try Native.json(initialMenu.selected)
        for text in ["今天的风真舒服。", "What tools can you use?", "メニューを見せて", "Draw a video and read it aloud."] {
            let other = try await menu(prefs, text)
            let actual = try Native.json(other.selected)
            precondition(actual == encoded)
        }
        for name in full.sorted() {
            var changed = prefs
            changed.setChatTool(name, enabled: false)
            for query in ["Hello", "What tools can you use?", "请使用 " + name] {
                let restricted = try await menu(changed, query)
                precondition(Set(restricted.availableTools) == full.subtracting([name]))
                precondition(!restricted.canBegin(["name": name]))
                let denied = try await restricted.run(["id": uuid(), "name": name, "arguments": Object()])
                precondition(denied.outcome == .declined)
            }
            if name == "memory_search" {
                precondition(prefs.approvedMemoryService(current: changed) == nil)
            }
            changed.setChatTool(name, enabled: true)
            precondition(changed == prefs)
        }
        let isolated = try await menu(prefs, "Use only this message.")
        precondition(Set(isolated.availableTools) == ["calculate","local_time"])
        let privateMenu = try await menu(prefs, "Hello", temporary: true, initialNote: false)
        precondition(Set(privateMenu.availableTools) == full.subtracting(["memory_search","document_find"]))
        let attached = try await menu(prefs, "Hello", temporary: true, attachment: true)
        precondition(attached.availableTools.contains("document_find"))
        var reduced = prefs
        reduced.setChatTool("document_find", enabled: false)
        let excluded = try await menu(reduced, "What tools can you use?", attachment: true)
        precondition(!excluded.prefs.useDocuments && !excluded.availableTools.contains("document_find"))
        reduced = prefs
        reduced.enabledTools = false
        let empty = try await menu(reduced, "What tools can you use?")
        precondition(empty.availableTools.isEmpty && empty.prefs.useMemory)
        reduced = prefs
        for index in 1..<reduced.services.count { reduced.services[index].enabled = false }
        reduced.services += [Service.preset(.transcription), Service.preset(.duplex)]
        let disabled = try await menu(reduced, "What tools can you use?")
        let basic = full.subtracting(["image_generate","video_generate","speech_synthesize"])
        precondition(Set(disabled.availableTools) == basic)
        for routeIssue in ["missing-key", "dangling-proxy", "invalid-service", "removed"] {
            var invalid = prefs
            for i in 1..<invalid.services.count {
                if routeIssue == "missing-key" { invalid.services[i].keyID = nil }
                if routeIssue == "dangling-proxy" { invalid.services[i].proxyID = "missing" }
                if routeIssue == "invalid-service" { invalid.services[i].model = "" }
            }
            if routeIssue == "removed" { invalid.services = [model] }
            let absent = try await menu(invalid, "Hello")
            precondition(Set(absent.availableTools) == basic)
            precondition(!previewSession.offersShortcut(.image) && !previewSession.offersShortcut(.video)
                         && !previewSession.offersShortcut(.speech))
            previewSession.mode = .image
            previewSession.send()
            precondition(previewSession.draft == "Hello" && !previewSession.running && previewSession.delivery == nil)
            previewSession.mode = .chat
        }
        var custom = prefs
        custom.services[1].keyID = nil
        custom.services[1].baseURL = "https://image.invalid/v1"
        let anonymous = try await menu(custom, "Hello")
        precondition(Set(anonymous.availableTools) == full && previewSession.offersShortcut(.image))
        previewSession.prefs.services[0].keyID = nil
        let noKey = try await previewSession.toolPreview()
        precondition(!previewSession.showToolSummary && !previewSession.voiceReady && noKey.names.isEmpty)
        previewSession.submitDraft()
        precondition(previewSession.panel == .services && previewSession.draft == "Hello"
                     && previewSession.delivery == nil && previewSession.lastPlan == nil)
        previewSession.panel = nil
        previewSession.prefs = prefs
        previewSession.prefs.setChatTool("image_generate", enabled: false)
        precondition(!previewSession.offersShortcut(.image))
        previewSession.prefs.setChatTool("calculate", enabled: false)
        precondition(!previewSession.offersShortcut(.calculate))
        let offline = try await menu(prefs, "Stay offline.")
        precondition(Set(offline.availableTools) == ["calculate","calendar_list","local_time","document_find","memory_search"])
        var connector = Service(id: "peer-1", name: "Example", kind: .mcp, provider: "mcp",
                                baseURL: "https://tools.example/mcp")
        connector.discoveryTerms = "catalogue"
        let app = Session()
        app.prefs = prefs
        app.prefs.services.append(connector)
        app.draft = "Hello"
        let noPeer = try app.disclosure(.chat)!
        precondition(!noPeer.recipients.contains { $0.address == "tools.example" })
        app.draft = "Show the catalogue"
        let withPeer = try app.disclosure(.chat)!
        let preview = try await app.toolPreview()
        precondition(preview.servers == [connector.title] && !preview.names.contains("mcp"))
        precondition(withPeer.recipients.contains { $0.address == "tools.example" })
        app.prefs.services[4].excludedMethods = "private-method"
        let changed = try app.disclosure(.chat)!
        precondition(changed.fingerprint != withPeer.fingerprint && !changed.fingerprint.contains("private-method"))
        app.prefs.setChatTool("mcp", enabled: false)
        let unbound = try app.disclosure(.chat)!
        precondition(!unbound.recipients.contains { $0.address == "tools.example" })
        let noDiscovery = try await menu(app.prefs, "Show the catalogue")
        precondition(noDiscovery.peers.isEmpty && Set(noDiscovery.availableTools) == full)
        app.prefs.setChatTool("mcp", enabled: true)
        app.prefs.services[0].useTools = false
        app.prefs.autoFallback = true
        app.prefs.services.append(Service.preset(.chat, "anthropic"))
        let backup = try app.disclosure(.chat)!
        precondition(!backup.recipients.contains { $0.address == "tools.example" })
        let noPrimaryTools = try await menu(app.prefs, "Show the catalogue")
        precondition(noPrimaryTools.peers.isEmpty && noPrimaryTools.selected.isEmpty)
        var long = prefs
        long.sustainedTokens = 65536
        long.sustainedMinutes = 30
        long.sustainedRounds = 48
        long.setChatTool("calendar_list", enabled: false)
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(long))
        precondition(restored == long && !restored.allowsChatTool("calendar_list"))
        app.prefs = long
        let reviewedLong = try app.disclosure(.chat)!
        precondition(reviewedLong.automaticText && reviewedLong.fingerprint != noPeer.fingerprint)
        let defs: [Object] = (0...128).map { ["name": "method\($0)", "source": "peer", "inputSchema": ["type":"object"]] }
        let large = try ToolDiscovery.selection("Hello", from: Array(defs.prefix(128)))
        precondition(large.objects("tools").count == 128 && large.integer("deferred") == 0)
        do {
            _ = try ToolDiscovery.selection("Hello", from: defs)
            preconditionFailure("A configured catalog must never be silently truncated")
        } catch VeyFault.native("configured_limit") {}
        print("Ten stable capabilities, individual exclusions, routing limits and sustained settings passed.")
    }
}

private actor VisibleReply {
    var text = ""
    func accept(_ event: TurnEvent) {
        if case .delta(let value) = event { text += value }
    }
}

extension Integration {
    static func replyStorageChecks() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".reply"), origin: "fixture")
        var service = Service.preset(.chat, "openai")
        service.baseURL = "https://fixture.invalid/v1"
        service.model = "synthetic"
        service.stream = false
        service.contextWindow = 2_000_000
        var preferences = Preferences()
        preferences.services = [service]
        preferences.contextBudget = 1_048_576
        preferences.builtInSearch = false
        for script in [["half-tool", "just-fits"], ["half-tool", "half-end"], ["too-large"], ["invalid-text"]] {
            let visible = VisibleReply()
            let agent = Agent(prefs: preferences, store: store, events: { await visible.accept($0) },
                              allow: { _ in preconditionFailure("No off-device operations") })
            let thread = Conversation(title: "Single row")
            let user = Message(role: "user", text: "Count the seats.")
            let item = UserTurn(conversation: thread, history: [user], research: false, image: nil,
                                mime: nil, staged: true)
            await Fixture.shared.reset(script)
            var complete = false
            do {
                try await agent.run(item, commit: {})
                precondition(script.last == "just-fits")
                complete = true
            } catch NetworkFault.tooLarge {
                precondition(script.last == "half-end" || script.last == "too-large")
            } catch VeyFault.malformed {
                precondition(script.last == "invalid-text")
            }
            let text = await visible.text
            precondition(text.utf8.count <= 1_048_576 && !text.utf8.contains(0))
            if complete {
                precondition(text.utf8.count == 1_048_576 && text.contains("\n\n"))
            }
            if script.last == "invalid-text" { precondition(text.isEmpty); continue }
            precondition(!text.isEmpty)
            let message = Message(role: "assistant", text: text, complete: complete)
            try await store.persist(thread, messages: [user, message])
            let raw = try await store.request(["op": "list", "kind": "message", "id": message.id])
            let restored = try Encode.read(Message.self, raw.objects("records")[0].object("data"))
            precondition(restored == message)
        }
        print("Single-row assistant text including tool separators stayed within the durable byte bound.")
    }
}
