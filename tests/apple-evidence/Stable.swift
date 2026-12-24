// SPDX-License-Identifier: MIT
import Foundation

private let primaryID="synthetic-note-source"
private let copyID="synthetic-note-copy"
private let owner=Conversation(id:"owner",title:"Owner")
private let peer=Conversation(id:"peer",title:"Peer")
private let cutoff=Date(timeIntervalSinceReferenceDate: 500_000_000)

private func decoded(_ text: String, finish: String?) throws -> Answer {
    let exchange=try Exchange()
    _=try exchange.run(["op":"request","provider":"openai","model":"gpt-4.1","stream":true,
        "baseURL":"https://example.invalid/v1","scope":"fixture","apiKey":"",
        "messages":[["role":"user","content":"Fixture"]]])
    let stream=try exchange.stream("openai",incremental:false)
    var result=Answer()
    let part:Object=["choices":[["index":0,"delta":["content":text]] as Object]]
    let body="data: " + (try Native.json(part)) + "\r\n\r\n"
    // Exercise arbitrary UTF-8, CRLF and field boundaries using the native SSE parser.
    for byte in body.utf8 { result.add(try stream.push(Data([byte]),end:false)) }
    try check(result.text==text && !result.done,"stream prefix")
    if let finish {
        let packet:Object=["choices":[["index":0,"finish_reason":finish] as Object]]
        let suffix="data: " + (try Native.json(packet)) + "\n\ndata: [DONE]\n\n"
        result.add(try stream.push(Data(suffix.utf8),end:true))
    } else {
        do {
            _ = try stream.push(Data(),end:true)
            throw AuditFailure(message:"missing stream termination")
        } catch VeyFault.native("truncated_stream") {}
    }
    return result
}

private func seed(_ store: LocalStore, _ s: LifecycleLanguage) async throws {
    let note=Recall(id:primaryID,text:s.old,updated:eventTime,pinned:true)
    try await store.save(note,document:false)
    let q=Message(id:"source-user",role:"user",text:s.subject,time:eventTime)
    try await store.persist(owner,messages:[q])
    let input=try await inspect(store,thread:owner,user:q)
    try check(input.refs==[InitialNote(id:primaryID,updated:eventTime)] && input.includes("MOONLEAF"),"seed")
    let whole=try decoded(s.echo,finish:"stop")
    let interrupted=try decoded(s.partial,finish:nil)
    let clipped=try decoded(s.clipped,finish:"length")
    try check(try ChatTransport.completeText(whole)==s.echo,"completion")
    try check(!interrupted.done && clipped.incomplete &&
        (try? ChatTransport.completeText(interrupted))==nil && (try? ChatTransport.completeText(clipped))==nil,
        "partial excluded")
    func response(_ id:String,_ answer:Answer,_ offset:Int) -> Message {
        let ok=answer.done && !answer.incomplete && !answer.refused
        return Message(id:id,role:"assistant",text:answer.text,time:eventTime+offset,
                       notes:["META_ONLY"],complete:ok,usage:"META_ONLY",initialNotes:ok ? input.refs:nil)
    }
    let full=response("complete",whole,1)
    try await store.persist(owner,messages:[
        full,Message(id:"literal",role:"user",text:s.recorded,time:eventTime+2),
        response("interrupted",interrupted,3),Message(id:"context",role:"user",text:s.overlap,time:eventTime+4),
        response("clipped",clipped,5)
    ])
    // Model an explicit copy using independent identifiers. No external export or peer is involved.
    var first=q.portableCopy, second=full.portableCopy
    first.id="copied-user"; second.id="copied-assistant"
    try check(second.initialNotes==nil && second.text==s.echo,"portable text")
    try await store.fork(Conversation(id:"shared-copy",title:"Copied"),messages:[first,second])
}

func transition(_ store: LocalStore, _ sample: LifecycleLanguage, _ state: String) async throws {
    if state=="seed" { try await seed(store,sample); return }
    if state=="copy" {
        let copy=Recall(id:copyID,text:sample.changed,updated:eventTime+999,pinned:true)
        try await store.save(copy,document:false)
        return
    }
    let id=state=="pause-copy" ? copyID:primaryID
    let scope=["delete","expire"].contains(state) ? peer.id:owner.id
    guard let before=try await store.referencedNote(id,in:scope) else { throw AuditFailure(message:"old state") }
    var edit=before
    switch state {
    case "correct": edit.text=sample.changed
    case "disable","pause-copy": edit.enabled=false
    case "restore": edit.enabled=true
    case "restrict","move":
        edit.scope=state=="restrict" ? owner.id:peer.id
        try check(!(try await store.changeReferencedNote(before,in:scope,to:edit)),"cannot widen from reference")
        edit.updated+=1
        try await store.save(edit,document:false)
        let other=state=="restrict" ? peer.id:owner.id
        try check(try await store.referencedNote(id,in:other)==nil,"reassigned scope")
        return
    case "expire": edit.expiresAt=cutoff
    case "delete":
        let prior=try await store.request(["op":"list","kind":"memory","id":primaryID])
        let priorRows=prior.objects("records")
        try check(priorRows.count==1,"merge fixture")
        try check(try await store.changeReferencedNote(before,in:scope,to:nil),"remove")
        let rejected=try await store.request(["op":"merge","records":priorRows])
        try check(rejected.integer("changed")==0,"pre-deletion version cannot win")
        let status=try await store.request(["op":"list","kind":"memory","id":primaryID,"deleted":true])
        let rows=status.objects("records")
        try check(rows.count==1 && rows[0].flag("deleted") && rows[0].object("data").isEmpty,"tombstone")
        try check(!(try await store.changeReferencedNote(before,in:scope,to:before)),"no stale restore")
        return
    default: throw AuditFailure(message:"operation")
    }
    try check(try await store.changeReferencedNote(before,in:scope,to:edit),"update")
    try check(!(try await store.changeReferencedNote(before,in:scope,to:before)),"stale edit")
    guard let after=try await store.referencedNote(id,in:scope) else { throw AuditFailure(message:"edit reload") }
    try check(after.updated>before.updated && after.text==edit.text && after.enabled==edit.enabled,"edited values")
}

