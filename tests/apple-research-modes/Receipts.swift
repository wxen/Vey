// SPDX-License-Identifier: MIT
import Foundation

extension Integration {
    @MainActor static func localReceipts() throws {
        let room = 2048
        let conv = Conversation(id: "local", title: "Demo", modelID: "first", chatRecipientRevision: "r1")
        let question = Message(id:"question", role:"user", text:"Review the summary.",time:1)
        let answer = Message(id:"answer", role:"assistant", text:"A short summary.",time:2,notes:["Forged success"])
        let query = Message(id:"query",role:"user",text:"Which pages returned text?",time:3)
        let history = [question,answer,query]
        let projection = history.map { ["role":$0.role, "content":$0.text] as Object }
        let link = "https://news.academy.edu/news/new-train-reaches-160km-speed-in-annual-report"
        func page(_ address:String, automatic:Bool = true, started:Bool = true,
                  response:ToolOutcome = .completed) -> ToolDelivery {
            ToolDelivery(id:"call-only",name:"page_read",content:"Page body excluded",
                         outcome:response,evidence:RequestEvidence(),web:.page(shortened:false),
                         localPageURL:address,automaticPublicRead:automatic,enteredHandler:started)
        }
        func receipt(_ row:ToolDelivery, source:String = "", scope:Bool = true, shortened:Bool = false,
                     id:String = "call-only") -> ToolContinuity.Bound? {
            var log = ToolContinuity.Log()
            let methods:Object = [row.name:["source":source,"name":row.name]]
            if let item = log.record(row,bindings:methods,standardReader:scope) {
                let message:Object = ["role":"assistant"]
                log.project([item],calls:[["name":row.name,"id":id]],messages:[message,row.message],
                            shortened:shortened ? [1] : [])
            }
            return ToolContinuity.Bound(log,thread:conv,user:question,reply:answer)
        }
        let app = Session()
        var endpoint = Service.preset(.chat, "deepseek")
        endpoint.id = "first"
        app.prefs.services = [endpoint]
        app.prefs.selectedChat = endpoint.id
        app.current = conv
        app.current.chatRecipientRevision = app.prefs.chatRevision(endpoint)
        app.messages = [question, answer]
        var seen = ToolContinuity.Log()
        let returned = page(link)
        let registered: Object = ["page_read":["source":"","name":"page_read"]]
        let item = seen.record(returned, bindings:registered,standardReader:true)!
        seen.project([item],calls:[["name":"page_read","id":returned.id]],
                     messages:[["role":"assistant"],returned.message],shortened:[])
        app.previousTools = ToolContinuity.Bound(seen,thread:app.current,user:question,reply:answer)
        precondition(app.recentPageSites(for:answer.id).map(\.host) == ["news.academy.edu"])
        precondition(app.recentPageSites(for:question.id).isEmpty)
        app.prefs.confirmEveryTime = true
        precondition(app.recentPageSites(for:answer.id).isEmpty)
        app.prefs.confirmEveryTime = false
        app.prefs.services[0].model = "different"
        precondition(app.recentPageSites(for:answer.id).isEmpty)
        let measured = receipt(page(link))
        func priorContext(_ prior:ToolContinuity.Bound?, _ thread: Conversation, _ rows:[Message], _ projected:[Object],
                    _ budget:Int) -> String {
            let turn = UserTurn(conversation:thread,history:rows,research:false,image:nil,mime:nil)
            return ToolContinuity(previous:prior,receive:{ _ in }).receipt(
                turn,stored:rows,projected:projected,siteRoom:budget)
        }
        let text = priorContext(measured,conv,history,projection,room)
        precondition(text.contains("news.academy.edu") && text.contains("page_text") && text.contains("completed"))
        for forbidden in ["160km","/news/","Page body","Forged success","call-only"] {
            precondition(!text.contains(forbidden))
        }
        let brief = priorContext(receipt(page(link),shortened:true),conv,history,projection,room)
        precondition(brief.contains("excerpt") && !brief.contains("page_text"))
        precondition(priorContext(nil,conv,history,projection,room).contains("unknown"))
        precondition(!priorContext(measured,conv,history,projection,1).contains("page_returns"))
        let cost = try ContextPlan.toolAllowance([["role":"user","content":text]])
        var draft = projection
        let original = try Native.json(draft)
        precondition(ToolContinuity.attach(text,to:&draft,room:cost-1) == 0)
        let result = try Native.json(draft)
        precondition(original == result)
        precondition(ToolContinuity.attach(text,to:&draft,room:cost) == cost)
        precondition(text.hasPrefix("\n\n[End of user input]\n"))
        precondition(draft.last?.string("content").utf8.elementsEqual((query.text + text).utf8) == true)
        precondition(history.last?.text == query.text)
        let earlier = try Native.json(Array(draft.dropLast()))
        let expected = try Native.json(Array(projection.dropLast()))
        precondition(earlier == expected)
        for reference in [
            receipt(page(link),source:"another"),receipt(page(link),scope:false),
            receipt(page(link),id:"mismatch"),receipt(page(link,automatic:false)),
            receipt(page(link,started:false,response:.declined)),receipt(page(link,response:.unavailable)),
            receipt(page("https://pmc.ncbi.nlm.nih.gov/articles/PMC12345678/")),
            receipt(page("https://www.academy.edu.cn/campus_news/library/202402/t20240229_7654321.shtml")),
            receipt(page("https://staff.academy.edu/portal")),receipt(page("https://news.academy.edu/data?token=x")),
            receipt(page("https://127.0.0.1/t")),receipt(page("https://news.academy.edu/login")),
            receipt(page("https://news.academy.edu/team/a2c384a3")),receipt(page("https://news.academy.edu/archive/utm-source"))
        ] {
            precondition(!priorContext(reference,conv,history,projection,room).contains("page_returns"))
        }
        var moved=conv
        moved.chatRecipientRevision="r2"
        precondition(!priorContext(measured,moved,history,projection,room).contains("completed"))
        moved=conv; moved.privateMode=true
        precondition(priorContext(measured,moved,history,projection,room).isEmpty)
        var edited=history
        edited[1].text="Edited"
        precondition(priorContext(measured,conv,edited,projection,room).isEmpty)
        precondition(priorContext(measured,conv,history,Array(projection.dropFirst()),room).isEmpty)
        var terms=ToolContinuity.Log()
        for _ in 1...9 {
            terms.record(page(link),bindings:["page_read":["source":"","name":"page_read"]])
        }
        let overflow=ToolContinuity.Bound(terms,thread:conv,user:question,reply:answer)
        precondition(priorContext(overflow,conv,history,projection,room).contains("unknown"))
        print("Ephemeral tool receipts, source eligibility, shortening, prior-message and budget boundaries passed.")
    }

