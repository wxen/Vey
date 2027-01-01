// SPDX-License-Identifier: MIT
import Foundation

private final class Ledger: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []
    func add(_ text: String) { lock.withLock { entries.append(text) } }
    var snapshot: [String] { lock.withLock { entries } }
}

private actor Gate {
    private var waiter: CheckedContinuation<Void,Never>?
    func pause() async { await withCheckedContinuation { waiter = $0 } }
    func waitForPause() async throws {
        for _ in 0..<500 {
            if waiter != nil { return }
            try await Task.sleep(for:.milliseconds(5))
        }
        throw VeyFault.unavailable
    }
    func proceed() { waiter?.resume();waiter=nil }
}

private func check(_ ok: Bool, _ name: String) {
    if !ok { print("Transport check failed",name); exit(1) }
}

@main struct Checks {
    static func origin(_ port: String, id: String = "synthetic", key: String = "fixture-one") -> ServiceRoute {
        precondition(UInt16(port) != nil)
        return ServiceRoute(id: id, provider: "deepseek", model: "deepseek-flash",
                            baseURL: "http://127.0.0.1:" + port + "/v1", apiKey: key)
    }
    static func fetch(_ route: ServiceRoute, _ text: String, stream: Bool = true, reuse: Bool = true,
                      progress: (@Sendable () async -> Void)? = nil) async throws -> Answer {
        try await ChatTransport.receive(
            Exchange(), route: route, service: Service(), system: "synthetic",
            messages: [["role": "user", "content": text]], tools: [], effort: "none", stream: stream,
            reuseConnection: reuse, onHeaders: progress)
    }
    private static func waitingReads() {
        let start = ContinuousClock.Instant.now
        var gate = ReplyDataGate()
        check(gate.observe(pending: true, received: false, at: start) == nil, "ignore empty reads")
        check(gate.observe(pending: true, received: true, at: start) == .first, "first quiet read")
        for ms in 0..<8000 {
            let instant = start.advanced(by: .milliseconds(ms))
            check(gate.observe(pending: true, received: true, at: instant) == nil, "no early update")
        }
        let threshold = start.advanced(by: .seconds(8))
        check(gate.observe(pending: true, received: false, at: threshold) == nil, "no data on timer")
        check(gate.observe(pending: true, received: true, at: threshold) == .later, "additional read")
        check(gate.finished && gate.observe(pending: true, received: true, at: threshold.advanced(by: .seconds(60))) == nil,
              "only one additional update")
        for before in [false, true] {
            var interrupted = ReplyDataGate()
            if before { _ = interrupted.observe(pending: true, received: true, at: start) }
            check(interrupted.observe(pending: false, received: true, at: threshold) == nil,
                  "content or terminal event takes precedence")
            check(interrupted.finished && interrupted.observe(pending: true, received: true, at: threshold) == nil,
                  "retired hint cannot return")
        }
        print("Data milestones require an eligible later read and stop at visible content or a tool")
    }

