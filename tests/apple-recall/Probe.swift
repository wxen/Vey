// SPDX-License-Identifier: MIT
import Darwin
import Foundation

@main struct RecallProbe {
    static let clock = 1_730_000_000_000
    static let thread = Conversation(id: "current", title: "Synthetic notebook")
    static let other = Conversation(id: "other", title: "Other notebook")

    static func note(_ row: Object, index: Int) -> Recall {
        let expiry: Date? = switch row.string("expiry") {
        case "future": Date.distantFuture
        case "past": Date.distantPast
        default: nil
        }
        let name = row.string("title")
        return Recall(id: row.string("id"), title: name.isEmpty ? "Sample" + row.string("id") : name,
                      text: row.string("text"), updated: clock + index,
                      pinned: row.flag("pinned"), enabled: row["enabled"] as? Bool ?? true,
                      tags: row["tags"] as? [String] ?? [], scope: row.string("scope"), expiresAt: expiry)
    }

    static func fill(_ test: Object, db: LocalStore) async throws -> [Message] {
        var sequence = [Message]()
        var outside = [Message]()
        var deleted = [String]()
        let source = test.string("source")
        for (index,row) in test.objects("records").enumerated() {
            if source == "history" {
                let attachment = row.flag("attachment")
                let msg = Message(id: row.string("id"), role: row["role"] as? String ?? "user",
                    text: attachment ? "Keep this file locally." : row.string("text"), time: clock + index,
                    attachmentExcerpt: attachment ? row.string("text") : nil, complete: row["complete"] as? Bool ?? true)
                if row.flag("outside") { outside.append(msg) } else { sequence.append(msg) }
            } else {
                try await db.save(note(row, index: index), document: source == "document")
            }
            if row.flag("deleted") { deleted.append(row.string("id")) }
        }
        if source == "history" {
            if !outside.isEmpty { try await db.persist(other, messages: outside) }
            let filler = [
                ("Set the clay bowl beside the window. Let the glaze dry overnight.", "Sunlight will fall across the rim."),
                ("窗台上的罗勒又长出几片新叶，请把花盆转一点方向。", "等到傍晚再检查泥土。"),
                ("鉢植えを日差しの弱い窓辺へ移した。", "水やりは夕方に確認します。")
            ]
            for i in 0..<300 {
                let pair = filler[i % filler.count]
                sequence.append(Message(id:"u-\(i)", role:"user", text:pair.0, time:clock+1000+i*2))
                sequence.append(Message(id:"a-\(i)", role:"assistant", text:pair.1, time:clock+1001+i*2))
            }
        }
        sequence.append(Message(id:"question", role:"user", text:test.string("query"), time:clock+9999))
        try await db.persist(thread, messages:sequence)
        for id in deleted { try await db.remove(source == "history" ? "message" : source, id:id) }
        let viewport = try await db.timeline(thread.id)
        if source == "history" { precondition(viewport.more && viewport.page.count == 80) }
        return viewport.page
    }

    static func checkExpiry(_ db: LocalStore) async throws {
        let fixed = Date(timeIntervalSinceReferenceDate: 500_000)
        for document in [false, true] {
            for offset in [-1,0,1] {
                let n = Recall(id: "edge\(offset)", text: "Orchard record at boundary \(offset)",
                    expiresAt:fixed.addingTimeInterval(Double(offset)))
                try await db.save(n, document:document)
            }
            let visible = try await db.matching(document, query:"Orchard", thread:thread.id, at:fixed)
            precondition(visible.items.map(\.id) == ["edge1"])
        }
    }

    static func shortlist(_ test: Object, db: LocalStore, budget: Int) async throws -> Object {
        let query = test.string("query")
        let source = test.string("source")
        if test.flag("private") { return [:] }
        let hints = try Native.agent(["op":"topic","query":query,"topics":[Object]()])
        let keys = hints["keywords"] as? [String] ?? []
        if source != "history" {
            return try await db.request(["op":"recall","kind":source,"parent":thread.id,
                "terms":keys,"reference_seconds":Date().timeIntervalSinceReferenceDate])
        }
        if test["earlier"] as? Bool == false { return [:] }
        let page = try await db.recent(thread:thread.id, endingAt:"question", budget:budget,
                                      includeEarlier:false, query:query)
        precondition(page.truncated && page.rows.allSatisfy { !$0.id.hasPrefix("r") })
        return try await db.request(["op":"earlier","parent":thread.id,
            "before":page.rows.first!.time,"terms":keys])
    }

