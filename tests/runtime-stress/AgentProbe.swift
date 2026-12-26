// SPDX-License-Identifier: MIT
import Foundation

// Sole upstream routes are synthetic in-memory returns. No network path is enabled.
enum Vault {
    static func read(_ id: String) throws -> String {
        precondition(id == "fixture-sustained")
        return "offline-sustained"
    }
}
extension ChatTransport {
    typealias Connectors = Fixture
    typealias Wire = Fixture
}

actor Buffer {
    var text = ""
    var calls = 0
    func record(_ event: TurnEvent) {
        if case .delta(let s) = event { text += s }
        if case .notice(let n) = event, n == L("Running tool") + " · calculate" { calls += 1 }
    }
}

actor Fixture {
    static let shared = Fixture()
    private var profile = ""
    private var index = 0
    private var size = 0
    private var alternate = 0
    private var wireBytes = 0
    private var rows = 0
    private var bundle = 0
    private var latestName = ""
    func reset(_ label: String, first: Int = 0, last: Int = 0) {
        profile = label; index = 0; size = first; alternate = last; wireBytes = 0; rows = 0; bundle = 0;
        latestName = ""
    }
    func snapshot() -> (Int, Int, Int, Int, Int, String) { (index, size, wireBytes, rows, bundle, latestName) }
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse
    {
        let bytes = try await shared.packet(request, route: route)
        let count = bytes.count > 8192 ? 8192 : 7
        for k in stride(from: 0, to: bytes.count, by: count) {
            try Task.checkCancellation()
            try await receive(bytes.subdata(in: k..<min(k + count, bytes.count)))
        }
        return HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await shared.packet(request, route: route)
    }
    func packet(_ request: URLRequest, route: ServiceRoute) async throws -> Data {
        guard let input = request.httpBody else { fatalError("Missing wire input") }
        let i = index; index += 1
        wireBytes += input.count
        if route.apiKey == "offline-sustained" {
            return try await LongFixture.shared.respond(request, route: route)
        }
        try await route.beforeResume?()
        precondition(route.apiKey.isEmpty && route.baseURL == "https://fixture.invalid/v1")
        if profile == "noPause" || profile == "withPause" {
            if profile == "withPause" { try await Task.sleep(for: .milliseconds(22)) }
            return Data(
                #"{"choices":[{"message":{"role":"assistant","content":"confirmed"},"finish_reason":"stop"}],"usage":{"prompt_tokens":41,"completion_tokens":2}}"#
                    .utf8)
        }
        let req = try Native.object(input)
        let messages = req.objects("messages")
        rows = messages.count
        bundle = req.objects("tools").count
        let stream = req.flag("stream")
        let tools =
            (profile == "multi" || profile == "utf8multi" || profile == "boundary" || profile == "exact"
                || profile == "loop") && i == 0
        if i == 1 && profile != "single" {
            precondition(messages.last?.string("role") == "tool" && messages.last?.string("content") == "42")
        }
        latestName = messages.last?.string("role") ?? ""
        let n = i == 0 ? size : alternate
        var text = String(repeating: "x", count: n)
        if profile == "escaped" { text = String(repeating: "\n", count: n - 1) + "A" }
        if profile == "quote" { text = String(repeating: "DA", count: 1) + String(repeating: "\"", count: n - 2) }
        if profile == "utf8multi" { text = String(repeating: "🪁", count: n / 4) }
        if profile == "binary" { text = "NUL\u{0000}marker" }
        let choice = tools ? "tool_calls" : "stop"
        var call: Object = [
            "type": "function", "id": "call-" + String(i),
            "function": ["name": "calculate", "arguments": #"{"expression":"21*2"}"#],
        ]
        let usage = ["prompt_tokens": 51, "completion_tokens": min(16383, max(2, n / 5))]
        if stream {
            call["index"] = 0
            var frames = Data()
            func frame(_ payload: Object) throws {
                frames.append(Data("data: ".utf8));
                frames.append(try JSONSerialization.data(withJSONObject: payload));
                frames.append(Data("\r\n\r\n".utf8))
            }
            let data = Data(text.utf8)
            for j in stride(from: 0, to: data.count, by: 4096) {
                let part = String(decoding: data[j..<min(data.count, j + 4096)], as: UTF8.self)
                let d: Object = ["index": 0, "delta": ["content": part]]
                try frame(["choices": [d]])
            }
            let delta: Object = tools ? ["tool_calls": [call]] : [:]
            let finish: Object = ["index": 0, "delta": delta, "finish_reason": choice]
            try frame(["choices": [finish], "usage": usage])
            frames.append(Data("data: [DONE]\n\n".utf8))
            return frames
        }
        var assistant: Object = ["content": text, "role": "assistant"]
        if tools { assistant["tool_calls"] = [call] }
        let chunk: Object = ["index": 0, "message": assistant, "finish_reason": choice]
        return try JSONSerialization.data(withJSONObject: ["choices": [chunk], "usage": usage] as Object)
    }
}

@main struct CoreStudy {
    static func main() async throws {
        let args = CommandLine.arguments
        let path = args[1], mode = args[2], loops = Int(args[3])!
        precondition(path.hasSuffix(".sqlite") && !FileManager.default.fileExists(atPath: path))
        let db = LocalStore(at: URL(fileURLWithPath: path), origin: "fixture")
        beginSampler()
        Probe.report("boot", round: 0)
        switch mode {
        case "limits":
            for round in 1...loops {
                for stream in [false, true] {
                    for row in [
                        ("single", 1126400, 0), ("multi", 563200, 563200), ("boundary", 524288, 524288),
                        ("exact", 524287, 524287), ("escaped", 1048500, 0), ("quote", 1048576, 0),
                        ("utf8multi", 565988, 565988), ("binary", 10, 0), ("loop", 1200, 637),
                    ] {
                        try await output(db, row.0, first: row.1, second: row.2, stream: stream, round: round)
                    }
                }
            }
        case "sustained":
            for round in 1...loops {
                for kind in ["combinedCeilings", "resume", "sse", "plain", "many", "responder", "oversize"] {
                    try await sustained(db, kind: kind, round: round)
                }
            }
        case "history", "readOnly", "withPause", "noPause", "readPaced":
            try await history(db, loops: loops, rows: Int(args[4])!, width: Int(args[5])!, budget: Int(args[6])!)
        case "grow":
            try await grow(db, loops: loops)
        default: fatalError("Bad mode")
        }
        Probe.report("stop", round: loops)
        try? await Task.sleep(for: .milliseconds(200))
        Probe.report("settled", round: loops)
        drainPressure(); Probe.report("drained", round: loops)
        try? await Task.sleep(for: .milliseconds(500))
        Probe.report("end", round: loops)
        endSampler()
    }
    static func profile(stream: Bool, budget: Int) -> Preferences {
        var service = Service.preset(.chat, "openai")
        service.id = "synthetic"
        service.provider = "openai"; service.model = "local"
        service.baseURL = "https://fixture.invalid/v1"
        service.stream = stream
        service.contextWindow = 2_000_000
        var p = Preferences()
        p.contextBudget = budget; p.useMemory = false; p.useDocuments = false; p.builtInSearch = false
        p.services = [service]; p.selectedChat = service.id; p.autoFallback = false; p.depth = 3
        return p
    }
    static func label(_ error: Error) -> String {
        if let v = error as? VeyFault { return String(describing: v) }
        if let v = error as? NetworkFault { return String(describing: v) }
        if error is CancellationError { return "cancelled" }
        return String(describing: type(of: error))
    }
    static func output(_ store: LocalStore, _ mode: String, first: Int, second: Int, stream: Bool, round: Int)
        async throws
    {
        let settings = profile(stream: stream, budget: 1048576)
        let conversation = Conversation(title: "Synthetic cap")
        let item = UserTurn(
            conversation: conversation, history: [Message(role: "user", text: "How many seats?")],
            research: false, image: nil, mime: nil, staged: true)
        let buffer = Buffer()
        let agent = Agent(
            prefs: settings, store: store, events: { await buffer.record($0) },
            allow: { _ in fatalError("Unexpected operation") })
        await Fixture.shared.reset(mode, first: first, last: second)
        let t = Probe.t()
        var runStatus = "ok", storedStatus = "ok"
        do { try await agent.run(item, commit: {}) } catch { runStatus = label(error) }
        let elapsed = Probe.t() - t
        let text = await buffer.text
        let reply = Message(role: "assistant", text: text, complete: runStatus == "ok")
        if !text.isEmpty {
            do { try await store.persist(conversation, messages: [reply]) } catch { storedStatus = label(error) }
        } else {
            storedStatus = "no-text"
        }
        let r = await Fixture.shared.snapshot()
        Probe.report(
            mode, round: round, elapsed,
            details: [
                "run": runStatus, "stored": storedStatus, "visible": text.utf8.count,
                "requests": r.0, "stream": stream, "counts": await buffer.calls, "wire": r.2, "tools": r.4,
            ])
    }
    static func sustained(_ store: LocalStore, kind: String, round: Int) async throws {
        let f = LongFixture.shared
        let provider =
            kind == "many" || kind == "plain"
            ? "deepseek" : (kind == "responder" ? "openai-responses" : "anthropic")
        var service = Service.preset(.chat, provider)
        service.keyID = "fixture-sustained"; service.stream = kind == "sse" || kind == "responder"
        var prefs = Preferences()
        prefs.services = [service]; prefs.selectedChat = service.id; prefs.sustainedMinutes = 60;
        prefs.sustainedRounds = 22; prefs.sustainedTokens = 65536; prefs.incremental = true
        if kind == "combinedCeilings" {
            prefs.contextBudget = 131072; prefs.sustainedMinutes = 120; prefs.sustainedRounds = 64;
            prefs.sustainedTokens = 262144
        }
        if kind == "responder" { prefs.contextBudget = 65536 }
        if kind == "oversize" { prefs.contextBudget = 4096 }
        if kind == "sse" { prefs.enabledTools = false }
        let item = UserTurn(
            conversation: Conversation(title: "Sustained"),
            history: [Message(role: "user", text: "Please check the total.")], research: false, image: nil,
            mime: nil, staged: true)
        let agent = Agent(
            prefs: prefs, store: store, events: { await f.record($0) },
            allow: { _ in fatalError("Unexpected operation") })
        await Fixture.shared.reset(kind)
        await f.reset(kind == "responder" ? "batch" : kind, batches: kind == "responder" ? [128] : [])
        let start = Probe.t()
        do { try await agent.run(item, commit: {}); precondition(kind != "oversize") } catch let fault as VeyFault {
            precondition(fault == .native("context_followup") && kind == "oversize")
        }
        let elapsed = Probe.t() - start
        switch kind {
        case "combinedCeilings":
            await f.check(
                73, text: "........\n\nFinished.", steps: 8, actual: Array(repeating: 3600, count: 72) + [2944],
                caps: (0...72).map { min(65536, 262144 - $0 * 3600) }, calculations: 128)
        case "resume":
            await f.check(
                4, text: "Part two.\n\nAnswer: 42.", steps: 2, actual: [100, 200, 50, 20],
                caps: [65536, 65436, 65236, 65186])
        case "sse": await f.check(2, text: "海辺。", steps: 1, actual: [300, 51], caps: [65536, 65236])
        case "plain": await f.check(1, text: "Complete.", actual: [25], caps: [65536])
        case "many":
            await f.check(
                13, text: "Complete.", actual: Array(repeating: 75, count: 12) + [25],
                caps: (0...12).map { 65536 - $0 * 75 })
        case "responder": await f.check(2, text: "Complete.", actual: [40, 40], calculations: 128)
        case "oversize": await f.check(1)
        default: fatalError()
        }
        let r = await Fixture.shared.snapshot()
        Probe.report(kind, round: round, elapsed, details: ["requests": r.0, "wire": r.2])
    }
    static func history(_ store: LocalStore, loops: Int, rows: Int, width: Int, budget: Int) async throws {
        let mode = CommandLine.arguments[2]
        let conversation = Conversation(title: "Synthetic history")
        let settings = profile(stream: false, budget: budget)
        let tail = String(repeating: "x", count: width)
        let query = Message(id: "q", role: "user", text: "What is the previous reference?", time: 1000 + rows)
        for start in stride(from: 0, to: rows, by: 100) {
            let page = (start..<min(start + 100, rows)).map {
                Message(
                    id: "m-\($0)", role: $0 % 2 == 0 ? "user" : "assistant", text: "🔎\($0) \(tail)", time: 1000 + $0
                )
            }
            try await store.persist(conversation, messages: page)
        }
        try await store.persist(conversation, messages: [query])
        Probe.report("seed", round: rows)
        if mode != "history" { try await Task.sleep(for: .milliseconds(100)) }
        Probe.report("afterSeed", round: rows)
        let turn = UserTurn(conversation: conversation, history: [query], research: false, image: nil, mime: nil)
        let agent = Agent(prefs: settings, store: store, events: { _ in }, allow: { _ in false })
        for i in 1...loops {
            let t = Probe.t()
            if ["history", "readOnly", "readPaced"].contains(mode) {
                let loaded = try await store.recent(
                    thread: conversation.id, endingAt: query.id, budget: budget, includeEarlier: false,
                    query: query.text)
                let r = loaded.rows.count
                precondition(loaded.rows.last == query)
                Probe.report("read", round: i, Probe.t() - t, details: ["rows": r, "truncated": loaded.truncated])
            }
            if mode == "readOnly" || mode == "readPaced" {
                if mode == "readPaced" { try await Task.sleep(for: .milliseconds(22)) }
                continue
            }
            await Fixture.shared.reset(mode, first: 20)
            let start = Probe.t()
            var status = "ok"
            do { try await agent.run(turn) } catch { status = label(error) }
            let params = await Fixture.shared.snapshot()
            Probe.report(
                "history", round: i, Probe.t() - start,
                details: ["run": status, "requests": params.0, "wire": params.2, "rows": params.3])
        }
    }
    static func grow(_ store: LocalStore, loops: Int) async throws {
        let settings = profile(stream: false, budget: 24576)
        let a = Conversation(title: "Alpha")
        let b = Conversation(title: "Beta")
        let num = String(repeating: "y", count: 512)
        for i in 1...loops {
            let t = Probe.t()
            let c = i.isMultiple(of: 2) ? a : b
            let user = Message(role: "user", text: "\(c.title) \(i) \(num)", time: 1000 + i * 2)
            try await store.persist(c, messages: [user])
            let item = UserTurn(conversation: c, history: [user], research: false, image: nil, mime: nil)
            let buffer = Buffer()
            await Fixture.shared.reset("grow", first: 768)
            let agent = Agent(
                prefs: settings, store: store, events: { await buffer.record($0) }, allow: { _ in false })
            try await agent.run(item)
            let answer = Message(role: "assistant", text: await buffer.text, time: user.time + 1)
            try await store.persist(c, messages: [answer])
            let rows = try await store.recent(
                thread: c.id, endingAt: answer.id, budget: 24576, includeEarlier: false, query: "")
            precondition(
                rows.rows.last == answer
                    && rows.rows.filter { $0.role == "user" }.allSatisfy { $0.text.hasPrefix(c.title + " ") })
            let f = await Fixture.shared.snapshot()
            Probe.report(
                "grow", round: i, Probe.t() - t,
                details: ["sent": f.3, "wire": f.2, "stored": rows.rows.count, "truncated": rows.truncated])
        }
    }
}