    private static func timing(_ port: String) async throws {
        let route = origin(port)
        let log = Ledger()
        var result = ""
        let answer = try await ChatTransport.receive(
            Exchange(), route: route, service: Service(), system: "synthetic",
            messages: [["role":"user","content":"stages"]], tools: [], effort: "none", stream: true,
            reuseConnection: true, onHeaders: { log.add("headers") },
            onDataBeforeContent: { log.add($0 == .first ? "data" : "later") },
            onDelta: { log.add("delta"); result += $0 })
        let t = answer.timing
        let first = t.attempts[0]
        check(answer.done && answer.text == "visible" && result == "visible", "only public text delivered")
        check(log.snapshot == ["headers", "data", "delta"], "phase order")
        check(first.transaction?.reused == false && !first.pooled, "fresh connection")
        check(first.headers != nil && first.firstBody != nil && first.headers! <= first.firstBody!, "headers before body")
        check(t.firstEventMS != nil && t.firstTextMS != nil && t.firstToolMS == nil, "observable milestones")
        check(t.firstEventMS! >= WireTiming.ms(t.began, first.firstBody!), "heartbeat excluded")
        check(t.firstTextMS! > t.firstEventMS! && t.elapsedMS! >= t.firstTextMS!, "hidden event before public text")
        check(!t.details.contains("PRIVATE") && !t.details.contains("fixture") && !t.details.contains("127.0."), "no payload in diagnostics")
        print("SSE", t.details)
        let warm = try await fetch(route, "zero")
        check(warm.timing.attempts[0].pooled && warm.timing.attempts[0].transaction?.reused == true, "warm socket")
        check(warm.usage["cachedTokens"] as? Int == 0, "real zero")
        print("SSE", warm.timing.details)
        let counted = try await fetch(route, "tail")
        check(counted.usage["cachedTokens"] as? Int == 32, "trailing usage-only frame")
        let missing = try await fetch(route, "unknown")
        check(missing.usage["cachedTokens"] == nil, "missing metric")
        let secret = try await fetch(route, "secret", stream:false)
        check(secret.text == "secret" && secret.timing.firstEventMS == nil && secret.timing.firstTextMS != nil,
              "buffered completion has no SSE")
        let tools = try await fetch(route, "tool")
        check(tools.text.isEmpty && tools.calls.count == 1 && tools.timing.firstToolMS != nil && tools.timing.firstTextMS == nil,
              "tool-only completions never create a visible-text time")
        let buffered = try await fetch(route, "tool", stream: false)
        check(buffered.timing.firstToolMS != nil && buffered.timing.firstEventMS == nil && buffered.timing.firstTextMS == nil,
              "nonstreaming tool-only")
        let compatible = ServiceRoute(id: "sparse-openai", provider: "openai", model: "fixture",
                                      baseURL: route.baseURL, apiKey: "fixture-other")
        for source in [route,compatible] {
            let spaced = try await fetch(source, "first-printable")
            check(spaced.text == "  First line", "keep initial indentation")
            print("Sparse stream",source.provider,spaced.timing.details)
            check(spaced.timing.firstTextMS != nil, "visible text time")
        }
        for stream in [true, false] {
            for fixture in ["whitespace", "format-only"] {
                var timing: ChatTiming?
                var delta = ""
                do {
                    _ = try await ChatTransport.receive(
                        Exchange(), route: route, service: Service(), system: "synthetic",
                        messages: [["role":"user","content":fixture]], tools: [], effort: "none",
                        stream: stream, onTiming: { timing = $0 }, onDelta: { delta += $0 })
                    preconditionFailure("Blank content is not a completed answer")
                } catch VeyFault.native("no_text") {}
                check(delta.isEmpty && timing != nil && timing?.firstTextMS == nil, "blank delta is not visible text")
            }
            let text = "\u{200b}\u{2066}👩🏽‍💻\u{2069} e\u{301} 文字"
            let actual = try await fetch(route, "format-prefix", stream: stream)
            check(actual.text.utf8.elementsEqual(text.utf8) && actual.timing.firstTextMS != nil,
                  "format marks in visible text stay intact")
        }
        // Deterministic event ordering also covers a paused producer. The loopback
        // clock above can include scheduling and TCP coalescing on a loaded runner.
        var output = TextDeliveryBuffer()
        var early = TextDeliveryBuffer(displayPaced: true)
        let marks = "\u{200b}\u{200d}\u{fe0f}\u{2060}\u{2066}\u{2069}"
        check(early.take(marks,end:false,now:1.000) == nil, "wait through formatting")
        let joined = early.take("初",end:false,now:1.001)
        check(joined?.utf8.elementsEqual((marks + "初").utf8) == true, "retain formatting")
        var empty = Answer()
        empty.text = marks
        empty.done = true
        check(empty.emptyFailure == .native("no_text"), "invisible reply is empty")
        check((try? ChatTransport.completeText(empty)) == nil, "invisible reply cannot become a note")
        empty.calls = [["name":"calculate"]]
        check(empty.emptyFailure == nil, "a proposal can arrive without visible text")
        check(output.take("  ",end:false,now:1.000) == nil, "hold indentation")
        check(output.take("　",end:false,now:1.011) == nil, "hold ideographic space")
        check(output.take("最初",end:false,now:1.012) == "  　最初", "emit first visible immediately")
        check(output.take("に",end:false,now:1.013) == nil, "bounded frame updates")
        check(output.take("。",end:true,now:1.014) == "に。", "keep final text")
        check(output.take("",end:true,now:1.015) == nil, "no replay")
        check(output.take(String(repeating:"a",count:8192),end:false,now:1.016)?.utf8.count == 8192,
              "bounded pending bytes")
        print("Leading whitespace, first visible delta and bounded coalescing passed")
        var stopped = Answer()
        stopped.add(["done":true,"truncated":true,"finishReason":"length"])
        stopped.add(["usage":["inputTokens":64]])
        check(stopped.outputLimitReached && stopped.emptyFailure == .native("model_output_limit"), "explicit streamed cap")
        var other = Answer()
        other.add(["done":true,"truncated":true,"finishReason":"incomplete"])
        check(!other.outputLimitReached && other.emptyFailure == .native("no_text"), "incomplete is not necessarily capped")
        other.add(["refused":true])
        check(other.emptyFailure == .native("provider_refused"), "provider refusal wins")
        let unknown = ChatTiming()
        check(!unknown.details.contains(L("First text")) && !unknown.details.contains(L("New connection")), "absent samples")
    }
    // Exercise the same decoder and event aggregation as ordinary Messages requests.
    static func messageUsage() throws {
        let provider = "anthropic"
        let native: Object = ["input_tokens": 100, "cache_read_input_tokens": 1024,
                              "cache_creation_input_tokens": 12, "output_tokens": 8]
        let text: Object = ["type": "text", "text": "ok"]
        let tool: Object = ["type": "tool_use", "id": "a", "name": "calculate", "input": ["expression": "2+2"]]
        func buffered(_ usage: Object, call: Bool = false) throws -> ReportedUsage {
            let response: Object = ["type": "message", "role": "assistant", "content": [call ? tool : text],
                                    "stop_reason": call ? "tool_use" : "end_turn", "usage": usage]
            let decoded = try Native.provider(["op": "parse", "provider": provider, "data": response])
            check(decoded.flag("done") && decoded.objects("calls").count == (call ? 1 : 0), "Messages completion")
            return ReportedUsage(decoded.object("usage"), provider: provider)
        }
        func expected(_ value: ReportedUsage, _ label: String) {
            check(value.cached == 1024 && value.writes == 12 && value.ordinary == 100 &&
                  value.input == 1136 && value.output == 8, label)
        }
        let aliases: [Object] = [
            [:], ["cached_tokens": 1024, "prompt_tokens": 100], ["cached_tokens": 0],
            ["prompt_tokens": 1136, "prompt_tokens_details": ["cached_tokens": 0]],
            ["input_tokens_details": ["cached_tokens": 0]], ["prompt_cache_hit_tokens": 0],
        ]
        for (index, alias) in aliases.enumerated() {
            let mixed = native.merging(alias) { _, value in value }
            expected(try buffered(mixed), "Messages native counts, variant \(index)")
            expected(try buffered(mixed, call: true), "Messages tool counts, variant \(index)")
        }
        var cold = native
        cold["cache_read_input_tokens"] = 0
        cold["cache_creation_input_tokens"] = 1036
        cold["input_tokens_details"] = ["cached_tokens": 1024]
        let first = try buffered(cold, call: true)
        check(first.cached == 0 && first.writes == 1036 && first.input == 1136, "native zero wins")
        let missing = try buffered(["input_tokens": 100, "output_tokens": 8])
        check(missing.cached == nil && missing.writes == nil, "missing cache counts")
        let partial = try buffered(["input_tokens": 100, "cache_creation_input_tokens": 12])
        check(partial.cached == nil && partial.writes == 12 && partial.input == nil, "incomplete split")
        let alternate = try buffered(["input_tokens_details": ["cached_tokens": 10]])
        check(alternate.cached == 10 && alternate.input == nil, "alias-only report")
        let degraded = try buffered(["cache_read_input_tokens": true, "cache_creation_input_tokens": -1])
        check(degraded.cached == nil && degraded.writes == nil, "invalid counts remain absent")

        func stream(_ start: Object, _ end: Object, width: Int, call: Bool) throws -> ReportedUsage {
            let exchange = try Exchange()
            let schema: Object = ["name": "calculate", "inputSchema": ["type": "object"]]
            _ = try exchange.run(["op": "request", "provider": provider, "model": "claude-opus-5-6",
                                  "baseURL": "https://fixture.invalid/v1", "apiKey": "", "stream": true,
                                  "messages": [["role": "user", "content": "2+2"]], "tools": [schema]])
            let decoder = try exchange.stream(provider, incremental: false)
            let frames: [Object] = [
                ["type": "message_start", "message": ["usage": start]],
                ["type": "content_block_start", "index": 0, "content_block": call ? tool : text],
                ["type": "content_block_stop", "index": 0],
                ["type": "message_delta", "delta": ["stop_reason": call ? "tool_use" : "end_turn"], "usage": end],
                ["type": "message_stop"],
            ]
            let bytes = Data(try frames.map { "data: " + (try Native.json($0)) + "\r\n\r\n" }.joined().utf8)
            var answer = Answer()
            for offset in stride(from: 0, to: bytes.count, by: width) {
                let chunk = bytes.subdata(in: offset..<min(offset+width, bytes.count))
                answer.add(try decoder.push(chunk))
                if !answer.done { check(answer.usage["outputTokens"] == nil, "provisional output") }
            }
            answer.add(try decoder.push(Data(), end: true))
            check(answer.done && answer.calls.count == (call ? 1 : 0), "Messages stream completion")
            return ReportedUsage(answer.usage, provider: provider)
        }
        var opening = native
        opening["output_tokens"] = 1
        let compatibility: Object = ["prompt_tokens": 1136, "input_tokens_details": ["cached_tokens": 0]]
        let tail = compatibility.merging(["output_tokens": 8]) { _, value in value }
        for width in [1, 13, 4096] {
            let second = try stream(opening, tail, width: width, call: false)
            expected(second, "late aliases must preserve native start counts")
            expected(try stream(compatibility, native, width: width, call: true), "late native tool counts")
            expected(try stream(opening, ["output_tokens": 8], width: width, call: false), "native stream")
            var totals = TurnUsage()
            totals.add(first)
            totals.add(second)
            check(totals.count == 2 && totals.input == 2272 && totals.cached == 1024 &&
                  totals.ordinary == 200 && totals.writes == 1048 && totals.output == 16, "weighted total")
            totals.add(missing)
            check(totals.cached == nil && totals.summary?.contains("%") == false, "no partial rate")
            let absent = try stream([:], ["output_tokens": 8], width: width, call: false)
            check(absent.cached == nil && absent.input == nil && absent.writes == nil, "missing stream counts")
            let changed = try stream(opening, cold, width: width, call: false)
            check(changed.cached == 0 && changed.writes == 1036, "late native zero updates native start")
        }
        print("Messages native, mixed, absent, zero, streamed and aggregate usage passed")
    }

