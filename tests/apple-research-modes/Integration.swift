// SPDX-License-Identifier: MIT
import Foundation

// An isolated host for the real Apple planner, approval, fan-out and synthesis.
enum Vault {
    static func read(_ id: String) throws -> String {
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
    func reset(_ replies: [String]) {
        self.replies = replies
        calls = []
        usage = 0
    }
    func countUsage(_ event: TurnEvent) {
        if case .usage = event { usage += 1 }
    }
    func result() -> ([Data], Int) { (calls, usage) }
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse { fatalError("No streaming or networking in this fixture") }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await shared.reply(request, route: route)
    }
    func reply(_ request: URLRequest, route: ServiceRoute) throws -> Data {
        guard let data = request.httpBody, route.apiKey.isEmpty, request.value(forHTTPHeaderField: "Authorization") == nil,
            !replies.isEmpty else { fatalError("Unexpected retry or credential") }
        calls.append(data)
        let value = replies.removeFirst()
        if value == "context" { throw NetworkFault.contextLimit }
        if value == "rate" { throw NetworkFault.http(429) }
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
            if value == "partial" { part["content"] = "DO-NOT-MERGE" }
            if value == "denied" { part["refusal"] = "declined" }
            let reason = ["partial","denied"].contains(value) ? "length" : value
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
        app.approve(approved, remember: true)
        precondition(app.lastPlan == nil && app.prefs.approvals.isEmpty)
        app.researchPlan.count = 2
        app.researchPlan.worker = .standard
        let standard = try app.disclosure(.research)!
        precondition(standard.fingerprint != approved.fingerprint)
        app.approve(approved, remember: true)
        precondition(app.lastPlan == nil)
        app.researchPlan.worker = .extended
        app.researchPlan.angles[0] = "Secret custom question"
        let customized = try app.disclosure(.research)!
        precondition(!customized.fingerprint.contains("Secret custom question"))
        app.researchPlan.angles[0] = "Edited question"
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

    static func main() async throws {
        try await stagedContextChecks()
        try await capacityEdges()
        try await contextChecks()
        try confirmations()
        try await webRouting()
        try await pendingWebApproval()
        try await researchWebScope()
        try await libraryChecks()
        try await followUp()
        try await reviewLifecycle()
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
