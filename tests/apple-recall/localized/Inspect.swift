// SPDX-License-Identifier: MIT
// Retrieval only. The app host never starts the model, research, network or tool loop.
import Foundation

@main struct InspectRecall {
    static let time = 1_750_000_000_000

    static func requests(_ test: Object, seen: Bool) -> [(String,String)] {
        let q = test.string("question")
        var inputs = [("original",q)]
        guard seen, ["H03","H08","H17"].contains(test.string("id")), let split=q.firstIndex(of:"？") else {
            return inputs
        }
        let fallback = "記載がなければ UNKNOWN とだけ答えてください。"
        precondition(q.hasSuffix(fallback))
        let first=String(q[...split])
        inputs.append(("lowercase",q.replacingOccurrences(of:"UNKNOWN",with:"unknown")))
        inputs.append(("space",q.replacingOccurrences(of:" UNKNOWN",with:"UNKNOWN")))
        inputs.append(("brackets",q.replacingOccurrences(of:"『",with:"").replacingOccurrences(of:"』",with:"")))
        inputs.append(("recognized",q.replacingOccurrences(of:"記載がなければ",with:"不明なら")))
        inputs.append(("noFallback",String(q.dropLast(fallback.count))))
        inputs.append(("fallbackOnly",first+fallback))
        inputs.append(("plain",first))
        return inputs
    }

    static func runCase(_ test: Object, file: URL) async throws -> [Object] {
        let store=LocalStore(at:file,origin:"fixture")
        let thread=Conversation(id:"current",title:"Offline")
        let seen = test["notes"] is [String]
        let notes: [Object]
        if let raw=test["notes"] as? [String] { notes=raw.map { ["text":$0] } }
        else { notes=test.objects("notes") }
        let rows=notes.enumerated().map { i,n in
            Recall(id:String(format:"n%03d",i),text:n.string("text"),updated:time+i,
                   pinned:n.flag("pinned"),enabled:n["enabled"] as? Bool ?? true,
                   scope:n.string("scope"),expiresAt:n.flag("expired") ? .distantPast : nil)
        }
        for row in rows { try await store.save(row,document:false) }
        let ids=Dictionary(uniqueKeysWithValues:rows.enumerated().map { ($1.id,$0) })
        func indexes(_ list:[String])->[Int] {
            list.map { ids[$0]! }
        }
        var preferences=Preferences()
        let descriptor=Service(id:"demo",kind:.chat,provider:"openai",model:"vey-local",stream:false,useTools:false)
        preferences.services=[descriptor]
        preferences.useMemory=true
        preferences.useDocuments=false
        preferences.enabledTools=false
        preferences.autoFallback=false
        preferences.builtInSearch=false
        preferences.depth=0
        precondition(preferences.contextBudget==24576)
        let agent=Agent(prefs:preferences,store:store,events:{_ in},allow:{_ in false})
        var results=[Object]()
        for (n,pair) in requests(test,seen:seen).enumerated() {
            let (variant,q)=pair
            let ask=Message(id:"ask",role:"user",text:q,time:time+1_000+n)
            try await store.persist(thread,messages:[ask])
            let input=UserTurn(conversation:thread,history:[ask],research:false,image:nil,mime:nil)
            var firstMS=0.0, elapsed=[Double](), used=[Int](), estimate=0
            for rep in 0...3 {
                let start=ProcessInfo.processInfo.systemUptime
                let (prep,messages,bench)=try await agent.prepare(input,routes:preferences.ordered(.chat))
                let duration=(ProcessInfo.processInfo.systemUptime-start)*1_000
                let active=indexes(prep["used_memories"] as? [String] ?? [])
                if rep==0 { firstMS=duration;used=active }
                else { precondition(used==active);elapsed.append(duration) }
                estimate=prep.integer("estimated_tokens")
                precondition(estimate<=preferences.contextBudget && prep.integer("omitted_messages")==0)
                precondition(bench.selected.isEmpty && bench.documents.isEmpty)
                precondition(messages.count==1 && messages[0].string("role")=="user")
                let body=messages[0].string("content")
                if used.isEmpty { precondition(body.utf8.elementsEqual(q.utf8)) }
                else {
                    let suffix="\n\nRequest\n"+q
                    precondition(body.hasPrefix("Notes\n") && body.utf8.suffix(suffix.utf8.count).elementsEqual(suffix.utf8))
                    let packet=try Native.object(Data(body.dropFirst(6).dropLast(suffix.count).utf8))
                    precondition((packet["memories"] as? [String])==used.map { rows[$0].text })
                }
                precondition(rows.allSatisfy { !prep.string("system").contains($0.text) })
            }
            let topic=try Native.agent(["op":"topic","query":q,"topics":[Object]()])
            let pool=try await store.matching(false,query:q,thread:thread.id)
            let records=try pool.items.map { try Encode.object($0) }
            func rank(_ mode:String) throws -> [Int] {
                let outcome=try Native.agent(["op":"retrieve","query":q,"memories":records,"scope":thread.id,
                    "memory_mode":mode,"memory_limit":64])
                return indexes(outcome["used_memories"] as? [String] ?? [])
            }
            let shortlist=indexes(pool.items.map(\.id))
            let balanced=try rank("balanced"),precise=try rank("precise"),broad=try rank("broad")
            let blocked=Set(test["blocked"] as? [Int] ?? [])
            precondition(blocked.isDisjoint(with:shortlist+balanced+precise+broad+used))
            results.append(["id":test.string("id"),"variant":variant,"first":shortlist,"balanced":balanced,
                "precise":precise,"broad":broad,"used":used,"limited":pool.limited,
                "estimated":estimate,"first_ms":firstMS,"warm_ms":elapsed.sorted()[1],
                "keywords":topic["keywords"] as? [String] ?? []])
        }
        return results
    }

    static func main() async throws {
        let path=URL(fileURLWithPath:CommandLine.arguments[1])
        let dir=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let cases=try Native.object(Data(contentsOf:path)).objects("cases")
        var answer=[Object]()
        for test in cases {
            let folder=dir.appendingPathComponent(uuid())
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            answer+=try await runCase(test,file:folder.appendingPathComponent("notes.sqlite"))
            try FileManager.default.removeItem(at:folder)
        }
        print(try Native.json(answer))
    }
}
