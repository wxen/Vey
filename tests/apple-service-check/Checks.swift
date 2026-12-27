// SPDX-License-Identifier: MIT
import Foundation

// Only the SDK serializes the requests. Both transports terminate in this
// binary, with no URLSession, network, saved profile or Keychain access.
enum Home {
    static func directory() throws -> URL { preconditionFailure("Unexpected persistence") }
}
enum Vault {
    static func read(_ id: String) throws -> String {
        switch id {
        case "primary": return "fixture-primary"
        case "proxy": return "https://fixture:only@route.invalid:443"
        default: preconditionFailure("Unexpected credential lookup")
        }
    }
}
extension ChatTransport { typealias Wire = Fixture }
extension Connectors { typealias Wire = Fixture }

private actor Probe {
    static let shared = Probe()
    var mode = ""
    var sent = 0
    var gotHeaders = false
    func start(_ mode: String) { self.mode = mode; sent = 0; gotHeaders = false }
    func headers() { gotHeaders = true }
    func request(_ request: URLRequest, route: ServiceRoute, stream: Bool) throws -> (String,Data) {
        sent += 1
        precondition(sent == 1 && route.id == "tested" && route.accepts(request.url!))
        if mode == "list" || mode == "local" {
            precondition(request.httpMethod == "GET" && request.url!.path.hasSuffix("/models"))
            return (mode, Data(#"{"data":[{"id":"model-a"}]}"#.utf8))
        }
        precondition(request.httpMethod == "POST" && !route.directOnProxyAuth && !route.poolChat)
        let override = mode == "transient"
        precondition(request.url!.host == (override ? "changed.invalid" : "gateway.invalid"))
        precondition(route.apiKey == (override ? "fixture-once" : "fixture-primary"))
        precondition(route.proxyID == (override ? "unsaved-proxy" : "bound"))
        precondition(route.proxyURL?.contains(override ? "temporary.invalid" : "route.invalid") == true)
        let body = try Native.object(request.httpBody!)
        let raw = String(decoding: request.httpBody!, as: UTF8.self)
        for privateField in ["PRIVATE", "attachment", "tools", "temperature", "parallel_tool_calls",
                             "system", "instructions", "fixture-primary", "fixture-once", "messages-from-history"] {
            precondition(!raw.contains(privateField))
        }
        let input = body.objects(route.provider == "google" ? "contents" :
                                 route.provider == "openai-responses" ? "input" : "messages")
        precondition(input.count == 1 && input[0].string("role") == "user")
        let single = try Native.json(input)
        precondition(single.components(separatedBy: "Reply with OK.").count == 2)
        let cap = body.integer("max_tokens") + body.integer("max_completion_tokens") +
            body.integer("max_output_tokens") + body.object("generationConfig").integer("maxOutputTokens")
        precondition(cap == 128)
        if route.provider != "google" { precondition(body.flag("stream") == stream) }
        if mode == "proxy" { throw NetworkFault.http(407) }
        if mode == "limit" { throw NetworkFault.http(429) }
        if mode == "balance" { throw NetworkFault.insufficientBalance(403) }
        if mode == "disconnected" { throw URLError(.notConnectedToInternet) }
        if mode == "timeout" { throw URLError(.timedOut) }
        let text = mode == "blank" ? " \n " : mode == "invisible" ? "\u{200B}\u{FEFF}" : "REPLY_MUST_NOT_APPEAR 海"
        let refusal = mode == "refusal"
        let clipped = mode == "clipped"
        let tool = mode == "tool"
        if route.provider == "anthropic" {
            if stream {
                var events: [Object] = [
                    ["type":"message_start","message":["type":"message","role":"assistant","content":[]] as Object],
                    ["type":"content_block_start","index":0,"content_block":["type":"text","text":""]],
                    ["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":text]],
                    ["type":"content_block_stop","index":0],
                ]
                if mode != "partial" {
                    events.append(["type":"message_delta","delta":["stop_reason":clipped ? "max_tokens" : "end_turn"]])
                    events.append(["type":"message_stop"])
                }
                return (mode,try Self.sse(events))
            }
            let msg: Object = ["type":"message","stop_reason":clipped ? "max_tokens" : "end_turn",
                               "content":[["type":"text","text":text]]]
            return (mode,try Self.data(msg))
        }
        if route.provider == "openai-responses" {
            let value: Object = ["status":"completed","output_text":text]
            if stream {
                return (mode,try Self.sse([["type":"response.output_text.delta","delta":text],
                                            ["type":"response.completed","response":value]]))
            }
            return (mode,try Self.data(value))
        }
        if route.provider == "google" {
            let candidate: Object = ["content":["parts":[["text":text]]],"finishReason":"STOP"]
            let value: Object = ["candidates":[candidate]]
            return (mode,try stream ? Self.sse([value]) : Self.data(value))
        }
        var msg: Object = ["role":"assistant","content":text]
        if refusal { msg["refusal"] = "Denied" }
        if tool {
            msg["tool_calls"] = [["id":"unrequested","index":0,"type":"function",
                                  "function":["name":"calculate","arguments":"{}"]] as Object]
        }
        var choice: Object = [stream ? "delta" : "message": msg]
        if mode != "partial" {
            choice["finish_reason"] = clipped ? "length" : refusal ? "content_filter" : tool ? "tool_calls" : "stop"
        }
        let packet: Object = ["choices":[choice]]
        return (mode,try stream ? Self.sse([packet]) : Self.data(packet))
    }
    static func data(_ value: Object) throws -> Data { try JSONSerialization.data(withJSONObject:value) }
    static func sse(_ packets: [Object]) throws -> Data {
        Data(try packets.map { "data: " + (try Native.json($0)) + "\n\n" }.joined().utf8)
    }
}

enum Fixture {
    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try await route.beforeResume?()
        let (_, bytes) = try await Probe.shared.request(request,route:route,stream:false)
        return (bytes,HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!)
    }
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse {
        try await route.beforeResume?()
        let (mode, bytes) = try await Probe.shared.request(request,route:route,stream:true)
        for i in stride(from:0,to:bytes.count,by:7) {
            try await receive(bytes.subdata(in:i..<min(i+7,bytes.count)))
        }
        if mode == "lost" { throw URLError(.networkConnectionLost) }
        if mode == "cancel" {
            await Probe.shared.headers()
            try await Task.sleep(for:.seconds(30))
        }
        return HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
    }
}

