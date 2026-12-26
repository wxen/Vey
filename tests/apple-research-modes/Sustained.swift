// SPDX-License-Identifier: MIT
import Foundation

/// Synthetic events only. This actor is the only transport for these cases.
actor LongFixture {
    static let shared = LongFixture()
    private var kind = ""
    private var sent = 0
    private var controls = [Int]()
    private var text = ""
    private var output = [Int?]()
    private var progress = 0
    private var notices = [String]()
    private var schema = ""
    private var menu = ""
    private var batches = [Int]()
    private var changeBeforeResume: (@Sendable () async throws -> Void)?

    func reset(_ kind: String, batches: [Int] = [], change: (@Sendable () async throws -> Void)? = nil) {
        self.kind = kind
        self.batches = batches
        changeBeforeResume = change
        sent = 0; controls = []; text = ""; output = []; progress = 0
        notices = []; schema = ""; menu = ""
    }
    func record(_ event: TurnEvent) {
        switch event {
        case .delta(let value): text += value
        case .usage(let value): output.append(value.output)
        case .phase(let value):
            if value == L("Continuing the same provider response") { progress += 1 }
            notices.append(value)
        case .notice(let value), .detail(let value): notices.append(value)
        default: break
        }
    }
    func check(_ count: Int, text expected: String? = nil, steps: Int = 0, actual: [Int]? = nil,
               caps: [Int]? = nil, calculations: Int? = nil) {
        precondition(sent == count,kind)
        if let expected { precondition(text == expected,kind) }
        if let actual { precondition(output.compactMap { $0 } == actual && output.count == actual.count,kind) }
        if let caps { precondition(controls == caps,kind) }
        if let calculations {
            precondition(notices.filter { $0 == L("Running tool") + " · calculate" }.count == calculations, kind)
        }
        precondition(progress == steps,kind)
        let visible = notices.joined(separator:" ") + text
        for marker in ["INTERNAL_BLOCK", "SEGMENT_KEY", "SYNTHETIC_CONTAINER","offline-sustained"] {
            precondition(!visible.contains(marker),kind)
        }
    }
    func respond(_ request: URLRequest, route: ServiceRoute) async throws -> Data {
        try Task.checkCancellation()
        try await route.beforeResume?()
        guard let data = request.httpBody, route.apiKey == "offline-sustained" else { fatalError("Not a fixture") }
        let body = try Native.object(data), rows = body.objects("messages")
        let turn = sent
        sent += 1
        let enabled = kind != "ordinary"
        if enabled {
            let budget = route.remainingTurnSeconds ?? 0
            let total: Double = kind == "combinedCeilings" ? 7200 : 3600
            precondition(budget > 0 && budget <= total && request.timeoutInterval == budget && !route.poolChat)
            if kind == "combinedCeilings" { precondition(budget > 3600) }
        } else { precondition(route.remainingTurnSeconds == nil) }
        if route.provider == "openai-responses" {
            let wire = body.objects("input")
            precondition(wire.first?.string("role") == "developer" && !body.keys.contains("instructions"))
            let prefix = wire[0].objects("content")
            precondition(prefix.count == 1 && prefix[0].string("type") == "input_text")
            let instructions = prefix[0].string("text")
            precondition(!instructions.isEmpty && wire.dropFirst().allSatisfy { $0.string("role") != "developer" })
            let input = Array(wire.dropFirst())
            precondition(body["store"] as? Bool == false)
            precondition(input.first?.string("role")=="user" && !body.keys.contains("previous_response_id"))
            controls.append(body.integer("max_output_tokens"))
            let currentMenu = try Native.json(body.objects("tools"))
            if turn == 0 {
                precondition(!body.keys.contains("tool_choice") && !body.objects("tools").isEmpty)
                menu = currentMenu
            } else { precondition(menu == currentMenu) }
            if !batches.isEmpty { return try batchBody(turn: turn, body: body) }
            precondition(kind=="ordered" && turn<2)
            func message(_ s:String, _ phase:String) -> Object {
                ["type":"message","role":"assistant","phase":phase,"status":"completed",
                 "content":[["type":"output_text","text":s]]]
            }
            var items=[Object]()
            if turn==0 {
                precondition(!body.objects("tools").isEmpty)
                schema=instructions
                items=[message("Checking. ","commentary"),
                       ["type":"reasoning","id":"case1","encrypted_content":"INTERNAL_BLOCK","summary":[]],
                       ["type":"function_call","name":"calculate","call_id":"test-one","status":"completed",
                        "arguments":try Native.json(["expression":"6*7"])],
                       message("One total.","commentary")]
            } else {
                precondition(!schema.isEmpty && schema==instructions && body.string("tool_choice") == "none")
                precondition(input.count==6 && input[1].string("content")=="Checking. " &&
                             input[2].string("encrypted_content")=="INTERNAL_BLOCK" &&
                             input[3].string("call_id")=="test-one" && input[4].string("phase")=="commentary" &&
                             input[5].string("type")=="function_call_output" && input[5].string("output").contains("42"))
                items=[message("42.","final_answer")]
            }
            let result:Object=["status":"completed","output":items,"usage":["input_tokens":18,"output_tokens":40]]
            return try JSONSerialization.data(withJSONObject:result)
        }
        if route.provider == "google" {
            precondition(turn < 3 && kind == "googleUsage")
            let cap = body.object("generationConfig").integer("maxOutputTokens")
            controls.append(cap)
            precondition(!body.objects("tools").isEmpty == (turn < 2))
            if turn > 0 {
                let last = body.objects("contents").last!.objects("parts").first!.object("functionResponse")
                let result = try Native.json(last)
                precondition(last.string("name") == "calculate" && result.contains(turn == 1 ? "42" : "43"))
            }
            let operation: Object = ["name":"calculate","args":["expression":turn == 0 ? "6*7" : "42+1"]]
            let part: Object = turn < 2 ? ["functionCall":operation] : ["text":"43."]
            let candidate: Object = ["finishReason":"STOP","content":["role":"model","parts":[part]] as Object]
            let reply = turn < 2 ? 5 : 3
            let thought = [19,16379,0][turn]
            let usage: Object = ["promptTokenCount":21,"candidatesTokenCount":reply,
                                 "thoughtsTokenCount":thought,"totalTokenCount":21+reply+thought]
            let packet: Object = ["candidates":[candidate],"usageMetadata":usage]
            if request.url?.absoluteString.contains("streamGenerateContent") == true {
                let lines = try [packet, ["usageMetadata":usage] as Object].map { "data: " + (try Native.json($0)) + "\n\n" }
                return Data(lines.joined().utf8)
            }
            return try JSONSerialization.data(withJSONObject:packet)
        }
        precondition(rows.contains(where: { $0.string("role") == "user" }))
        if route.provider == "deepseek" {
            precondition(!body.keys.contains("resumption") && request.url?.host == "api.deepseek.com")
            precondition(body.string("reasoning_effort") == (kind == "low" ? "low" : "max"))
            let cap = body.integer("max_tokens")
            controls.append(cap)
            if kind == "stall" { try await Task.sleep(for:.seconds(30)) }
            if kind == "answerOnly" {
                precondition(!body.keys.contains("tools") && !body.keys.contains("tool_choice"))
                precondition(!rows.first!.string("content").contains("Available when relevant"))
            }
            if ["plain", "low", "custom", "stall", "answerOnly"].contains(kind) || turn == 12 {
                let reply:Object = ["role":"assistant","content":"Complete."]
                let final:Object = ["message":reply,"finish_reason":"stop"]
                return try JSONSerialization.data(withJSONObject:["choices":[final],"usage":["completion_tokens":25,"prompt_tokens":20]] as Object)
            }
            precondition(turn < 12)
            if turn > 0 { precondition(rows.last?.string("role") == "tool") }
            let expression = String(turn+11) + "+2"
            let fn:Object = ["name":"calculate","arguments":try Native.json(["expression":expression])]
            let item:Object = ["id":"step-"+String(turn),"type":"function","function":fn]
            let reply:Object = ["role":"assistant","content":"","tool_calls":[item]]
            var packet:Object = ["choices":[["message":reply,"finish_reason":"tool_calls"] as Object]]
            if kind != "missing" {
                let consumed = kind == "spent" ? 32768 : (kind == "zero" ? 0 : 75)
                var usage:Object = ["completion_tokens":kind == "overCap" ? cap+1 : consumed,"prompt_tokens":25]
                if kind == "inconsistent" { usage["completion_tokens_details"] = ["reasoning_tokens":consumed+1] }
                packet["usage"] = usage
            }
            return try JSONSerialization.data(withJSONObject:packet)
        }
        let beta = enabled && kind != "standardPause"
        precondition(route.provider == "anthropic")
        precondition((request.value(forHTTPHeaderField:"anthropic-beta") == "resumption-2026-10-08") == beta)
        precondition((body.object("resumption").string("type") == "enabled") == beta)
        if beta { precondition(body.integer("server_timeout_minutes")==15) }
        let cap = body.integer("max_tokens")
        controls.append(cap)
        let tools = try Native.json(body.objects("tools"))
        if turn == 0 { schema = tools } else { precondition(schema == tools,kind) }
        if ["sse", "missingFinal", "negativeFinal"].contains(kind) {
            return try streamBody(turn:turn,body:body)
        }
        func block(_ string: String) -> Object { ["type":"text","text":string] }
        func output(_ blocks: [Object], _ reason: String, ticket: String? = nil, partial: String? = nil,
                    n: Int = 100) throws -> Data {
            var response:Object = ["type":"message","content":blocks,"stop_reason":reason,
                                   "usage":["input_tokens":11,"output_tokens":n]]
            if let ticket {
                response["stop_details"] = ["type":reason,"resumption":["type":"available","token":ticket]] as Object
                response["container"] = ["id":"SYNTHETIC_CONTAINER"]
            }
            if let partial { response["incomplete_content"] = [["type":"incomplete_text","text":partial]] }
            return try JSONSerialization.data(withJSONObject:response)
        }
        if kind == "combinedCeilings" {
            // A compact wire carries synthetic counts up to the final request.
            precondition(turn <= 72 && cap == min(65536, 262144 - turn * 3600))
            let token = body.object("resumption").string("token")
            if (1...8).contains(turn) { precondition(token == "SEGMENT_KEY" + String(turn-1)) }
            else { precondition(token.isEmpty) }
            if turn < 8 {
                return try output([block(".")],"pause_turn",ticket:"SEGMENT_KEY"+String(turn),n:3600)
            }
            if turn > 8 {
                let results = rows.last!.objects("content")
                precondition(results.count == 2)
                for (offset,result) in results.enumerated() {
                    let index = (turn-9)*2+offset
                    precondition(result.string("tool_use_id") == "math-" + String(index))
                    precondition(result.string("content").contains(String(1000+index)))
                }
            }
            if turn == 72 { return try output([block("Finished.")],"end_turn",n:2944) }
            let calls: [Object] = (0..<2).map { offset in
                let index = (turn-8)*2+offset
                return ["type":"tool_use", "name":"calculate", "id":"math-" + String(index),
                        "input":["expression":"1000+" + String(index)]]
            }
            return try output(calls, "tool_use", n:3600)
        }
        if kind == "ordinary" {
            precondition(turn==0)
            return try output([block("Partial")],"pause_turn")
        }
        if kind == "noToken" {
            precondition(turn==0)
            return try output([block("Partial")],"server_timeout")
        }
        if kind == "standardPause" {
            precondition(turn<2 && !body.keys.contains("resumption"))
            if turn == 0 { return try output([block("First. ")],"pause_turn") }
            precondition(rows.count==2 && rows.last?.string("role")=="assistant")
            return try output([block("Last.")],"end_turn")
        }
        if kind == "resumeStop" {
            precondition(turn<9 && rows.count==(turn == 0 ? 1 : 2))
            return try output([block(".")],"max_tokens",ticket:"SEGMENT_KEY"+String(turn))
        }
        if kind == "oversize" {
            precondition(turn==0)
            return try output([block(String(repeating:"m",count:15000))],"max_tokens",ticket:"SEGMENT_KEY")
        }
        if ["retainNote", "deleteNote", "correctNote"].contains(kind) {
            let content = try Native.json(rows)
            precondition(content.contains("TURN-NOTE-ORIGINAL") && route.beforeResume != nil)
            if turn == 0 {
                // Commit after the first handoff but before the provider offers
                // to resume the same message. No stale second handoff is valid.
                let update = changeBeforeResume
                changeBeforeResume = nil
                precondition(update != nil)
                try await update?()
                return try output([block("First. ")],"max_tokens",ticket:"SEGMENT_KEY4")
            }
            precondition(turn == 1 && kind == "retainNote")
            precondition(body.object("resumption").string("token") == "SEGMENT_KEY4")
            return try output([block("Complete.")],"end_turn")
        }
        precondition(kind=="resume" && turn<4)
        let token=body.object("resumption").string("token")
        if turn==0 {
            precondition(rows.count==1 && token.isEmpty)
            let opaque:Object=["type":"redacted_thinking","data":"INTERNAL_BLOCK"]
            let tool:Object=["type":"tool_use","id":"math-1","name":"calculate","input":["expression":"6*7"]]
            return try output([block("Part "),opaque,tool],"max_tokens",ticket:"SEGMENT_KEY1",partial:"t")
        }
        precondition(body.string("container")=="SYNTHETIC_CONTAINER")
        let blocks=rows[1].objects("content")
        if turn==1 {
            precondition(token=="SEGMENT_KEY1" && rows.count==2 && blocks.count==3)
            precondition(blocks[1].string("data")=="INTERNAL_BLOCK" && blocks[2].string("id")=="math-1")
            return try output([block("two.")],"server_timeout",ticket:"SEGMENT_KEY2",n:200)
        }
        precondition(blocks.count==4 && blocks.last?.string("text")=="two.")
        if turn==2 {
            precondition(token=="SEGMENT_KEY2" && rows.count==2)
            return try output([],"tool_use",n:50)
        }
        let results=rows[2].objects("content")
        precondition(token.isEmpty && rows.count==3 && results.count==1)
        precondition(results[0].string("tool_use_id")=="math-1")
        precondition(results[0].string("content").contains("42"))
        return try output([block("Answer: 42.")],"end_turn",n:20)
    }

    private func batchBody(turn: Int, body: Object) throws -> Data {
        precondition(turn <= batches.count)
        let prior = batches.prefix(turn).reduce(0, +)
        let results = body.objects("input").filter { $0.string("type") == "function_call_output" }
        precondition(results.count == prior)
        for (index, result) in results.enumerated() {
            precondition(result.string("call_id") == "calc-\(index)" && result.string("output") == String(index + 1))
        }
        var items = [Object]()
        if turn < batches.count {
            precondition(body.objects("tools").contains { $0.string("name") == "calculate" })
            for index in prior..<(prior + batches[turn]) {
                items.append(["type":"function_call", "name":"calculate", "call_id":"calc-\(index)",
                              "arguments":try Native.json(["expression":"\(index)+1"]), "status":"completed"])
            }
        } else {
            if prior == 128 { precondition(body.string("tool_choice") == "none") }
            items.append(["type":"message", "role":"assistant", "status":"completed",
                          "content":[["type":"output_text", "text":"Complete."]]])
        }
        let result: Object = ["status":"completed", "output":items, "usage":["input_tokens":18, "output_tokens":40]]
        guard body.flag("stream") else { return try JSONSerialization.data(withJSONObject: result) }
        // An incremental decoder can expose each finished call before the batch is complete.
        var frames: [Object] = items.enumerated().map { index, item in
            ["type":"response.output_item.done", "output_index":index, "item":item]
        }
        frames.append(["type":"response.completed", "response":result])
        return Data(try frames.map { "data: " + (try Native.json($0)) + "\n\n" }.joined().utf8)
    }

    private func streamBody(turn:Int,body:Object) throws -> Data {
        precondition(turn<2)
        let token=body.object("resumption").string("token")
        precondition(token == (turn==0 ? "" : "SEGMENT_KEY3"))
        precondition(body.objects("messages").count==1)
        var frames=[Object]()
        frames.append(["type":"message_start","message":["usage":["input_tokens":18,"output_tokens":1]]])
        frames.append(["type":"content_block_start","index":0,"content_block":["type":"text","text":""]])
        frames.append(["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":"海"],"replayed":turn==1])
        if turn==1 {
            frames.append(["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":"辺。"]])
        }
        frames.append(["type":"content_block_stop","index":0,"incomplete":turn==0])
        var delta:Object=["stop_reason":turn==0 ? "max_tokens":"end_turn"]
        if turn==0 { delta["stop_details"]=["type":"max_tokens","resumption":["type":"available","token":"SEGMENT_KEY3"]] as Object }
        var ending:Object = ["type":"message_delta","delta":delta]
        if kind != "missingFinal" {
            ending["usage"] = ["output_tokens":kind == "negativeFinal" ? -1 : (turn==0 ? 300 : 51)]
        }
        frames.append(ending)
        frames.append(["type":"message_stop"])
        return Data(try frames.map { "data: " + (try Native.json($0)) + "\n\n" }.joined().utf8)
    }
}

