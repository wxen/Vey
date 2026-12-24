// SPDX-License-Identifier: MIT
import Foundation

// The normal bounded-search notice suspends preparation after matching.
// Commit through the real store actor at this deterministic boundary.
func interleave(_ db: LocalStore, sample: LifecycleLanguage, actions: [String]) async throws -> [Object] {
    // Older disabled rows trigger the normal 8,192-row scan limit and cannot be selected.
    for page in 0..<16 {
        let records: [Object]=(0..<512).map { k in
            let id="background-\(page)-\(k)"
            let payload:Object=["id":id,"title":"","text":"Spare craft supplies.","updated":1,"enabled":false,
                                "tags":[String](),"pinned":false,"scope":""]
            return ["id":id,"kind":"memory","stamp":1,"order":1,"origin":"fixture","data":payload]
        }
        _ = try await db.request(["op":"write","records":records])
    }
    var results=[Object]()
    for action in actions {
        let note=Recall(id:"note-"+action,text:sample.old,updated:eventTime,pinned:true)
        try await db.save(note,document:false)
        let thread=Conversation(id:"start-"+action,title:"New thread")
        let user=try await prompt(db,thread:thread,question:sample.unrelated,id:"before-"+action)
        let initial=try await db.matching(false,query:sample.unrelated,thread:thread.id)
        try check(initial.limited && initial.items==[note],"barrier availability")
        let events=Events {
            var change=note
            switch action {
            case "delete": try check(try await db.changeReferencedNote(note,in:thread.id,to:nil),"delete")
            case "restrict":
                change.scope="other"
                change.updated+=1
                try await db.save(change,document:false)
            case "expire","correct","disable":
                if action=="expire" { change.expiresAt = .distantPast }
                if action=="correct" { change.text=sample.changed }
                if action=="disable" { change.enabled=false }
                try check(try await db.changeReferencedNote(note,in:thread.id,to:change),"edit")
            case "unchanged": break
            default: throw AuditFailure(message:"unknown action")
            }
        }
        var first: Capture?
        do { first=try await inspect(db,thread:thread,user:user,event:events) }
        catch VeyFault.native("memory_changed") { first=nil }
        try check(await events.beforeProjection(),"barrier timing")
        let references=await events.references
        if first==nil {
            try check(action != "unchanged" && references.isEmpty,"unexpected cancellation or stale reference")
        }
        let next=Conversation(id:"later-"+action,title:"Later thread")
        let laterUser=try await prompt(db,thread:next,question:sample.unrelated,id:"later-ask-"+action)
        let subsequent=try await inspect(db,thread:next,user:laterUser)
        let expectOld=action=="unchanged", expectNew=action=="correct"
        func valid(_ trial: Capture) -> Bool {
            let wants = expectOld || expectNew
            return (expectOld ? trial.includes("MOONLEAF") : trial.excludes("MOONLEAF")) &&
                (expectNew ? trial.includes("DAYGLOW") : trial.excludes("DAYGLOW")) &&
                trial.refs.map(\.id) == (wants ? [note.id] : []) &&
                trial.selected == (wants ? [note.id] : [])
        }
        let active=try await db.matching(false,query:sample.unrelated,thread:thread.id)
        try check(active.items.map(\.text) == (expectOld ? [sample.old] : expectNew ? [sample.changed] : []),
                  "committed state")
        results.append(["language":sample.id,"action":action,"newTurnMatches":valid(subsequent),
            "inFlightMatches":first.map(valid) ?? true,"cancelled":first==nil,
            "oldBodyCount":first?.bodies.filter { $0.contains("MOONLEAF") }.count ?? 0,
            "newBodyCount":first?.bodies.filter { $0.contains("DAYGLOW") }.count ?? 0,
            "firstReferences":references.count,"laterReferences":subsequent.refs.count,
            "firstBenchCount":first?.bench.memories.count ?? 0])
        try await db.remove("memory",id:note.id)
    }
    return results
}
