// SPDX-License-Identifier: MIT
import Foundation

struct AuditFailure: Error { let message: String }

func check(_ ok: Bool, _ label: String) throws {
    guard ok else { throw AuditFailure(message:label) }
}

struct LifecycleLanguage: Decodable, Sendable {
    let id,subject,unrelated,old,changed,echo,partial,clipped,recorded,continuation,overlap: String
}

struct Rule: Decodable {
    let name,owner,peer,fresh: String
}

struct Bank: Decodable {
    let languages: [LifecycleLanguage]
    let states: [Rule]
    let barriers: [String]
}

actor Events {
    var references=[InitialNote]()
    var fired=false, committed=false, late=false
    let barrier:(@Sendable () async throws -> Void)?
    init(_ barrier:(@Sendable () async throws -> Void)?=nil) { self.barrier=barrier }
    func record(_ value: TurnEvent) async {
        switch value {
        case .initialNotes(let items): references += items
        case .notice:
            if let barrier, !fired {
                fired=true
                late = !references.isEmpty
                do { try await barrier(); committed=true } catch { committed=false }
            }
        default: break
        }
    }
    func beforeProjection() -> Bool { fired && committed && !late }
}

struct Capture {
    let packet: Object
    let rows: [Object]
    let bench: ToolBench
    let refs: [InitialNote]
    let bodies: [String]
    var selected: [String] { packet["used_memories"] as? [String] ?? [] }
    var active: String { rows.last?.string("content") ?? "" }
    var past: String { rows.dropLast().map { $0.string("content") }.joined(separator:"\n") }

    func includes(_ key: String) -> Bool { bodies.allSatisfy { $0.contains(key) } }
    func excludes(_ key: String) -> Bool { bodies.allSatisfy { !$0.contains(key) } }
}

let eventTime = 1_782_000_000_000
let families = [
    ("openai", "gpt-6.3-astra"), ("openai-responses","gpt-6.3-astra"), ("anthropic","claude-sonnet-5-6")
]

func inspect(_ db: LocalStore, thread: Conversation, user: Message, memory: Bool=true,
             long: Bool=false, event: Events=Events(), budget: Int=24576) async throws -> Capture {
    let services=families.map { provider,model in
        Service(id:"offline-\(provider)",kind:.chat,provider:provider,
                baseURL:"https://example.invalid/v1",model:model,stream:true,useTools:false)
    }
    var prefs=Preferences()
    prefs.services=services
    prefs.depth=0
    prefs.useMemory=memory
    prefs.useDocuments=false
    prefs.enabledTools=false
    prefs.builtInSearch=false
    prefs.autoRemember=false
    prefs.autoFallback=false
    prefs.singleTimeline=long
    prefs.longID=long ? thread.id:nil
    prefs.retrieveEarlier=true
    prefs.contextBudget=budget
    let agent=Agent(prefs:prefs,store:db,events:{ signal in await event.record(signal) },allow:{ _ in false })
    let turn=UserTurn(conversation:thread,history:[user],research:false,image:nil,mime:nil)
    let (packet,rows,bench)=try await agent.prepare(turn,routes:services)
    try check(rows.last?.string("role")=="user" && rows.last!.string("content").hasSuffix(user.text),"user question")
    try check(packet.integer("estimated_tokens")<=budget && bench.selected.isEmpty,"budget or tools")
    var bodies=[String]()
    for service in services {
        let route=ServiceRoute(id:service.id,provider:service.provider,model:service.model,baseURL:service.baseURL,apiKey:"")
        for stream in [true,false] {
            let request = try ChatTransport.preflight(
                Exchange(),route:route,service:service,system:packet.string("system"),messages:rows,
                tools:[],effort:packet.string("depth"),stream:stream,
                budget:["high","max"].contains(packet.string("depth")) ? 16384 : 8192)
            guard let data=request.httpBody else { throw AuditFailure(message:"missing body") }
            let object=try Native.object(data)
            try check(request.httpMethod=="POST" && object.flag("stream")==stream && object.string("model")==service.model,
                      "provider settings")
            try check(request.value(forHTTPHeaderField:"Authorization")==nil &&
                      request.value(forHTTPHeaderField:"x-api-key")==nil,"credentials")
            let body=try Native.json(object)
            try check(!body.contains("initialNotes") && !body.contains("META_ONLY"),"local metadata")
            bodies.append(body)
        }
    }
    return Capture(packet:packet,rows:rows,bench:bench,refs:await event.references,bodies:bodies)
}

func prompt(_ db: LocalStore, thread: Conversation, question: String, id: String) async throws -> Message {
    let ask=Message(id:id,role:"user",text:question,time:eventTime+1_000_000)
    if !thread.privateMode { try await db.persist(thread,messages:[ask]) }
    return ask
}