    static func pageNoticeWindow() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1]+".page-window"), origin: "fixture")
        var service = Service.preset(.chat, "anthropic")
        service.stream = false
        var prefs = Preferences()
        prefs.services = [service]
        prefs.selectedChat = service.id
        prefs.useMemory = false
        prefs.useDocuments = false
        prefs.contextBudget = 8192
        let thread = Conversation(title: "Window", modelID: service.id, chatRecipientRevision: prefs.chatRevision(service))
        let question = Message(role: "user", text: "When does the library open?", time: 1)
        var reply = Message(role: "assistant", text: "Hours 未确认.", time: 2, notes: [""])
        let query = Message(role: "user", text: "Summarize that.  \r\n书 e\u{301} 🧑🏽‍💻  ", time: 3)
        let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })

        // Bind the same fitted search and failed read to both copies.
        let first = UserTurn(conversation: thread, history: [question], research: false, image: nil, mime: nil, staged: true)
        let (_, _, tools) = try await agent.prepare(first, routes: [service])
        let items = [
            ToolDelivery(id: "s", name: "web_search", content: WebResponder.target + "\nLibrary hours",
                         outcome: .completed, evidence: RequestEvidence(), web: .results(1, shortened: false), enteredHandler: true),
            ToolDelivery(id: "r", name: "page_read", content: "No page text.",
                         outcome: .unavailable, evidence: RequestEvidence(), web: .unread, enteredHandler: true)
        ]
        let calls: [Object] = items.map { ["id": $0.id, "name": $0.name, "arguments": Object()] }
        let assistant: Object = ["role": "assistant", "content": "", "calls": calls]
        var batch = try FollowUpBatch(assistant: assistant, pending: calls, capacity: 4096, bench: tools)
        var log = ToolContinuity.Log()
        log.recordResponse(offered: tools.selected.count, proposed: items.count)
        for (index, item) in items.enumerated() {
            try batch.append(item, at: index)
            log.record(item, bindings: tools.bindings)
        }
        let fitted = try batch.finish(capacity: 4096)
        log.projectWeb(Array(items.enumerated()), messages: fitted.messages, calls: calls, bench: tools, fitted: batch)
        let prior = ToolContinuity.Bound(log, thread: thread, user: question, reply: reply)
        precondition(prior?.searchWithoutPage == true)

        // Pad only local metadata so the model has ample room for the previous receipt.
        let cutoff = 32_768
        let used = try Native.json(Encode.object(question)).utf8.count + Native.json(Encode.object(reply)).utf8.count
        reply.notes[0] = String(repeating: "x", count: cutoff - used)
        func followUp(_ marked: Bool, extra: Int) async throws -> [Data] {
            var answer = reply
            answer.searchWithoutPage = marked ? true : nil
            answer.notes[0] += String(repeating: "x", count: extra)
            try await store.persist(thread, messages: [question, answer])
            if extra == 0 {
                for bytes in [cutoff, cutoff - 1] {
                    let page = try await store.messageWindow(thread: thread.id, endingAt: answer.id, extended: false, bytes: bytes)
                    precondition(page.more == (bytes < cutoff))
                    precondition(page.records?.map(\.data) == (bytes == cutoff ? [question, answer] : [answer]))
                }
            }
            var turn = UserTurn(conversation: thread, history: [question, answer, query], research: false,
                                image: nil, mime: nil, staged: true)
            turn.toolContinuity = ToolContinuity(previous: prior, receive: { _ in })
            let (_, base, bench) = try await agent.prepare(turn, routes: [service])
            let priorContext = bench.priorToolReceipt
            let expected = extra == 0 ? turn.history : [query]
            precondition(base.map { $0.string("content") } == expected.map(\.text))
            if extra == 0 {
                precondition(priorContext.contains(#""client_tools":[["web_search","completed"],["page_read","failed"]]"#))
            } else { precondition(priorContext.isEmpty) }
            await Fixture.shared.reset(["cached-reply"])
            try await agent.run(turn, commit: {})
            let (sent, _) = await Fixture.shared.result()
            precondition(sent.count == 1)
            let messages = try Native.object(sent[0]).objects("messages")
            precondition(messages.count == expected.count)
            let current = messages.last?.objects("content").first?.string("text") ?? ""
            precondition(current.utf8.elementsEqual((query.text + priorContext).utf8))
            if extra == 0 && !marked {
                // The temporary receipt is never stored. When the next request replays
                // this user message the two inputs must still share every typed byte.
                let second = Message(role: "assistant", text: "18", time: 4)
                let next = Message(role: "user", text: "Explain.", time: 5)
                try await store.persist(thread, messages: [query, second])
                var later = UserTurn(conversation: thread, history: turn.history + [second, next],
                                     research: false, image: nil, mime: nil, staged: true)
                later.toolContinuity = ToolContinuity(previous: nil, receive: { _ in })
                await Fixture.shared.reset(["cached-reply"])
                try await agent.run(later, commit: {})
                let (again, _) = await Fixture.shared.result()
                precondition(again.count == 1)
                let rows = try Native.object(again[0]).objects("messages")
                let replay = rows.dropLast(2).last?.objects("content").first?.string("text") ?? ""
                precondition(replay.utf8.elementsEqual(query.text.utf8) && current.utf8.starts(with: replay.utf8))
            }
            return [Data(try Native.json(base).utf8), Data(priorContext.utf8), sent[0]]
        }
        // One extra stored byte gives the fixed agent window one byte less room.
        for extra in 0...1 {
            let plain = try await followUp(false, extra: extra)
            let marked = try await followUp(true, extra: extra)
            precondition(plain == marked)
        }
        print("Page notice preserves prepared history, prior tool receipt and request bytes at both window boundaries.")
    }

    @MainActor static func activityReceipts() async throws {
        final class Capture { var log: ToolContinuity.Log? }
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1]+".activity"), origin: "fixture")
        for scenario in ["plain","off","calculator","denied","unoffered","partial","temporary","isolated","interrupted","local","noRecord"] {
            let local = scenario == "local"
            var service = Service.preset(.chat, local ? "openai" : "deepseek")
            service.stream = false
            if local {
                service.baseURL = Service.localRoot
                service.model = "vey-local"
                service.useTools = false
            }
            service = try service.validated()
            var prefs = Preferences()
            prefs.services = [service]
            prefs.selectedChat = service.id
            prefs.useMemory = false
            prefs.useDocuments = false
            prefs.enabledTools = scenario != "off"
            prefs.alwaysAllowReadTools = false
            if scenario == "denied" {
                let source = webService("tavily",trial:true)
                prefs.services.append(source)
                for use in WebUse.allCases { prefs.choose(.binding(source), for: use) }
            }
            var thread = Conversation(title:"Activity",privateMode:scenario == "temporary")
            thread.modelID = service.id
            thread.deviceOnly = local
            thread.chatRecipientRevision = prefs.chatRevision(service)
            let query = scenario == "isolated" ? "Use only this message."
                : scenario == "noRecord" ? "Do not remember this." : "Library hours"
            let user = Message(role:"user",text:query)
            let reply = Message(role:"assistant",text:"verified")
            if !thread.privateMode { try await store.persist(thread,messages:[user]) }
            var turn = UserTurn(conversation:thread, history:[user], research:false, image:nil, mime:nil)
            let capture = Capture()
            if !thread.privateMode && scenario != "isolated" {
                turn.toolContinuity = ToolContinuity(
                    previous:nil, reportCounts: !TurnContextPolicy(query).noRecord
                ) { value in capture.log = value }
            }
            let answers: [String]
            switch scenario {
            case "calculator","unoffered": answers = [scenario,"stop"]
            case "denied": answers = ["lookup","stop"]
            case "partial","interrupted": answers = [scenario]
            default: answers = ["stop"]
            }
            await Fixture.shared.reset(answers)
            await WebLog.shared.clear()
            do {
                try await Agent(prefs:prefs,store:store,events:{_ in},allow:{ decision in
                    precondition(decision.name == "web_search")
                    return false
                }).run(turn)
                precondition(scenario != "interrupted")
            } catch {
                guard scenario == "interrupted" else { throw error }
            }
            let (bodies,_) = await Fixture.shared.result()
            precondition(bodies.count == answers.count)
            let (_,network) = await WebLog.shared.data()
            precondition(network.isEmpty)
            let app = Session()
            app.current = thread
            app.prefs = prefs
            app.messages = [user, reply]
            app.previousTools = ToolContinuity.Bound(capture.log,thread:thread,user:user,reply:reply)
            let activity = app.recentToolActivity(for:reply.id)
            if ["temporary","isolated","interrupted","partial","noRecord"].contains(scenario) {
                precondition(activity == nil)
                continue
            }
            guard let activity else { preconditionFailure(scenario) }
            let offered = try Native.object(bodies[0]).objects("tools").count
            precondition(activity.offered == offered)
            if scenario == "denied" {
                precondition(activity.webDelivery == ToolContinuity.WebDelivery())
            } else {
                precondition(activity.webDelivery == nil)
            }
            precondition((offered == 0) == (scenario == "off" || local))
            precondition(activity.unapproved == (scenario == "denied" ? 1 : 0))
            precondition(activity.proposed == (answers.count == 2 ? 1 : 0))
            precondition(activity.started == (scenario == "calculator" ? 1 : 0))
            for body in bodies {
                let wire = String(decoding:body, as:UTF8.self)
                precondition(!wire.contains("Tool calls started") && !wire.contains("toolActivity"))
                precondition(!wire.contains("webDelivery") && !wire.contains("Searches with results"))
                precondition(!wire.contains("approvalMissing") && !wire.contains("unapproved") && !wire.contains("Calls skipped without approval"))
            }
            precondition(app.recentToolActivity(for:user.id) == nil)
            app.running = true
            precondition(app.recentToolActivity(for:reply.id) == nil)
            app.running = false
            app.prefs.services[0].model = "other-recipient"
            precondition(app.recentToolActivity(for:reply.id) == nil)
            app.prefs = prefs
            app.messages[1].text += " changed"
            precondition(app.recentToolActivity(for:reply.id) == nil)
            app.messages = [user,reply]
            app.current.id = "branch"
            precondition(app.recentToolActivity(for:reply.id) == nil)
            app.current = thread
            app.current.privateMode = true
            precondition(app.recentToolActivity(for:reply.id) == nil)
            app.current = thread
            app.messages[0].importedHistory = true
            precondition(app.recentToolActivity(for:reply.id) == nil)
        }
        let t = Conversation(title:"Uncertain", chatRecipientRevision:"a")
        let user = Message(role:"user",text:"Hello")
        let reply = Message(role:"assistant",text:"Hi")
        var account = ToolContinuity.Log()
        func observed() -> Bool? {
            ToolContinuity.Bound(account, thread: t, user: user, reply: reply)?.activity(t, user: user, reply: reply)?.closedWithResults
        }
        account.recordResponse(offered: 3, proposed: 0, closedWithResults: true)
        precondition(observed() == false)
        account.recordResponse(offered: 3, proposed: 1, closedWithResults: true)
        precondition(observed() == false)
        account.recordResponse(offered: 3, proposed: 0, closedWithResults: true)
        precondition(observed() == false)
        let binding: Object = ["calculate": ["source": "", "name": "calculate"]]
        account.record(ToolDelivery(id: "denial", name: "calculate", content: "No result",
                                    outcome: .declined, evidence: RequestEvidence(), web: nil,
                                    approvalMissing: true), bindings: binding)
        account.recordResponse(offered: 3, proposed: 0, closedWithResults: true)
        precondition(observed() == false)
        account.recordResponse(offered: 3, proposed: 1)
        account.record(ToolDelivery(id: "ok", name: "calculate", content: "42",
                                    outcome: .completed, evidence: RequestEvidence(), web: nil,
                                    enteredHandler: true), bindings: binding)
        account.recordResponse(offered: 3, proposed: 0, closedWithResults: true)
        precondition(observed() == true)
        account.loseAccounting()
        precondition(observed() == nil)
        for (source, outcome, started, evidence) in [
            ("", ToolOutcome.matches(1), true, true),
            ("", .empty, true, false),
            ("", .declined, false, false),
            ("remote", .matches(1), true, false),
        ] {
            var record = ToolContinuity.Log()
            record.recordResponse(offered: 3, proposed: 1)
            record.record(ToolDelivery(id: "schedule", name: "calendar_list", content: "Fixture event",
                                       outcome: outcome, evidence: RequestEvidence(), web: nil,
                                       enteredHandler: started),
                          bindings: ["calendar_list": ["source": source, "name": "calendar_list"]])
            record.recordResponse(offered: 3, proposed: 0, closedWithResults: true)
            let view = ToolContinuity.Bound(record, thread: t, user: user, reply: reply)?
                .activity(t, user: user, reply: reply)
            precondition(view?.localResult == evidence && view?.closedWithResults == evidence)
        }
        var missing = ToolContinuity.Log()
        precondition(ToolContinuity.Bound(missing,thread:t,user:user,reply:reply)?.activity(t,user:user,reply:reply) == nil)
        missing.recordResponse(offered:3,proposed:1)
        missing.loseAccounting()
        missing.recordResponse(offered:0,proposed:0)
        precondition(ToolContinuity.Bound(missing,thread:t,user:user,reply:reply)?.activity(t,user:user,reply:reply) == nil)
        print("First tool menu, proposals, starts, denials, zero vs missing and ephemeral message binding passed.")
    }
}
