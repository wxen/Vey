// SPDX-License-Identifier: MIT
import Foundation

// The executable excludes the application Keychain implementation.
enum Vault {
    static func read(_ key: String) throws -> String { throw AuditFailure(message:"unexpected key lookup") }
}

enum Stage: String, CaseIterable {
    case route, research, calculate, lookup, beforeLookup, fallback, after
    case documentLookup, beforeDocument, researchDoc, researchBefore, attachmentOnly
    var usesLookup: Bool { [.lookup,.beforeLookup,.documentLookup,.beforeDocument].contains(self) }
    var usesTool: Bool { usesLookup || self == .calculate }
    var savedFile: Bool { [.documentLookup,.beforeDocument,.researchDoc,.researchBefore].contains(self) }
    var isResearch: Bool { [.research,.researchDoc,.researchBefore,.attachmentOnly].contains(self) }
    var beforeRead: Bool { self == .beforeLookup || self == .beforeDocument }
}

actor Change {
    let store: LocalStore
    let item: Recall
    let action: String
    let sample: LifecycleLanguage
    let stage: Stage
    var happened=false
    var succeeded=false
    init(_ db: LocalStore,_ note: Recall,_ operation: String,_ fixture: LifecycleLanguage,_ stage: Stage) {
        store=db; item=note; action=operation; sample=fixture; self.stage=stage
    }
    func event(_ event: TurnEvent) async {
        switch event {
        case .route where stage == .route: await commit()
        case .review where [.lookup,.calculate,.documentLookup].contains(stage): await commit()
        case .phase where stage == .researchBefore || stage == .attachmentOnly: await commit()
        default: break
        }
    }
    func commit() async {
        guard !happened else { return }
        happened=true
        do {
            var replacement=item
            if stage.savedFile {
                switch action {
                case "delete": try await store.remove("document",id:item.id)
                case "unchanged": break
                default:
                    if action=="restrict" { replacement.scope="elsewhere" }
                    if action=="expire" { replacement.expiresAt = .distantPast }
                    if action=="disable" { replacement.enabled=false }
                    if action=="correct" { replacement.text=sample.changed }
                    replacement.updated+=1
                    try await store.save(replacement,document:true)
                }
                succeeded=true
                return
            }
            switch action {
            case "delete": succeeded=try await store.changeReferencedNote(item,in:"fresh",to:nil)
            case "restrict":
                replacement.scope="elsewhere"; replacement.updated+=1
                try await store.save(replacement,document:false)
                succeeded=true
            case "disable","correct","expire":
                if action=="expire" { replacement.expiresAt = .distantPast }
                if action=="correct" { replacement.text=sample.changed }
                if action=="disable" { replacement.enabled=false }
                succeeded=try await store.changeReferencedNote(item,in:"fresh",to:replacement)
            case "unchanged": succeeded=true
            default: break
            }
        } catch { succeeded=false }
    }
}

struct Arrival: Codable {
    let afterChange, old, corrected, toolResult: Bool
}

// Only the network handoff is substituted. All packets pass through the real serializers.
actor FixtureTransport {
    static let shared=FixtureTransport()
    var change: Change?
    var arrivals=[Arrival]()
    func reset(_ change: Change?) { self.change=change; arrivals=[] }

    func receive(_ request: URLRequest, route: ServiceRoute,
                 emit: (Data) async throws -> Void) async throws -> HTTPURLResponse {
        guard let change, let url=request.url, url.host=="example.invalid",
              route.apiKey.isEmpty, route.proxyURL==nil, let data=request.httpBody else {
            throw AuditFailure(message:"unexpected transport")
        }
        let packet=try Native.object(data), body=try Native.json(packet)
        let last=packet.objects("messages").last
        let stage=change.stage
        let committed=await change.succeeded
        let first=arrivals.isEmpty
        #if CHECK_HANDOFF
        if stage != .attachmentOnly && (body.contains("MOONLEAF") || body.contains("DAYGLOW")) {
            try check(route.beforeResume != nil,"evidence callback missing at transport handoff")
        }
        #endif
        arrivals.append(Arrival(afterChange:committed,old:body.contains("MOONLEAF"),
            corrected:body.contains("DAYGLOW"),toolResult:last?.string("role")=="tool"))
        if first && [.research,.fallback,.after,.beforeLookup,.beforeDocument,.researchDoc].contains(stage) {
            await change.commit()
        }
        func response(_ status:Int) -> HTTPURLResponse {
            HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:[:])!
        }
        if first && stage == .fallback { return response(429) }
        if !packet.flag("stream") {
            try check(first && stage.isResearch,"expected one worker")
            let choice:Object=["index":0,"message":["role":"assistant","content":"Synthetic report."],
                               "finish_reason":"stop"]
            try await emit(Data(try Native.json(["choices":[choice]]).utf8))
            return response(200)
        }
        var delta:Object=["content":"Synthetic completion."]
        var reason="stop"
        if first && stage.usesTool {
            let name=stage.savedFile ? "document_find" : stage.usesLookup ? "memory_search" : "calculate"
            let args=stage.usesLookup ? ["query":change.sample.subject] : ["expression":"6 * 7"]
            let descriptor:Object=["name":name,"arguments":try Native.json(args)]
            let call:Object=["index":0,"type":"function","id":"request-local","function":descriptor]
            delta=["tool_calls":[call]]
            reason="tool_calls"
        }
        let choice:Object=["index":0,"delta":delta,"finish_reason":reason]
        let line=try Native.json(["choices":[choice]])
        try await emit(Data(("data: "+line+"\n\ndata: [DONE]\n\n").utf8))
        return response(200)
    }
}

