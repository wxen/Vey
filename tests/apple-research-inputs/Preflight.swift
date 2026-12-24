// SPDX-License-Identifier: MIT
// Exercise only local retrieval and fitting. There is no research dispatch.
import Foundation

struct Input: Decodable {
    struct Item: Decodable {
        struct Note: Decodable {
            let title, text: String
            let scope: String?
            let tags: [String]?
            let pinned, enabled, expired, deleted: Bool?
        }
        let id, language, query: String
        let notes: [Note]
    }
    let cases: [Item]
}

private let scope = "study-thread"

private func ids(_ items: [Recall]) -> [Int] {
    items.map { Int($0.id.dropFirst(7))! }
}

private func project(_ docs: [Recall], _ query: String) throws -> Object {
    var indices = [String:Int]()
    let passages = try Research.passages(docs,question:query,attachedID:nil,scope:scope) { label, i in
        indices[label] = i
    }
    let jobs = try ResearchPlan().jobs(question:query)
    let fit = try Research.fit(passages,jobs:jobs,budget:24576,web:[])
    var included = [Int]()
    var equal = true, labels = true
    for item in fit.materials {
        guard let slot=indices[item.label] else { throw VeyFault.malformed }
        let doc=docs[slot]
        included.append(Int(doc.id.dropFirst(7))!)
        equal = equal && item.text.utf8.elementsEqual(doc.text.utf8)
        labels = labels && item.label.utf8.elementsEqual(doc.title.utf8)
    }
    return ["passages":passages.count,"fitted":included,"bodyExact":equal,"labelExact":labels,
            "labelsUnique":Set(fit.labels).count==fit.labels.count,"reduced":fit.reduced,
            "bytes":fit.text.utf8.count, "threeDistinctJobs":Set(jobs.map {
                ResearchPlan.workerText($0,evidence:fit.text)
            }).count == 3]
}

private func check(_ test: Input.Item, _ db: LocalStore) async throws -> Object {
    var docs=[Recall]()
    for (i,note) in test.notes.enumerated() {
        let doc=Recall(id:"source-\(i)",title:note.title,text:note.text,updated:2_000_000-i,
            pinned:note.pinned ?? false,enabled:note.enabled ?? true,tags:note.tags ?? [],
            scope:note.scope ?? "",expiresAt:note.expired==true ? .distantPast:nil)
        try await db.save(doc,document:true)
        if note.deleted == true { try await db.remove("document",id:doc.id) }
        else { docs.append(doc) }
    }
    let q=test.query
    var samples=[Double](), matches=[Recall](), limited=false
    for i in 0..<6 {
        let start=ProcessInfo.processInfo.systemUptime
        let selected=try await db.matching(true,query:q,thread:scope)
        samples.append(1000*(ProcessInfo.processInfo.systemUptime-start))
        if i==0 { matches=selected.items;limited=selected.limited }
        else { precondition(matches==selected.items && limited==selected.limited) }
    }
    let keywords=try Native.agent(["op":"topic","query":q.prefixString(1500),"topics":[Object]()])
    let terms=keywords["keywords"] as? [String] ?? []
    let allPassages=try project(docs,q)
    let selected=try project(matches,q)
    return ["id":test.id,"language":test.language,"terms":terms,"initialMS":samples[0],
            "warmMS":samples.dropFirst().sorted()[2],"matched":ids(matches),"limited":limited,
            "selected":selected,"direct":allPassages]
}

@main struct DocumentChecks {
    static func main() async throws {
        let args=CommandLine.arguments
        let root=URL(fileURLWithPath:args[2],isDirectory:true)
        let bytes=try Data(contentsOf:URL(fileURLWithPath:args[1]))
        let input=try JSONDecoder().decode(Input.self,from:bytes)
        var rows=[Object]()
        for c in input.cases {
            let dir=root.appendingPathComponent(uuid())
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            rows.append(try await check(c,LocalStore(at:dir.appendingPathComponent("data.sqlite"),origin:"synthetic")))
            try FileManager.default.removeItem(at:dir)
        }
        print(try Native.json(rows))
    }
}
