// SPDX-License-Identifier: MIT
import Foundation

private actor RouteLog {
    var decisions = [Decision]()
    var modelNames = [String]()
    func decide(_ request: Decision, grant: Bool) -> Bool {
        decisions.append(request)
        return grant
    }
    func event(_ value: TurnEvent) {
        if case .route(let name) = value { modelNames.append(name) }
    }
    func read() -> ([Decision], [String]) { (decisions, modelNames) }
}

extension Integration {
    static func contextService(_ name: String, window: Int?, priority: Int) -> Service {
        var s = Service.preset(.chat, "openai")
        s.id = name
        s.name = name
        s.model = name
        s.baseURL = "https://" + name + ".example/v1"
        s.stream = false
        s.useTools = false
        s.contextWindow = window
        s.priority = priority
        return s
    }
    private static func contextSettings(_ routes: [Service], budget: Int = 24576) -> Preferences {
        var p = Preferences()
        p.services = routes
        p.selectedChat = routes[0].id
        p.depth = 2
        p.enabledTools = false
        p.useDocuments = false
        p.useMemory = false
        p.builtInSearch = false
        p.routeLonger = true
        p.contextBudget = budget
        return p
    }

    static func contextChecks() async throws {
        let tiny = contextService("tiny",window:4096,priority:0)
        let exact = contextService("fit",window:8192,priority:3)
        let large = contextService("large",window:1_048_576,priority:4)
        let tooShort = contextService("small",window:5000,priority:1)
        let unknown = contextService("unknown",window:nil,priority:2)
        let ordinary = Preferences()
        precondition(!ordinary.canRouteLonger && ordinary.boundedInput == 24576)
        var restored = contextSettings([tiny,large,unknown,exact,tooShort])
        let encoded = try JSONEncoder().encode(restored)
        let reread = try JSONDecoder().decode(Preferences.self, from: encoded)
        precondition(restored == reread && reread.ordered(.chat)[1].id == tooShort.id)
        precondition(large.totalWindow == 1_048_576 && unknown.totalWindow == 0)
        var official = Service.preset(.chat,"openai-responses")
        official.model = "gpt-4.1"
        precondition(official.totalWindow == 1_047_576)
        official.baseURL = "https://gateway.example/v1"
        precondition(official.totalWindow == 0)
        official.contextWindow = 1_000_000
        precondition(official.totalWindow == 1_000_000)
        official.contextWindow = 9
        precondition((try? official.validated()) == nil)
        var low = try ModelCapacity(tiny,depth:"high")
        precondition(low.reserved == 1024 && low.available(16384) == 3072)
        var explicit = tiny
        explicit.extra = #"{"max_completion_tokens":3700}"#
        low = try ModelCapacity(explicit,depth:"high")
        precondition(low.reserved == 3700 && low.available(16384) == 396)
        let store = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]+".context"),origin:"test")
        let previous = Message(role:"user",text:"EARLY-ANCHOR " + String(repeating:"q",count:13500))
        let answer = Message(role:"assistant",text:"Finished.")
        let active = Message(role:"user",text:"Current message.")
        let chat = Conversation(id:"ctx",title:"Synthetic context",privateMode:true)
        let turn = UserTurn(conversation:chat,history:[previous,answer,active],research:false,image:nil,mime:nil)
        func attempt(_ config: Preferences, _ input: UserTurn, _ expected: [String], _ replies: [String],
                     approval: Bool = true, count: Int, preserved: Bool? = nil, failure: NetworkFault? = nil,
                     cancelled: Bool = false) async throws {
            await Fixture.shared.reset(replies)
            let log = RouteLog()
            let instance = Agent(prefs:config,store:store,events:{ await log.event($0) },
                                 allow:{ await log.decide($0,grant:approval) })
            do {
                try await instance.run(input)
                precondition(failure == nil && !cancelled)
            } catch is CancellationError { precondition(cancelled) }
              catch let fault as NetworkFault { precondition(failure == fault) }
              catch { preconditionFailure("Unexpected error in \(replies) for \(expected): \(error)") }
            let (decisions,names) = await log.read()
            let (raw,_) = await Fixture.shared.result()
            let bodies = try raw.map { try Native.object($0) }
            precondition(bodies.map{$0.string("model")} == expected && decisions.count == count)
            precondition(names == expected || (expected == ["tiny","tiny"] && names == ["tiny"]))
            for decision in decisions {
                precondition(decision.capacityChange && !decision.preview.contains("EARLY-ANCHOR"))
                precondition(!decision.destination.contains("synthetic-online"))
            }
            if let preserved {
                // The prior question may contribute a short opening excerpt even when the turn is omitted.
                let full = bodies.last!.objects("messages").contains {
                    $0.string("role") == "user" && $0.string("content").utf8.elementsEqual(previous.text.utf8)
                }
                precondition(full == preserved, "Unexpected full prior turn on " + expected.joined(separator: ","))
            }
            precondition(config.selectedChat == config.services.first?.id)
        }
        try await attempt(restored,turn,["fit"],["stop"],count:1,preserved:true)
        try await attempt(restored,turn,[],[],approval:false,count:1,cancelled:true)
        restored.routeLonger = false
        try await attempt(restored,turn,["tiny"],["stop"],count:0,preserved:false)
        restored.routeLonger = true
        restored.contextBudget = 2048
        try await attempt(restored,turn,["tiny"],["stop"],count:0,preserved:false)
        restored.contextBudget = 24_576
        restored.services[3].longerCandidate = false
        try await attempt(restored,turn,["large"],["stop"],count:1,preserved:true)
        restored.services[1].enabled = false
        try await attempt(restored,turn,["tiny"],["stop"],count:0,preserved:false)
        var local = exact
        local.baseURL = "http://127.0.0.1:19191/v1"
        try await attempt(contextSettings([tiny,local,large]),turn,["large"],["stop"],count:1)
        try await attempt(contextSettings([local,large]),turn,["fit"],["stop"],count:0)
        try await attempt(contextSettings([unknown,large]),turn,["unknown"],["stop"],count:0)
        var broken = exact
        broken.proxyID = "not-configured"
        try await attempt(contextSettings([tiny,broken,large]),turn,["large"],["stop"],count:1)
        let small = UserTurn(conversation:chat,history:[active],research:false,image:nil,mime:nil)
        let rules = contextSettings([tiny,exact,large])
        try await attempt(rules,small,["tiny"],["stop"],count:0)
        try await attempt(rules,small,["tiny","fit"],["context","stop"],count:1)
        try await attempt(rules,small,["tiny","fit"],["context","context"],count:1,failure:.contextLimit)
        try await attempt(rules,small,["tiny"],["context"],approval:false,count:1,cancelled:true)
        try await attempt(rules,small,["tiny"],["interrupted"],count:0,failure:.response)
        try await attempt(rules,small,["tiny"],["rate"],count:0,failure:.http(429))
        try await attempt(rules,small,["tiny"],["denied"],count:0)
        try await attempt(rules,small,["tiny"],["partial"],count:0)
        try await attempt(rules,turn,["fit"],["context"],count:1,failure:.contextLimit)
        var withTools = rules
        withTools.enabledTools = true
        for i in withTools.services.indices { withTools.services[i].useTools = true }
        let math = UserTurn(conversation:chat,history:[Message(role:"user",text:"Calculate 3 * 6")],
                            research:false,image:nil,mime:nil)
        try await attempt(withTools,math,["tiny","tiny"],["calculator","context"],count:0,failure:.contextLimit)
        // Both a local preflight and a provider context rejection can change
        // the destination. Disclose only the lookup that the new model gets.
        let regular = Conversation(title:"Shared notes")
        let note = Recall(text:"Fixture shelf 492",pinned:true,scope:regular.id)
        try await store.save(note,document:false)
        let history = [Message(role:"user",text:previous.text,time:1),
                       Message(role:"assistant",text:"Acknowledged.",time:2),
                       Message(role:"user",text:"Current request",time:3)]
        try await store.persist(regular,messages:history)
        for afterLimit in [false,true] {
            for lookup in [false,true] {
                var selected = withTools
                selected.useMemory = true
                selected.searchNotesDuringReply = lookup
                let pending = afterLimit ? [Message(role:"user",text:"Can we proceed?")] : history
                let input = UserTurn(conversation:regular,history:pending,research:false,image:nil,mime:nil,
                                     staged:afterLimit)
                await Fixture.shared.reset(afterLimit ? ["context","stop"] : ["stop"])
                let log = RouteLog()
                let runner = Agent(prefs:selected,store:store,events:{_ in},allow:{await log.decide($0,grant:true)})
                try await runner.run(input,commit:{})
                let (reviews,_) = await log.read()
                let (raw,_) = await Fixture.shared.result()
                precondition(reviews.count == 1 && reviews[0].capacityChange && raw.count == (afterLimit ? 2 : 1))
                let text = reviews[0].preview
                precondition(!text.contains(note.text) && text.contains(Decision.noteSearchDisclosure) == lookup)
                let sent = try Native.object(raw.last!)
                let names = sent.objects("tools").map { $0.object("function").string("name") }
                precondition(names.contains("memory_search") == lookup)
                precondition(sent.objects("messages").contains { $0.string("content").contains(note.text) })
            }
        }
        print("Both context handoff paths preserved initial notes and the exact later search choice.")
        let issue = Data(#"{"error":{"code":"context_length_exceeded"}}"#.utf8)
        for code in [400,401,402,403,407,413,422,429,500] {
            precondition(Wire.isContextRejection(status:code,data:issue) == [400,422].contains(code))
        }
        for item in [#"{"error":{"code":"quota_exceeded"}}"#, #"{"error":{"message":"context issue"}}"#,
                     #"{"error":{"code":"max_output_tokens"}}"#, "missing"] {
            precondition(!Wire.isContextRejection(status:400,data:Data(item.utf8)))
        }
        precondition(!Wire.isContextRejection(status:400,data:Data(count:32769)))
        print("Twenty context routing scenarios, caps, legacy settings and bounded rejection parsing passed")
        try await millionTokens(store:store)
    }

    private static func millionTokens(store: LocalStore) async throws {
        let primary = contextService("normal",window:262144,priority:0)
        let short = contextService("million",window:1_000_000,priority:1)
        let winner = contextService("long",window:1_048_576,priority:2)
        let prefs = contextSettings([primary,short,winner],budget:1_000_000)
        let thread = Conversation(id:"million",title:"Synthetic history")
        let ascii = String(repeating:"a",count:2500)
        let mixed = String(repeating:"本地資料と記録",count:11)
        var rows = (0..<1000).map { index in
            Message(id:"m-\(index)",role:index.isMultiple(of:2) ? "user" : "assistant",
                    text:"MARK-\(index)- " + ascii + mixed,time:1000+index)
        }
        rows.append(Message(id:"current",role:"user",text:"Retrieve the midpoint.",time:3000))
        func size() throws -> Int {
            let packet = try Native.agent([
                "op":"context_route","stable_prefix":true,"depth":"medium","budget":1_000_000,"routes":[["id":"test","window":0,"reserve":0] as Object],
                "messages":rows.map { ["role":$0.role,"content":$0.text] },
            ])
            return packet.integer("estimated")
        }
        let before = try size()
        precondition(before < 1_000_000 && before > 900_000)
        rows[0].text += String(repeating:"a",count:3*(1_000_000-before))
        let total = try size()
        precondition(total == 1_000_000)
        for start in stride(from:0,to:rows.count,by:40) {
            try await store.persist(thread,messages:Array(rows[start..<min(rows.count,start+40)]))
        }
        let loaded = try await store.recent(thread:thread.id,endingAt:"current",budget:1_000_000,includeEarlier:false,query:"")
        precondition(loaded.rows.count == rows.count && !loaded.truncated && loaded.rows[500].text == rows[500].text)
        let log = RouteLog()
        let agent = Agent(prefs:prefs,store:store,events:{ await log.event($0) },
                          allow:{ await log.decide($0,grant:true) })
        let turn = UserTurn(conversation:thread,history:[rows.last!],research:false,image:nil,mime:nil)
        await Fixture.shared.reset(["stop"])
        let start = ProcessInfo.processInfo.systemUptime
        try await agent.run(turn)
        let elapsed = Int(1000*(ProcessInfo.processInfo.systemUptime-start))
        let (packets,_) = await Fixture.shared.result()
        let (choices,models) = await log.read()
        precondition(packets.count == 1 && choices.count == 1 && models == ["long"])
        let request = try Native.object(packets[0])
        let messages = request.objects("messages").filter { $0.string("role") != "system" && $0.string("role") != "developer" }
        precondition(messages.count == rows.count && request.integer("max_completion_tokens") == 8192)
        for (sent,row) in zip(messages,rows) {
            precondition(sent.string("role") == row.role && sent.string("content").utf8.elementsEqual(row.text.utf8))
        }
        print("Verified",total,"estimated input tokens,",messages.count,"messages, all text bytes match. Request bytes",packets[0].count,"host ms",elapsed)
    }
}