func dispatch(_ store: LocalStore, _ sample: LifecycleLanguage, _ stage: Stage, _ action: String) async throws -> Object {
    var prefs=Preferences()
    var service=Service(id:"demo",name:"Synthetic",kind:.chat,provider:"openai",
        baseURL:"https://example.invalid/v1",model:"gpt-4.1",stream:true,useTools:stage.usesTool)
    prefs.services=[service]
    if stage == .fallback {
        service.id="secondary"; service.name="Second"; service.priority=1
        prefs.services.append(service)
        prefs.autoFallback=true
    }
    prefs.useMemory = !stage.savedFile && stage != .attachmentOnly
    prefs.useDocuments=stage.savedFile
    prefs.enabledTools=stage.usesTool
    prefs.builtInSearch=false
    // A display title can be clipped precisely on a space before evidence normalization.
    let title = sample.id=="ja" ? String(repeating:"x",count:255)+" caption" : "Local craft"
    let note=Recall(id:"note-source",title:title,text:sample.old,updated:eventTime,pinned:!stage.usesLookup)
    try await store.save(note,document:stage.savedFile)
    let thread=Conversation(id:"fresh",title:"Fresh")
    let q = stage.usesLookup ? (stage.savedFile ? "document_find" : "memory_search")
        : stage == .calculate ? "6 * 7" : stage.savedFile ? sample.subject : sample.unrelated
    var ask=try await prompt(store,thread:thread,question:q,id:"query")
    if stage == .attachmentOnly {
        ask.attachmentExcerpt=sample.old
        ask.filename="Paper"
        try await store.persist(thread,messages:[ask])
    }
    let change=Change(store,note,action,sample,stage)
    await FixtureTransport.shared.reset(change)
    var turn=UserTurn(conversation:thread,history:[ask],research:stage.isResearch,image:nil,mime:nil)
    turn.researchPlan.count=1
    turn.researchPlan.search=false
    turn.researchPlan.knowledge=stage.savedFile
    let agent=Agent(prefs:prefs,store:store,events:{ e in await change.event(e) },allow:{ _ in false })
    var cancelled=false
    do { try await agent.run(turn) }
    catch is CancellationError { cancelled=true }
    catch VeyFault.native("memory_changed") { cancelled=true }
    let arrivals=await FixtureTransport.shared.arrivals
    await FixtureTransport.shared.reset(nil)
    try check(await change.succeeded,"mutation did not commit at "+stage.rawValue)
    let before=arrivals.filter { !$0.afterChange }, after=arrivals.filter { $0.afterChange }
    let preHasOld = stage != .research && !stage.usesLookup
    let unanswered = [.route,.researchBefore,.attachmentOnly].contains(stage)
    try check(before.count==(unanswered ? 0 : 1),"handoff count "+stage.rawValue)
    try check(before.allSatisfy { $0.old==preHasOld && !$0.corrected },"pre-change source "+stage.rawValue)
    if stage == .research { try check(!before[0].old,"worker received private note") }
    if stage == .after {
        try check(before.count==1 && before[0].old && after.isEmpty,"post-handoff control")
    } else if stage == .attachmentOnly {
        try check(!cancelled && after.count==2 && after.allSatisfy(\.old),"explicit attachment")
    } else if stage == .researchBefore {
        try check(after.count==2 || (cancelled && after.isEmpty),"pre-worker guard")
    } else if action=="unchanged" || stage.beforeRead {
        try check(!cancelled && after.count==1,"unexpected interruption")
    } else {
        try check(after.count==1 || (cancelled && after.isEmpty),"ambiguous outcome")
    }
    if stage.usesTool && !after.isEmpty {
        try check(after.allSatisfy(\.toolResult),"tool result missing")
    }
    let correct=stage == .attachmentOnly || (after.allSatisfy {
        $0.old==(action=="unchanged") && $0.corrected==(action=="correct")
    } && !(cancelled && action=="unchanged"))
    return ["stage":stage.rawValue,"language":sample.id,"action":action,"pre":before.count,
        "post":after.count, "preOld":before.filter(\.old).count,"postOld":after.filter(\.old).count,
        "postNew":after.filter(\.corrected).count,"cancelled":cancelled,"matches":correct]
}