extension Integration {
    @MainActor static func sustainedChecks() async throws {
        let db=LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]+".sustained"),origin:"sustained")
        let f=LongFixture.shared
        var guarded = Preferences()
        guarded.sustainedTokens = 65536
        guarded.sustainedMinutes = 15
        let meter = Service.preset(.chat,"deepseek")
        guard var limit = SustainedTurn(guarded, service:meter, ordinary:8192, override:0) else {
            preconditionFailure("Missing request profile")
        }
        let started = limit.start
        limit.record(output:723, resumed:false)
        try limit.reserve(calls:128)
        let last = try limit.next(resuming:false, now:started.advanced(by:.seconds(20)))
        precondition(last.output == 65536 - 723 && !last.allowTools && last.timeLeft == 880)
        do {
            try limit.requireFollowUp(now:started.advanced(by:.milliseconds(899200)))
            preconditionFailure("Late call was not withheld")
        } catch let err as VeyFault { precondition(err == .native("sustained_timeout")) }
        do { try limit.reserve(calls:1); preconditionFailure("129th call accepted") }
        catch let err as VeyFault { precondition(err == .native("limit")) }
        func launch(_ name:String, provider:String="anthropic", batches:[Int]=[], stream:Bool=false) async throws {
            var service=Service.preset(.chat,provider)
            if provider == "google" { service.model = "gemini-2.5-flash" }
            service.stream=name=="sse" || stream
            service.keyID="fixture-sustained"
            if name=="standardPause" { service.baseURL="https://example.invalid/v1" }
            if ["custom", "overCap"].contains(name) { service.extra = #"{"max_tokens":1337}"# }
            if name=="answerOnly" { service.extra = #"{"max_tokens":32769}"# }
            var prefs=Preferences()
            prefs.services=[service];prefs.selectedChat=service.id
            prefs.sustainedTokens=name=="ordinary" ? nil : (name=="spent" ? 32768 : 65536)
            prefs.sustainedMinutes=60;prefs.sustainedRounds=22;prefs.incremental=true
            if name=="combinedCeilings" {
                prefs.contextBudget=131072; prefs.sustainedTokens=262144
                prefs.sustainedMinutes=120; prefs.sustainedRounds=64
            }
            if name == "googleUsage" { prefs.depth=3; prefs.sustainedTokens=32768; prefs.sustainedRounds=2 }
            if !batches.isEmpty {
                prefs.contextBudget = 65536
                prefs.incremental = name != "ordinary"
            }
            if name=="ordered" { prefs.sustainedRounds=1 }
            if name=="oversize" { prefs.contextBudget=4096 }
            if name=="low" { prefs.depth=1 }
            if name=="sse" { prefs.enabledTools=false }
            let withNote = ["retainNote", "deleteNote", "correctNote"].contains(name)
            if withNote { prefs.useMemory = true }
            let thread=Conversation(title:"Length")
            let item=UserTurn(conversation:thread,history:[Message(role:"user",text:"Please check the total.")],
                              research:false,image:nil,mime:nil,staged:true)
            let agent=Agent(prefs:prefs,store:db,events:{event in await f.record(event)},
                            allow:{_ in preconditionFailure("Unexpected operation")})
            if name=="answerOnly" {
                let (packet, _, bench) = try await agent.prepare(item, routes:[service])
                precondition(bench.selected.isEmpty && bench.bindings.isEmpty)
                precondition(!packet.string("system").contains("Available when relevant"))
            }
            if withNote {
                let note = Recall(id:name, text:"TURN-NOTE-ORIGINAL", pinned:true, scope:thread.id)
                try await db.save(note, document:false)
                await f.reset(name, change:{
                    if name == "deleteNote" {
                        let deleted = try await db.changeReferencedNote(note, in:thread.id, to:nil)
                        precondition(deleted)
                    } else if name == "correctNote" {
                        var edited = note
                        edited.text = "TURN-NOTE-REPLACEMENT"
                        // Preserve the timestamp to catch timestamp-only validation.
                        try await db.save(edited, document:false)
                    }
                })
            } else { await f.reset(name, batches:batches) }
            try await agent.run(item,commit:{})
        }
        try await launch("resume")
        await f.check(4,text:"Part two.\n\nAnswer: 42.",steps:2,actual:[100,200,50,20],caps:[65536,65436,65236,65186])
        try await launch("ordered",provider:"openai-responses")
        await f.check(2,text:"Checking. One total.\n\n42.",actual:[40,40],caps:[65536,65496])
        for stream in [false, true] {
            for size in [33, 128] {
                try await launch("batch", provider:"openai-responses", batches:[size], stream:stream)
                await f.check(2, text:"Complete.", actual:[40,40], calculations:size)
            }
            // Reject the entire offending batch, even with incremental tools enabled in preferences.
            for sizes in [[129], [1,128]] {
                do {
                    try await launch("overLimit", provider:"openai-responses", batches:sizes, stream:stream)
                    preconditionFailure("Accepted more than 128 calls")
                } catch let issue as VeyFault { precondition(issue == .native("limit")) }
                await f.check(sizes.count, text:"", calculations:sizes.dropLast().reduce(0, +))
            }
        }
        // Ordinary streaming retains its 32-call transport ceiling and 24-call execution budget.
        for size in [32, 33] {
            do {
                try await launch("ordinary", provider:"openai-responses", batches:[size], stream:true)
                preconditionFailure("Ordinary call limit bypassed")
            } catch NetworkFault.tooLarge { precondition(size == 33) }
            catch let issue as VeyFault { precondition(size == 32 && issue == .native("limit")) }
            await f.check(1, text:"", calculations:0)
        }
        print("Sustained · buffered and streamed 33/128 calls, atomic rejection at 129 and ordinary stream cap passed.")
        try await launch("sse")
        await f.check(2,text:"海辺。",steps:1,actual:[300,51],caps:[65536,65236])
        for name in ["missingFinal", "negativeFinal"] {
            do { try await launch(name,stream:true); preconditionFailure("Resumed on provisional usage") }
            catch let fail as VeyFault { precondition(fail == .native("sustained_usage"),name) }
            await f.check(1,text:"海",steps:0,caps:[65536])
        }
        try await launch("standardPause")
        await f.check(2,text:"First. Last.",steps:1,actual:[100,100])
        try await launch("retainNote")
        await f.check(2,text:"First. Complete.",steps:1,actual:[100,100])
        for name in ["deleteNote", "correctNote"] {
            do { try await launch(name); preconditionFailure("Resumed with stale evidence") }
            catch let fail as VeyFault { precondition(fail == .native("memory_changed"),name) }
            await f.check(1,text:"First. ",steps:1,actual:[100])
        }
        for (name,code,count) in [("ordinary","unavailable_continuation",1),("noToken","unavailable_continuation",1),
                                  ("resumeStop","sustained_resume_limit",9),("oversize","context_followup",1)] {
            do { try await launch(name);preconditionFailure("Expected stop") }
            catch let fail as VeyFault { precondition(fail == .native(code),name) }
            await f.check(count,steps:name=="resumeStop" ? 8:0)
        }
        for k in ["low","plain","custom"] {
            try await launch(k,provider:"deepseek")
            await f.check(1,text:"Complete.",actual:[25],caps:[k=="custom" ? 1337:65536])
        }
        try await launch("many",provider:"deepseek")
        await f.check(13,text:"Complete.",actual:Array(repeating:75,count:12)+[25],
                      caps:(0...12).map { 65536 - $0*75 })
        for (name,code) in [("spent","sustained_budget"),("missing","sustained_usage"),("zero","sustained_usage"),
                            ("overCap","sustained_usage"),("inconsistent","sustained_usage")] {
            do { try await launch(name,provider:"deepseek");preconditionFailure("Expected accounting stop") }
            catch let issue as VeyFault { precondition(issue == .native(code),name) }
            await f.check(1,calculations:0)
        }
        try await launch("answerOnly",provider:"deepseek")
        await f.check(1,text:"Complete.",actual:[25],caps:[32769],calculations:0)
        for streamed in [false,true] {
            try await launch("googleUsage",provider:"google",stream:streamed)
            await f.check(3,text:"43.",actual:[24,16384,3],caps:[16384,16384,16360],calculations:2)
        }
        try await launch("combinedCeilings")
        await f.check(73,text:"........\n\nFinished.",steps:8,actual:Array(repeating:3600,count:72)+[2944],
                      caps:(0...72).map { min(65536,262144-$0*3600) },calculations:128)
        print("Combined Messages ceiling: 8 resumptions, 64 batches, 128 tools and 73 receipts passed.")
        do {
            try await Agent.before(.now.advanced(by:.milliseconds(60))) {
                try await Task.sleep(for:.seconds(15))
            }
            preconditionFailure("Missed deadline")
        } catch let issue as VeyFault { precondition(issue == .native("sustained_timeout")) }
        let job=Task { try await launch("stall",provider:"deepseek") }
        try await Task.sleep(for:.milliseconds(100))
        job.cancel()
        do { try await job.value; preconditionFailure("Missed cancellation") } catch is CancellationError {}
        await f.check(1)
        print("Sustained · two real codec resumes, deferred tool commit, replay-safe UTF-8, 12 batches, no forced step, bounded usage, timeout and cancellation passed.")
    }
}