@main struct ServiceChecks {
    static func main() async throws {
        let lab = Probe.shared
        var model = Service(id:"tested", kind:.chat, provider:"openai", baseURL:"https://gateway.invalid/v1",
                            model:"model-a", proxyID:"bound", directOnProxyAuth:true,
                            stream:true, keyID:"primary", alternateKeyID:"backup",
                            extra:#"{"temperature":0.3,"max_tokens":5000,"parallel_tool_calls":true}"#)
        var prefs = Preferences()
        prefs.customPrompt = "PRIVATE INSTRUCTIONS"
        prefs.autoFallback = true
        prefs.services = [model, Service(id:"other",baseURL:"https://alternate.invalid",model:"other")]
        prefs.proxies = [ProxyProfile(id:"bound",name:"Isolated",secretID:"proxy")]
        func count(_ number:Int) async {
            let seen = await lab.sent
            precondition(seen == number)
        }

        await lab.start("list")
        var discovery = model
        discovery.model = ""
        let listing = try await ServiceCheck.listing.perform(discovery,prefs:prefs)
        precondition(listing.summary.hasPrefix("Model list received.") && listing.models == ["model-a"])
        await count(1)
        await lab.start("local")
        let local = Service(id:"tested", baseURL:Service.localRoot,model:"local-model")
        let connected = try await ServiceCheck.listing.perform(local,prefs:prefs)
        precondition(connected.summary.hasPrefix("Connected"))
        await count(1)

        for provider in ["openai","openai-responses","anthropic","google","deepseek"] {
            for stream in [false,true] {
                await lab.start("reply")
                var item = model
                item.provider = provider
                item.stream = stream
                prefs.services[0] = item
                let reply = try await ServiceCheck.reply.perform(item,prefs:prefs)
                precondition(reply.summary == "Test reply received." && reply.models.isEmpty)
                await count(1)
                print("Complete",provider,stream ? "SSE" : "JSON")
            }
        }
        prefs.services[0] = model
        var moved = model
        moved.baseURL = "https://changed.invalid/v1"
        func fail(_ item:Service, _ mode:String, _ expected:Error? = nil, sent:Int = 1,
                  validate:(@Sendable () async throws -> Void)? = nil) async {
            await lab.start(mode)
            do {
                _ = try await ServiceCheck.reply.perform(item,prefs:prefs,validate:validate)
                preconditionFailure("Unexpected success " + mode)
            } catch {
                if let expected { precondition(describe(error) == describe(expected), mode + " " + describe(error)) }
                precondition(!describe(error).contains("REPLY_MUST_NOT_APPEAR"))
            }
            await count(sent)
        }
        await fail(local,"local",VeyFault.config,sent:0)
        await fail(discovery,"missing",VeyFault.config,sent:0)
        await fail(Service(id:"media",kind:.image,provider:"openai-image",
                           baseURL:"https://image.invalid",model:"synthetic"),"media",VeyFault.config,sent:0)
        await fail(moved,"moved",NetworkFault.originMismatch,sent:0)
        var wrong = model
        wrong.provider = "anthropic"
        await fail(wrong,"provider",NetworkFault.originMismatch,sent:0)
        wrong = model
        wrong.keyID = "backup"
        await fail(wrong,"stale",NetworkFault.originMismatch,sent:0)
        wrong = model
        wrong.pluginID = "wrong"
        await fail(wrong,"plugin",NetworkFault.originMismatch,sent:0)
        wrong = model
        wrong.proxyID = "removed"
        await fail(wrong,"removed",NetworkFault.invalidProxy,sent:0)
        await fail(model,"invalidated",CancellationError(),sent:0,validate:{ throw CancellationError() })
        await lab.start("transient")
        let temporary = try await ServiceCheck.reply.perform(
            moved, prefs:prefs, transientKey:"fixture-once", transientProxy:"https://test:sample@temporary.invalid:443")
        precondition(temporary.models.isEmpty && temporary.summary == "Test reply received.")
        await count(1)

        for stream in [true,false] {
            model.stream = stream
            await fail(model,"blank",VeyFault.native("no_text"))
            await fail(model,"invisible",VeyFault.native("no_text"))
            await fail(model,"clipped",VeyFault.native("model_output_limit"))
            await fail(model,"refusal",VeyFault.native("provider_refused"))
            await fail(model,"tool")
            await fail(model,"limit",NetworkFault.http(429))
            await fail(model,"proxy",NetworkFault.http(407))
            await fail(model,"balance",NetworkFault.insufficientBalance(403))
            await fail(model,"disconnected",URLError(.notConnectedToInternet))
            await fail(model,"timeout",URLError(.timedOut))
        }
        model.stream = true
        await fail(model,"partial",VeyFault.native("truncated_stream"))
        await fail(model,"lost",URLError(.networkConnectionLost))
        await lab.start("cancel")
        let task = Task { try await ServiceCheck.reply.perform(model,prefs:prefs) }
        for _ in 0..<200 {
            if await lab.gotHeaders { break }
            try await Task.sleep(for:.milliseconds(5))
        }
        let waiting = await lab.gotHeaders
        precondition(waiting)
        task.cancel()
        do { _ = try await task.value; preconditionFailure("Cancelled result published") }
        catch is CancellationError {}
        await count(1)
        let categories:[URLError.Code] = [.notConnectedToInternet,.cannotFindHost,.cannotConnectToHost,.timedOut,
                                            .networkConnectionLost,.cancelled,.secureConnectionFailed]
        let values = categories.map { describe(URLError($0)) }
        precondition(Set(values).count == categories.count)
        precondition(describe(URLError(.dnsLookupFailed)) == describe(URLError(.cannotFindHost)))
        precondition(describe(URLError(.cancelled)) == describe(CancellationError()))
        precondition(describe(URLError(.networkConnectionLost)).hasPrefix("Connection lost."))
        for (code, message) in zip(categories,values) {
            let err = NSError(domain:NSURLErrorDomain, code:code.rawValue, userInfo:[NSLocalizedDescriptionKey:"PRIVATE"])
            precondition(describe(err)==message && !message.contains("PRIVATE"))
            guard let strings = Language.table[message] else { preconditionFailure(message) }
            precondition(strings.count==3 && strings.allSatisfy { !$0.isEmpty })
        }
        for key in ["Test reply", "Test reply received.", "Model list received. Reply generation not tested.",
                    "Sends only “Reply with OK.” to this model, with a 128-token output limit. Charges may apply."] {
            guard let labels = Language.table[key] else { preconditionFailure(key) }
            precondition(labels.count == 3 && labels.allSatisfy { !$0.isEmpty })
        }
        print("Listing, synthetic payloads, cancellation, recipient scope, proxy, explicit failures and localization passed.")
    }
}