extension Integration {
    /// Commit rechecks the question after asynchronous preflight. A late
    /// keyboard update must never send a different byte sequence.
    @MainActor static func stagedDraftChecks() async throws {
        let service = contextService("ordinary", window: 32_768, priority: 0)
        let cases = [
            ("Check this.", "Check this.", true),
            ("Check this.", "Check this. ", true),
            (" Check this. ", "Check this.", true),
            ("もう一度", "もう一度\n", true),
            ("选 A", "选A", false),
            ("Keep it", "Keep them", false),
            ("Cafe\u{301}", "Café", false),
            ("Don’t remove", "", false),
        ]
        for (original, edited, expectedSend) in cases {
            let app = Session()
            app.prefs = contextSettings([service])
            app.current = Conversation(id: "change-" + uuid(), title: "")
            app.draft = original
            app.send()
            guard let stage = app.pendingPrompt, app.delivery == nil else { preconditionFailure("Ordinary text") }
            app.running = true
            let agent = Agent(prefs: app.prefs, store: app.store, events: { _ in }, allow: { _ in false })
            let turn = UserTurn(conversation: stage.thread, history: [stage.user], research: false,
                                image: nil, mime: nil, staged: true)
            await Fixture.shared.reset(expectedSend ? ["stop"] : [])
            do {
                try await agent.run(turn) { @MainActor in
                    app.draft = edited
                    try await app.commitPrompt(stage.id)
                }
                precondition(expectedSend && app.draft.isEmpty && !app.draftChangedBeforeSend)
            } catch is CancellationError {
                precondition(!expectedSend && app.discardPending(stage.id))
                precondition(app.draftChangedBeforeSend && app.draft.utf8.elementsEqual(edited.utf8))
                app.draft += "!"
                precondition(!app.draftChangedBeforeSend)
            }
            let (sent, _) = await Fixture.shared.result()
            let rows = try await app.store.request(["op":"list", "kind":"message", "parent":stage.thread.id])
            precondition(sent.count == (expectedSend ? 1 : 0))
            precondition(rows.objects("records").count == sent.count && app.messages.count == sent.count)
            if let body = sent.first {
                let request = try Native.object(body)
                let text = request.objects("messages").last!.string("content")
                precondition(text.utf8.elementsEqual(edited.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
            }
        }
        for situation in ["private", "strict", "file"] {
            let app = Session()
            app.prefs = contextSettings([service])
            app.prefs.confirmEveryTime = situation == "strict"
            app.current = Conversation(id: "review-" + uuid(), title: "", privateMode: situation == "private")
            app.draft = "Approved question"
            if situation == "file" { app.attachment = Attachment(name: "piece.txt", text: "Reviewed sample") }
            app.send()
            guard let review = app.delivery else { preconditionFailure("Missing review") }
            app.approve(review, remember: false)
            let pending = app.pendingPrompt!
            precondition(pending.matchesDraft(app.draft) && !pending.matchesDraft(app.draft + " "))
        }
        print("Staged keyboard updates, Unicode byte identity, review boundaries and retained drafts passed.")
    }

    @MainActor static func stagedContextChecks() async throws {
        let primary = contextService("small",window:4096,priority:0)
        var larger = contextService("roomier",window:32768,priority:1)
        larger.baseURL = "https://roomier.example:8443/v1"
        for grant in [false,true] {
            let app = Session()
            app.prefs = contextSettings([primary,larger])
            app.current = Conversation(id:"staged-" + uuid(),title:"Existing chat")
            let original = app.current
            app.messages = [Message(role:"user",text:String(repeating:"P", count:14500),time:1),
                            Message(role:"assistant",text:"Acknowledged",time:2)]
            try await app.store.persist(original,messages:app.messages)
            app.draft = "Keep this editable draft."
            app.attachment = Attachment(name:"draft.txt",text:"Also keep this attachment.")
            let frozen = app.attachment?.id
            app.send()
            let delivery = app.delivery!
            app.approve(delivery,remember:false)
            let stage = app.pendingPrompt!
            let id = stage.id
            app.running = true
            precondition(app.messages.count == 2 && app.current == original && app.attachment?.id == frozen)
            let turn = UserTurn(conversation:stage.thread,history:app.messages + [stage.user],research:false,
                                image:nil,mime:nil,staged:true)
            let store = app.store
            let decisions = RouteLog()
            let agent = Agent(prefs:app.prefs,store:store,events:{await decisions.event($0)},
                              allow:{await decisions.decide($0,grant:grant)})
            await Fixture.shared.reset(grant ? ["stop"] : [])
            do {
                try await agent.run(turn) { try await app.commitPrompt(id) }
                precondition(grant)
            } catch is CancellationError {
                precondition(!grant && app.discardPending(id))
            }
            let prior = try await store.request(["op":"list","kind":"message","parent":original.id,"limit":30])
            let stored = prior.objects("records")
            let (prompts,names) = await decisions.read()
            let (requests,_) = await Fixture.shared.result()
            precondition(prompts.count == 1 && prompts[0].destination.contains("roomier.example:8443"))
            precondition(app.prefs.selectedChat == primary.id && app.pendingPrompt == nil)
            if grant {
                precondition(stored.count == 3 && app.messages.count == 3 && app.draft.isEmpty && app.attachment == nil)
                precondition(names == [larger.title] && requests.count == 1)
            } else {
                precondition(stored.count == 2 && app.messages.count == 2 && app.current == original)
                precondition(!stored.contains { $0.string("id") == stage.user.id })
                precondition(app.draft == "Keep this editable draft." && app.attachment?.id == frozen)
                precondition(names.isEmpty && requests.isEmpty)
            }
        }
        print("Declining the capacity change preserved draft, file and SQLite history. One approval wrote one user message.")
    }

    static func capacityEdges() async throws {
        let db = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]+".edges"),origin:"capacity")
        let chat = Conversation(id:"edges",title:"Bounded",privateMode:true)
        let primary = contextService("small",window:65536,priority:0)
        let secondary = contextService("wider",window:131072,priority:1)
        var preferences = contextSettings([primary,secondary],budget:131072)
        preferences.depth = 0
        let turn = UserTurn(conversation:chat,history:[
            Message(role:"user",text:String(repeating:"x",count:153000)),
            Message(role:"assistant",text:"Next."),
            Message(role:"user",text:"Read it.",filename:"brief.txt",attachmentExcerpt:String(repeating:"p",count:6900)),
        ],research:false,image:nil,mime:nil)
        let log = RouteLog()
        let agent = Agent(prefs:preferences,store:db,events:{await log.event($0)},allow:{await log.decide($0,grant:true)})
        await Fixture.shared.reset(["stop"])
        try await agent.run(turn)
        let (decisions,routes) = await log.read()
        let (calls,_) = await Fixture.shared.result()
        let body = try Native.object(calls[0])
        precondition(decisions.count == 1 && routes == ["wider"] && body.integer("max_completion_tokens")==16384)
        let tiny = contextService("short",window:4096,priority:0)
        var bad = Service.preset(.chat,"openai")
        bad.model = "gpt-6.3-astra"
        bad.contextWindow = 1_050_000
        var valid = Service.preset(.chat,"openai-responses")
        valid.model = "gpt-6.3-astra"
        var allow = contextSettings([tiny,bad,valid])
        allow.enabledTools = true
        let schema = try Native.tools(["op":"catalog"]).objects("tools").filter{$0.string("name")=="calculate"}
        var toolChat = tiny
        toolChat.useTools = true
        let model = try ModelCapacity(toolChat,depth:"medium",schemas:schema)
        let compatible = ContextPlan.alternatives([toolChat,bad,valid],primary:model,depth:"medium",
            preferences:allow,turn:turn,schemas:schema)
        precondition(compatible.map{$0.service.id} == [valid.id])
        let notes = Conversation(id:"with-notes",title:"Known")
        let prompt = Message(role:"user",text:"Explain quartz.",time:3)
        var old = Message(role:"user",text:"initial",time:1)
        let reply = Message(role:"assistant",text:"Known.",time:2)
        let roles = [old,reply,prompt].map{["role":$0.role,"content":$0.text]}
        let baseline = try Native.agent(["op":"prepare","messages":roles,"depth":"medium","budget":8192])
        old.text += String(repeating:"q",count:(2960-baseline.integer("estimated_tokens"))*3)
        try await db.persist(notes,messages:[old,reply,prompt])
        let note = Recall(title:"Quartz",text:"Quartz " + String(repeating:"quartz ",count:140),pinned:true)
        try await db.save(note,document:false)
        let noAttach = UserTurn(conversation:notes,history:[prompt],research:false,image:nil,mime:nil)
        for enabled in [false,true] {
            var prefs = contextSettings([tiny,secondary])
            prefs.useMemory = enabled
            let a = Agent(prefs:prefs,store:db,events:{ _ in },allow:{ _ in true })
            let (prep,_,bench) = try await a.prepare(noAttach,routes:[tiny,secondary])
            precondition(bench.contextPlan?.switched == enabled && prep.integer("omitted_messages")==0)
        }
        var narrow = Service.preset(.chat,"deepseek")
        narrow.contextWindow = 1024
        let worker = try ResearchWorkerReceipt(.standard,for:narrow)
        precondition(worker.requestedOutput == 256 && worker.limit == 256 && !worker.choices.contains(.extended))
        let room = try worker.inputBudget(4096)
        precondition(room==768 && (try? ResearchWorkerReceipt(.extended,for:narrow))==nil)
        narrow.extra = #"{"max_tokens":1000}"#
        let custom = try ResearchWorkerReceipt(.standard,for:narrow)
        precondition((try? custom.inputBudget(4096))==nil)
        print("Attachment effort, tool compatibility, note pressure, and research ceilings passed.")
    }
}