    static func trial(_ test: Object, path: URL) async throws -> [Object] {
        let db = LocalStore(at:path, origin:"offline")
        var conversation = thread
        conversation.privateMode = test.flag("private")
        let viewport = try await fill(test, db:db)
        let source = test.string("source"), query = test.string("query")
        let records = test.objects("records")
        let model = Service(id:"local", name:"Synthetic", kind:.chat)
        let turn = UserTurn(conversation:conversation, history:viewport, research:false, image:nil, mime:nil)
        var results = [Object]()
        for budget in [4096,24576] {
            var prefs = Preferences()
            prefs.depth = budget == 4096 ? 1 : 0
            prefs.services = []
            prefs.builtInSearch = false
            prefs.enabledTools = source == "document"
            prefs.useMemory = source == "memory"
            prefs.useDocuments = source == "document"
            prefs.singleTimeline = source == "history"
            prefs.longID = thread.id
            prefs.retrieveEarlier = test["earlier"] as? Bool ?? true
            prefs.contextBudget = budget
            let agent = Agent(prefs:prefs, store:db, events:{ _ in }, allow:{ _ in false })
            var visible = [String](), timings = [Double](), diagnostics = Object()
            var initial = 0.0
            for iteration in 0...3 {
                let start = ProcessInfo.processInfo.systemUptime
                let (packet, rows, bench) = try await agent.prepare(turn, routes:[model])
                var response = ""
                var toolState = "unused"
                if source == "document" {
                    if bench.selected.contains(where: { $0.string("name") == "document_find" }) {
                        let result = try await bench.run(["id":"search-\(budget)-\(iteration)",
                          "name":"document_find","arguments":["query":query]])
                        precondition(!result.outcome.failed)
                        response = result.message.string("content")
                        toolState = response.isEmpty ? "empty" : "returned"
                    } else {
                        precondition(bench.documents.isEmpty)
                        toolState = "not-selected"
                    }
                }
                let elapsed = (ProcessInfo.processInfo.systemUptime - start)*1000
                if iteration > 0 { timings.append(elapsed) } else { initial = elapsed }
                let body = rows.map { $0.string("content") }.joined(separator:"\n")
                precondition(body.hasSuffix(query) && packet.integer("estimated_tokens") <= budget)
                precondition(!body.contains("�") && !response.contains("�"))
                if conversation.privateMode {
                    precondition(bench.memories.isEmpty && bench.documents.isEmpty && body == query)
                }
                let evidence = source == "document" ? response : body
                let hits = records.filter { evidence.contains($0.string("marker")) }.map { $0.string("id") }
                precondition(records.allSatisfy { !packet.string("system").contains($0.string("marker")) })
                if iteration > 0 { precondition(visible == hits) }
                visible = hits
                diagnostics = ["tool":toolState,"tokens":packet.integer("estimated_tokens"),
                               "omitted":packet.integer("omitted_messages"),"result_bytes":evidence.utf8.count]
            }
            let raw = try await shortlist(test,db:db,budget:budget)
            let ids = Set(records.map { $0.string("id") })
            diagnostics["first"] = raw.objects("records").map { $0.string("id") }.filter { ids.contains($0) }
            diagnostics["limited"] = raw.flag("limited")
            for field in ["read_bytes","scanned","extended","clamped"] where raw[field] != nil {
                diagnostics[field] = raw[field]
            }
            diagnostics["initial_ms"] = initial
            diagnostics["id"] = test.string("id")
            diagnostics["source"] = source
            diagnostics["budget"] = budget
            diagnostics["visible"] = visible
            diagnostics["ms"] = timings.sorted()[1]
            results.append(diagnostics)
        }
        return results
    }

    static func main() async throws {
        guard CommandLine.arguments.count == 3 else { throw VeyFault.config }
        let cases = try Data(contentsOf: URL(fileURLWithPath:CommandLine.arguments[1]))
        guard let tests = try JSONSerialization.jsonObject(with:cases) as? [Object] else { throw VeyFault.malformed }
        let root = URL(fileURLWithPath:CommandLine.arguments[2], isDirectory:true)
        let folder = root.appendingPathComponent("boundary")
        try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:false)
        try await checkExpiry(LocalStore(at:folder.appendingPathComponent("test.sqlite"),origin:"clock"))
        try FileManager.default.removeItem(at:folder)
        var rows = [Object]()
        for test in tests {
            let directory = root.appendingPathComponent(uuid())
            try FileManager.default.createDirectory(at:directory, withIntermediateDirectories:false)
            rows += try await trial(test, path:directory.appendingPathComponent("test.sqlite"))
            try FileManager.default.removeItem(at:directory)
        }
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        print(try Native.json(["peak_rss_bytes":usage.ru_maxrss,"rows":rows]))
    }
}