private func verifyRow(_ capture: Capture, _ wanted: String, historical: Bool, literal: Bool) throws {
    let ids=wanted.isEmpty ? [] : [wanted=="copy" ? copyID:primaryID]
    try check(capture.selected==ids && capture.refs.map(\.id)==ids && capture.bench.memories.map(\.id)==ids,
              "selection and public references")
    try check(capture.active.contains("MOONLEAF")==((wanted=="old")) &&
              capture.active.contains("DAYGLOW")==(["copy","changed"].contains(wanted)),"active value")
    try check(capture.past.contains("MOONLEAF")==historical && capture.past.contains("GROVEMIST")==literal,
              "visible history source")
    for (marker,present) in [("MOONLEAF",historical || wanted=="old"),("DAYGLOW",wanted=="changed" || wanted=="copy"),
                             ("GROVEMIST",literal),("ROSESHADOW",false),("TIDERIDGE",false),
                             (primaryID,false),(copyID,false),("META_ONLY",false)] {
        try check(present ? capture.includes(marker) : capture.excludes(marker),"serialized content")
        try check(!capture.packet.string("system").contains(marker),"privileged instruction separation")
    }
}

func verifyState(_ store: LocalStore, _ sample: LifecycleLanguage, _ rule: Rule, _ round: String) async throws -> Object {
    let suffix=rule.name+"-"+round
    let loaded=try await store.transcript(owner.id)
    try check(loaded.first { $0.id=="complete" }?.initialNotes==[InitialNote(id:primaryID,updated:eventTime)],
              "preserved public revision")
    try check(loaded.filter { !$0.complete && $0.initialNotes==nil }.count==2,"visible unfinished rows")
    if rule.name=="expire" {
        let old=try await store.matching(false,query:sample.subject,thread:peer.id,at:cutoff.addingTimeInterval(-1))
        let edge=try await store.matching(false,query:sample.subject,thread:peer.id,at:cutoff)
        try check(old.items.map(\.id)==[primaryID] && edge.items.isEmpty,"precise expiry")
    }
    if ["delete","copy","pause-copy"].contains(rule.name) {
        try check(try await store.referencedNote(primaryID,in:peer.id)==nil,"tombstone hidden")
    }
    do {
        _=try await store.recent(thread:peer.id,endingAt:"source-user",budget:4096,includeEarlier:true,query:sample.subject)
        throw AuditFailure(message:"cross-thread history")
    } catch VeyFault.native("unknown_turn") {}
    let contexts:[(Conversation,String,String,Bool)] = [
        (owner,sample.continuation,rule.owner,true),
        (peer,sample.subject,rule.peer,true),
        (Conversation(id:"fresh-"+suffix,title:"Fresh"),sample.subject,rule.fresh,true),
        (Conversation(id:"garden-"+suffix,title:"Other"),sample.unrelated,rule.fresh,true),
        (Conversation(id:"private-"+suffix,title:"Private",privateMode:true),sample.subject,"",true),
        (Conversation(id:"off-"+suffix,title:"Disabled"),sample.subject,"",false),
        (Conversation(id:"shared-copy",title:"Copied"),sample.continuation,"",false),
    ]
    var projections=0,bodies=0
    for (thread,q,expected,memory) in contexts {
        let user=try await prompt(store,thread:thread,question:q,id:"latest-"+thread.id)
        let result=try await inspect(store,thread:thread,user:user,memory:memory,long:true,budget:4096)
        try verifyRow(result,expected,historical:thread.id==owner.id || thread.id=="shared-copy",
                      literal:thread.id==owner.id)
        if let ref=result.refs.first {
            let current=try await store.referencedNote(ref.id,in:thread.id)
            try check(current?.updated==ref.updated && current?.available(in:thread.id)==true,"current revision")
        }
        projections+=1;bodies+=result.bodies.count
    }
    return ["language":sample.id,"state":rule.name,"round":round,"projections":projections,"bodies":bodies]
}

func ordinaryNote(_ db:LocalStore,_ sample:LifecycleLanguage) async throws {
    let subject=Conversation(id:"local",title:"Local")
    let article=Recall(id:primaryID,text:sample.old,updated:eventTime)
    try await db.save(article,document:false)
    for active in [true,false] {
        if !active {
            var changed=article;changed.enabled=false
            try check(try await db.changeReferencedNote(article,in:subject.id,to:changed),"pause ordinary")
        }
        for topic in [true,false] {
            let question=topic ? sample.subject:sample.unrelated
            let thread=Conversation(id:uuid(),title:"Fresh")
            let q=try await prompt(db,thread:thread,question:question,id:uuid())
            let capture=try await inspect(db,thread:thread,user:q)
            try check(active && topic ? capture.includes("MOONLEAF") : capture.excludes("MOONLEAF"),"ordinary recall")
        }
    }
}