    static func usage() throws {
        try messageUsage()
        let none = ReportedUsage([:], provider:"deepseek")
        check(none.input == nil && none.output == nil && none.cached == nil, "all missing")
        var totals = TurnUsage()
        check(totals.summary == nil, "nothing dispatched")
        totals.add(input:nil,output:nil,cached:nil)
        check(totals.summary?.contains(L("Not reported")) == true, "unreported")
        totals = TurnUsage()
        totals.add(input:64,output:1,cached:0)
        check(totals.summary?.contains("0 (0%)") == true, "reported zero")
        totals.add(input:192,output:7,cached:128)
        check(totals.input == 256 && totals.output == 8 && totals.summary?.contains("128 (50.0%)") == true,
              "token-weighted multi-round result")
        totals.add(input:40,output:5,cached:nil)
        check(totals.cached == nil && totals.input == 296 && totals.summary?.contains("%") == false, "no partial ratio")
        let rest = L("Input not read from cache")
        let paired = L("Requests reporting both input and cache reads")
        check(totals.summary?.contains(paired + " 2/3") == true &&
              totals.summary?.contains(rest) == false, "count complete readings without estimating missing usage")
        var absent = TurnUsage()
        absent.add(input: 100, output: nil, cached: 0)
        absent.add(input: nil, output: nil, cached: nil)
        check(absent.summary?.contains(paired + " 1/2") == true &&
              absent.summary?.contains("%") == false, "even a missing total preserves coverage")
        var weighted = TurnUsage()
        weighted.add(input: 100, output: 2, cached: 0)
        weighted.add(input: 900, output: 10, cached: 900)
        check(weighted.summary?.contains(rest + " 100") == true &&
              weighted.summary?.contains("900 (90.0%)") == true, "input outside reads uses the weighted total")
        var incompatibleTotals = TurnUsage()
        incompatibleTotals.add(input: 10, output: 1, cached: 11)
        incompatibleTotals.add(input: 300, output: 4, cached: 10)
        check(incompatibleTotals.summary?.contains("%") == false &&
              incompatibleTotals.summary?.contains(rest) == false, "one inconsistent request cannot become a valid total")
        let pricing = ReportedUsage(["inputTokens":1024,"cachedTokens":800,"cacheWriteTokens":220,
                                     "cacheWrite30mTokens":200,"cacheWrite12hTokens":20], provider:"openai-responses")
        check(pricing.ordinary == 4 && pricing.writes == 220 && pricing.miss == nil, "no double billing")
        check(pricing.write30m == 200 && pricing.write12h == 20, "lifetime partition")
        let invalid = ReportedUsage(["inputTokens":10,"cachedTokens":3,"cacheWriteTokens":8],
                                    provider:"openai-responses")
        check(invalid.writes == nil && invalid.ordinary == nil, "impossible write split")
        var combined = TurnUsage()
        combined.add(pricing); combined.add(pricing)
        check(combined.summary?.contains(rest + " 448") == true, "writes already included in input outside reads")
        check(combined.input == 2048 && combined.writes == 440 && combined.ordinary == 8 &&
              combined.summary?.contains(L("30 min writes")) == true, "multiround writes")
        combined.add(ReportedUsage(["inputTokens":10,"cachedTokens":0], provider:"openai-responses"))
        check(combined.cached == 1600 && combined.writes == nil && combined.ordinary == nil &&
              combined.summary?.contains(L("Cache writes")) == false, "missing writes are not zero")
        let split = ReportedUsage(["cachedTokens":32,"cacheMissTokens":68],provider:"deepseek")
        check(split.input == 100 && split.cached == 32 && split.miss == 68, "real split")
        let inconsistent = ReportedUsage(["cachedTokens":33,"cacheMissTokens":68,"inputTokens":100],provider:"deepseek")
        check(inconsistent.cached == nil && inconsistent.miss == nil, "inconsistent split")
        check(ReportedUsage(["inputTokens":1,"cacheMissTokens":3],provider:"deepseek").miss == nil,"impossible misses")
        check(ReportedUsage(["cachedTokens":Int.max,"cacheMissTokens":1],provider:"deepseek").miss == nil,"split overflow")
        check(split.receipt(round:3).contains("32") && split.receipt(round:3).contains("68"), "safe receipt")
        check(none.receipt(round:4).contains(L("Not reported")), "missing receipt")
        check(ReportedUsage(["inputTokens":3,"cachedTokens":4],provider:"deepseek").cached == nil, "impossible ratio")
        check(ReportedUsage(["cachedTokens":true],provider:"deepseek").cached == nil, "boolean is not a count")
        check(ReportedUsage(["inputTokens":3,"cachedTokens":4,"cacheWriteTokens":5],provider:"anthropic").input == 12,
              "Messages counts uncached prompt separately")
        totals = TurnUsage()
        totals.add(input:.max,output:.max,cached:.max)
        totals.add(input:1,output:1,cached:1)
        check(totals.cached == nil && totals.input == nil && totals.output == nil,"no integer overflow")
        check(!ChatTransport.labUsage("deepseek", root:"https://custom.invalid"),"custom gateway not opted in")
        let sample = "http://127.0.0.1:19648/v1"
        check(ChatTransport.labUsage("openai", root:sample, localSample:true, model:"vey-local"),
              "Bundled local text session supports the final usage frame")
        check(!ChatTransport.labUsage("openai", root:sample, model:"vey-local"),
              "A manually configured endpoint keeps its own options")
        check(!ChatTransport.labUsage("openai", root:sample, localSample:true, model:"custom"),
              "Another model keeps its own options")
        check(!ChatTransport.labUsage("openai", root:"http://127.0.0.1:19649/v1", localSample:true, model:"vey-local"),
              "A different local server may lack stream options")
        check(!ChatTransport.labUsage("openai", root:"https://relay.example/v1", localSample:true, model:"vey-local"),
              "Never infer usage support from the model ID")
        check(ChatTransport.labUsage("openai", root:"https://api.openai.com/v1"), "Official chat usage")
        check(!ChatTransport.labUsage("openai-responses", root:"https://api.openai.com/v1"), "Responses has its own usage")

        for path in ["/chat/completions", "/v1/chat/completions"] {
            let url = URL(string: "https://api.deepseek.com" + path)
            check(ChatTransport.directDeepSeekRequest("deepseek", url: url), "normalized official chat address")
            check(!ChatTransport.directDeepSeekRequest("openai", url: url), "provider mismatch")
        }
        for address in ["https://gateway.invalid/chat/completions", "https://api.deepseek.com/v1",
                        "https://api.deepseek.com.evil.invalid/chat/completions",
                        "https://api.deepseek.com/chat/completions?mode=test"] {
            check(!ChatTransport.directDeepSeekRequest("deepseek", url: URL(string: address)), "different destination")
        }
        check(!ChatTransport.directDeepSeekRequest("deepseek", url: nil), "missing destination")
        check(ChatTransport.labUsage("deepseek", root:"https://api.deepseek.com"), "explicit official endpoint")
        check(ChatTransport.labUsage("deepseek", root:"https://api.deepseek.com/v1"), "official versioned endpoint")
        check(!ChatTransport.labUsage("deepseek", root:"https://api.deepseek.com/custom"), "unrecognized resource path")
        let role: Object = ["choices":[["delta":["role":"assistant"],"finish_reason":NSNull()]]]
        let stop: Object = ["choices":[["delta":Object(),"finish_reason":"stop"]],
                            "usage":["prompt_tokens":96,"completion_tokens":5,
                                     "prompt_cache_hit_tokens":48,"prompt_cache_miss_tokens":48]]
        let text = try "data: " + Native.json(role) + "\r\n\r\ndata: " + Native.json(stop) + "\r\n\r\ndata: [DONE]\r\n\r\n"
        let bytes = Data(text.utf8)
        for width in [1,2,5,19,bytes.count] {
            let exchange = try Exchange()
            _ = try exchange.run(["op":"request","provider":"deepseek","model":"deepseek-flash",
                                  "baseURL":"https://fixture.invalid","stream":true,"apiKey":"",
                                  "messages":[["role":"user","content":"synthetic"]]])
            let decoder = try exchange.stream("deepseek",incremental:false)
            var answer=Answer()
            for i in stride(from:0,to:bytes.count,by:width) {
                answer.add(try decoder.push(bytes.subdata(in:i..<min(bytes.count,i+width))))
            }
            answer.add(try decoder.push(Data(),end:true))
            check(answer.done && answer.usage["cachedTokens"] as? Int == 48 && answer.usage["inputTokens"] as? Int == 96,
                  "usage on terminal choice at arbitrary chunk boundaries")
        }
        #if UPDATED_PROVIDER
        let event: Object = ["choices":[["message":["content":"ok"],"finish_reason":"stop"]],
                             "usage":["prompt_tokens":100,"prompt_cache_hit_tokens":80,"prompt_cache_miss_tokens":20,
                                      "prompt_tokens_details":["cached_tokens":0]]]
        let parsed = try Native.provider(["op":"parse","provider":"deepseek","data":event])
        let actual = ReportedUsage(parsed.object("usage"),provider:"deepseek")
        check(actual.input == 100 && actual.cached == 80 && actual.miss == 20, "explicit split overrides compatibility alias")
        print("Updated SDK explicit cache split passed")
        #endif
    }
    private static func scope(_ port: String) async throws {
        Wire.resetChatSessions()
        var route = origin(port, id:"scope")
        func sample(_ r: ServiceRoute, _ reused: Bool, privateTurn: Bool = false) async throws {
            let got = try await fetch(r, "scope", reuse:!privateTurn)
            let m=got.timing.attempts[0]
            check(m.pooled == reused && m.transaction?.reused == reused,"route isolation")
        }
        try await sample(route,false)
        try await sample(route,true)
        try await sample(route,false,privateTurn:true)
        try await sample(route,false,privateTurn:true)
        try await sample(route,true)
        route=origin(port,id:"scope",key:"fixture-two")
        try await sample(route,false)
        route=origin(port,id:"scope")
        try await sample(route,false)
        route.timeout=31
        try await sample(route,false)
        try await sample(route,true)
        Wire.resetChatSessions()
        try await sample(route,false)
        let s=try Wire.session(for:route)
        defer {s.invalidateAndCancel()}
        check(s.configuration.httpCookieStorage == nil && !s.configuration.httpShouldSetCookies &&
              s.configuration.urlCredentialStorage == nil && s.configuration.urlCache == nil &&
              s.configuration.connectionProxyDictionary?["HTTPEnable"] as? Int == 0 &&
              s.configuration.timeoutIntervalForRequest == 31 && s.configuration.timeoutIntervalForResource == 62,
              "ephemeral defaults, timeout and loopback guard")
        var invalid=route
        invalid.proxyID="fake"
        do {_ = try await fetch(invalid,"bad");fatalError("invalid proxy sent")} catch NetworkFault.invalidProxy {}
        do {
            _ = try await Wire.data(URLRequest(url:URL(string:"http://127.0.0.1:1")!),route:route)
            fatalError("origin check skipped")
        } catch NetworkFault.originMismatch {}
        let proxy=ServiceRoute(id:"inspection",provider:"deepseek",model:"synthetic",baseURL:"https://origin.invalid",
                               apiKey:"dummy",proxyID:"p",proxyURL:"https://test:mock@127.0.0.1:8080")
        let session=try Wire.session(for:proxy)
        defer {session.invalidateAndCancel()}
        check(session.configuration.proxyConfigurations.count==1 && !session.configuration.proxyConfigurations[0].allowFailover,
              "HTTPS CONNECT never implicitly fails over")
        check(!proxy.direct().poolChat && proxy.direct().proxyID == nil && proxy.direct().proxyURL == nil,"fallback isolated")
    }
    private static func concurrency(_ port:String) async throws {
        let route=origin(port,id:"simultaneous")
        let before=await Traffic.shared.snapshot()[route.id]?.requests ?? 0
        try await withThrowingTaskGroup(of:String.self){group in
            for i in 0..<10 { group.addTask {try await fetch(route,"same-\(i)").text} }
            var replies=Set<String>()
            for try await response in group {replies.insert(response)}
            check(replies==Set((0..<10).map {"same-\($0)"}),"no crossed data")
        }
        let left=Gate(),right=Gate()
        let slow=Task {try await fetch(route,"slow",progress:{await left.pause()}).text}
        try await left.waitForPause()
        let peer=Task {try await fetch(route,"sibling",progress:{await right.pause()}).text}
        try await right.waitForPause()
        slow.cancel()
        await left.proceed()
        await right.proceed()
        do {_ = try await slow.value;check(false,"cancelled task succeeded")}catch is CancellationError {}
        let sibling=try await peer.value
        check(sibling=="sibling","cancelling one task left peer usable")
        let rotated=Task {try await fetch(route,"delayed",progress:{await left.pause()}).text}
        try await left.waitForPause()
        Wire.resetChatSessions()
        await left.proceed()
        let response=try await rotated.value
        check(response=="delayed","reset never aborted active task")
        var queued=origin(port,id:"queue")
        queued.concurrency=1
        let slot=try await Traffic.shared.reserve(queued)
        let request=Task { [queued] in try await fetch(queued,"queued").timing }
        try await Task.sleep(for:.milliseconds(25))
        await Traffic.shared.abandon(queued,at:slot)
        let waited=try await request.value
        check((waited.attempts[0].queuedMS ?? 0)>=10,"queued time observed")
        let blocked=origin(port,id:"blocked")
        do {
            _ = try await ChatTransport.receive(
                Exchange(), route:blocked, service:Service(),system:"",messages:[["role":"user","content":"must-not-send"]],
                tools:[],effort:"none",stream:true,validate:{throw VeyFault.disabled},reuseConnection:true)
            fatalError("validation ignored")
        }catch VeyFault.disabled {}
        let snapshot=await Traffic.shared.snapshot()
        check(snapshot[blocked.id]==nil && snapshot[route.id]?.requests==before+13,"lease accounting")
    }
    static func queue(_ port:String) async throws {
        let ledger=Traffic()
        var first=origin(port,id:"first")
        first.proxyID="rate";first.proxyConcurrency=1;first.requestsPerMinute=1
        var other=origin(port,id:"other")
        other.proxyID=first.proxyID;other.proxyConcurrency=1;other.requestsPerMinute=1
        let lease=try await ledger.reserve(first)
        let blocked=Task { [other] in try await ledger.reserve(other) }
        try await Task.sleep(for:.milliseconds(20))
        blocked.cancel()
        do {_ = try await blocked.value;check(false,"cancelled traffic waiter acquired")}catch is CancellationError {}
        let waiting=Task { [other] in try await ledger.reserve(other) }
        try await Task.sleep(for:.milliseconds(20))
        await ledger.abandon(first,at:lease)
        let released=try await waiting.value
        await ledger.release(other,code:200,sent:1,received:1,start:released,fallback:false,failed:false)
        let stillLimited=Task { [first] in try await ledger.reserve(first) }
        try await Task.sleep(for:.milliseconds(25))
        stillLimited.cancel()
        do { _ = try await stillLimited.value;check(false,"rate credit restored after actual request") }
        catch is CancellationError {}
        let snapshot=await ledger.snapshot()
        check(snapshot["first"]==nil && snapshot["other"]?.requests==1 && snapshot["rate"]?.requests==1,
              "an abandoned or cancelled waiter never consumed a request")
    }
    static func failures(_ port: String) async throws {
        let route=origin(port,id:"failure")
        _ = try await fetch(route,"warm-for-failure")
        var failed:ChatTiming?
        do {
            _ = try await ChatTransport.receive(Exchange(),route:route,service:Service(),system:"synthetic",
                messages:[["role":"user","content":"drop"]],tools:[],effort:"none",stream:true,
                reuseConnection:true,onTiming:{failed=$0})
            check(false,"dropped response succeeded")
        } catch { check(!(error is CancellationError),"real network failure delivered") }
        check(failed?.attempts.count==1 && failed?.firstTextMS==nil && failed?.elapsedMS != nil,
              "failure timings do not invent a response")
        do { _ = try await fetch(route,"redirect");fatalError("redirect accepted") }
        catch NetworkFault.redirect {}
        do { _ = try await fetch(route,"limit");fatalError("oversize accepted") }
        catch NetworkFault.tooLarge {}
        // A waiting display must not lose a valid response to many short
        // reads. Exercise the real socket path, not a coalescing URLProtocol.
        let burst = try await fetch(route, "burst", progress: {
            try? await Task.sleep(for: .milliseconds(650))
        })
        check(burst.text == String(repeating: "a", count: 1536) && burst.done,
              "bounded burst delivered in full after header stall")
        check(burst.usage["outputTokens"] as? Int == 4, "burst trailing usage")
        let probe=try await fetch(route,"healthy")
        check(probe.text=="healthy","failed tasks never poison the pool")
    }
    static func main() async {
        do {try await execute()}
        catch { print("Transport fixture error", String(describing:type(of:error)), (error as NSError).code); exit(1) }
    }
    static func execute() async throws {
        guard CommandLine.arguments.count==2, let port=UInt16(CommandLine.arguments[1]),port>0 else {fatalError("local port")}
        try usage()
        waitingReads()
        try await timing(String(port))
        try await scope(String(port))
        try await concurrency(String(port))
        try await failures(String(port))
        try await queue(String(port))
        Wire.resetChatSessions()
        print("Real loopback, cancellation, concurrency, routing, status and usage checks passed")
    }
}
