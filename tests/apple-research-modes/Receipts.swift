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
        func header(_ prior:ToolContinuity.Bound?, _ thread: Conversation, _ rows:[Message], _ projected:[Object],
                    _ budget:Int) -> String {
            let turn = UserTurn(conversation:thread,history:rows,research:false,image:nil,mime:nil)
            return ToolContinuity(previous:prior,receive:{ _ in }).header(
                turn,stored:rows,projected:projected,siteRoom:budget)
        }
        let text = header(measured,conv,history,projection,room)
        precondition(text.contains("news.academy.edu") && text.contains("page_text") && text.contains("completed"))
        for forbidden in ["160km","/news/","Page body","Forged success","call-only"] {
            precondition(!text.contains(forbidden))
        }
        let brief = header(receipt(page(link),shortened:true),conv,history,projection,room)
        precondition(brief.contains("excerpt") && !brief.contains("page_text"))
        precondition(header(nil,conv,history,projection,room).contains("unknown"))
        precondition(!header(measured,conv,history,projection,1).contains("page_returns"))
        let cost = try ContextPlan.toolAllowance([["role":"user","content":text]])
        var draft = projection
        let original = try Native.json(draft)
        precondition(ToolContinuity.attach(text,to:&draft,room:cost-1) == 0)
        let result = try Native.json(draft)
        precondition(original == result)
        precondition(ToolContinuity.attach(text,to:&draft,room:cost) == cost)
        precondition(draft.last?.string("content") == text + query.text && history.last?.text == query.text)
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
            precondition(!header(reference,conv,history,projection,room).contains("page_returns"))
        }
        var moved=conv
        moved.chatRecipientRevision="r2"
        precondition(!header(measured,moved,history,projection,room).contains("completed"))
        moved=conv; moved.privateMode=true
        precondition(header(measured,moved,history,projection,room).isEmpty)
        var edited=history
        edited[1].text="Edited"
        precondition(header(measured,conv,edited,projection,room).isEmpty)
        precondition(header(measured,conv,history,Array(projection.dropFirst()),room).isEmpty)
        var terms=ToolContinuity.Log()
        for _ in 1...9 {
            terms.record(page(link),bindings:["page_read":["source":"","name":"page_read"]])
        }
        let overflow=ToolContinuity.Bound(terms,thread:conv,user:question,reply:answer)
        precondition(header(overflow,conv,history,projection,room).contains("unknown"))
        print("Ephemeral tool receipts, source eligibility, shortening, prior-message and budget boundaries passed.")
    }
}
