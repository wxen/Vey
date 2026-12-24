// SPDX-License-Identifier: MIT
import Foundation

private let scope = "study-thread"
private let diary = [
    "My plum tree is flowering. Next week the seedlings need water.",
    "I took the pup to the vet. He felt better by lunchtime.",
    "Laundry left to dry on the porch. The wind is picking up.",
    "My train was late. Next time I will cycle to the station.",
    "Bring soup for the potluck. The kitchen needs new spoons.",
    "Our old street is quiet. The lamp by the gate is out.",
    "Swim lesson went well. Need to bring spare towels.",
    "We hiked up the hill. Next time we need stronger shoes."
]
private func background(_ i:Int,_ profile:String) -> String {
    var body = diary[i % diary.count]
    if i%16 == 0 {
        switch profile {
        case "common-header": body = "Summary: " + body
        case "frequent-name": body = "Sunspire weather. " + body
        case "many-hits": body = "Move the chairs. " + body
        default: break
        }
    }
    if profile=="noise-mix" {
        if i%167 == 0 { body += " Repair the doors." }
        if i%197 == 0 { body += " We have spare boxes." }
        if i%211 == 0 { body += " Check tire pressure." }
    }
    return body
}

private func material(_ docs:[Recall],_ q:String) throws -> [Int] {
    var indices = [String:Int]()
    let passages = try Research.passages(docs,question:q,attachedID:nil,scope:scope) { label, i in indices[label]=i }
    let jobs = try ResearchPlan().jobs(question:q)
    let fit = try Research.fit(passages,jobs:jobs,budget:24576,web:[])
    precondition(Set(fit.labels).count == fit.labels.count)
    return try fit.materials.map { item in
        guard let slot=indices[item.label] else { throw VeyFault.malformed }
        return Int(docs[slot].id.dropFirst(7))!
    }
}

private func run(_ test:Object, _ db:LocalStore) async throws -> Object {
    let notes = test.objects("notes"), q=test.string("query"), profile=test.string("profile")
    let size=max(notes.count,test.integer("count"))
    let kind = profile=="memory" ? "memory":"document"
    var batch=[Object]()
    for i in 0..<size {
        let doc=i<notes.count ? notes[i]:[:]
        var text=i<notes.count ? doc.string("text"):background(i,profile)
        if profile=="bytes" { text += String(repeating:"x", count:i<2 ? 735_000:180_000) }
        let row=Recall(id:"source-\(i)",title:i<notes.count ? doc.string("title"):"Diary",
            text:text,updated:2_000_000-i,pinned:doc.flag("pinned"),enabled:doc["enabled"] as? Bool ?? true,
            tags:doc["tags"] as? [String] ?? [], scope:doc.string("scope"),
            expiresAt:doc.flag("expired") ? .distantPast:nil)
        batch.append(["kind":kind,"id":row.id,"stamp":row.updated,"order":row.updated,
                      "origin":"synthetic","data":try Encode.object(row)])
        if batch.count==256 || i+1==size || profile=="bytes" {
            _=try await db.request(["op":"write","records":batch])
            batch.removeAll(keepingCapacity:true)
        }
    }
    for (i,n) in notes.enumerated() where n.flag("deleted") {
        try await db.remove(kind,id:"source-\(i)")
    }
    var times=[Double](), first=RecallWindow()
    for i in 0..<6 {
        let start=ProcessInfo.processInfo.systemUptime
        let result=try await db.matching(kind=="document",query:q,thread:scope)
        times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
        if i==0 { first=result }
        else { precondition(result.items==first.items && result.limited==first.limited) }
    }
    let reads=await db.measurements
    precondition([6,12].contains(reads.count))
    let n=reads.count/6
    for i in 1..<6 {
        precondition(Array(reads.prefix(n))==Array(reads[(n*i)..<(n*(i+1))]))
    }
    let fitted=kind=="document" ? try material(first.items,q):[]
    let hint=try Native.agent(["op":"topic","query":q.prefixString(1500),"topics":[Object]()])
    return ["id":test.string("id"),"terms":hint["keywords"] as? [String] ?? [],
            "initialMS":times[0],"warmMS":times.dropFirst().sorted()[2],
            "matched":first.items.map { Int($0.id.dropFirst(7))! },"fitted":fitted,
            "limited":first.limited,"reads":Array(reads.prefix(n))]
}

@main struct SubjectChecks {
    static func main() async throws {
        let args=CommandLine.arguments, root=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let input=try Data(contentsOf:URL(fileURLWithPath:args[1]))
        let samples=try JSONSerialization.jsonObject(with:input) as! Object
        var output=[Object]()
        for test in samples.objects("cases") {
            let dir=root.appendingPathComponent(uuid())
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            output.append(try await run(test,LocalStore(at:dir.appendingPathComponent("probe.sqlite"),origin:"fixture")))
            try FileManager.default.removeItem(at:dir)
        }
        print(try Native.json(output))
    }
}
