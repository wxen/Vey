// SPDX-License-Identifier: MIT
import Foundation

extension Checks {
    static func researchChecks(_ path: URL) async throws {
        let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "notebook")
        let thread = Conversation(title: "Old notes")
        let time = ClockStamp.now - 100_000
        let old = Recall(text: "Moonrise harbor allocation is 37 boxes.", updated: time)
        let olderDoc = Recall(title: "Harbor", text: "Moonrise festival uses berth 812.", updated: time)
        try await store.save(old, document: false)
        try await store.save(olderDoc, document: true)
        for i in 1...705 {
            let note = Recall(text: "Weather note number \(i)", updated: time + i)
            try await store.save(note, document: false)
            if i <= 70 { try await store.save(note, document: true) }
        }
        let scoped = Recall(text: "Moonrise sensitive A", scope: "a-different-thread")
        let disabled = Recall(text: "Moonrise sensitive B", pinned: true, enabled: false)
        let expired = Recall(text: "Moonrise sensitive C", pinned: true, expiresAt: Date().addingTimeInterval(-2))
        for item in [scoped, disabled, expired] {
            try await store.save(item, document: true)
            try await store.save(item, document: false)
        }
        let tagged = Recall(title: "Archive title", text: "Original entry", tags: ["Project-XY"])
        try await store.save(tagged, document: false)
        let count = try await store.notebookCounts()
        precondition(count.memory == 710 && count.documents == 74)
        let exists = try await store.alreadySaved(old.text)
        precondition(exists)
        let direct = try await store.notebookPage(documents: false, query: "PROJECT-xy", offset: 0)
        let title = try await store.notebookPage(documents: false, query: "archive title", offset: 0)
        let global = try await store.notebookPage(documents: false, query: "sensitive", offset: 0, unscoped: true)
        precondition(direct.items == [tagged] && title.items == [tagged])
        precondition(global.items.count == 2 && !global.items.contains(scoped))
        let first = try await store.notebookPage(documents: false, query: "", offset: 0)
        let last = try await store.notebookPage(documents: false, query: "", offset: 696)
        precondition(first.items.count == 24 && first.more && !first.items.contains(old))
        precondition(!last.more && last.items.contains(old))
        let question = "How many boxes does Moonrise harbor have?"
        let message = Message(role: "user", text: question)
        try await store.persist(thread, messages: [message])
        let page = try await store.recalls()
        precondition(!page.contains(old))
        let notes = try await store.matching(false, query: question, thread: thread.id)
        precondition(notes.items == [old] && !notes.limited)
        let eligible = try await store.matching(true, query: "Moonrise", thread: thread.id)
        precondition(eligible.items == [olderDoc])
        var preferences = Preferences()
        preferences.useDocuments = true
        preferences.useMemory = true
        let model = Service.preset(.chat, "openai")
        let agent = Agent(prefs: preferences, store: store, events: { _ in }, allow: { _ in false })
        let turn = UserTurn(conversation: thread, history: [message], research: false, image: nil, mime: nil)
        let (_, rows, bench) = try await agent.prepare(turn, routes: [model])
        let sent = try Native.json(rows)
        precondition(sent.contains("37 boxes") && !sent.contains("sensitive") && bench.documents == [olderDoc])
        let unrelated = Recall(title: "Internal", text: "This particular page contains nothing of relevance.")
        let explicit = Recall(title: "Current attachment", text: "Report of 19 May")
        let docs = [scoped, disabled, expired, unrelated, olderDoc, explicit]
        let matches = try Research.passages(docs, question: "Moonrise", attachedID: explicit.id, scope: thread.id)
        precondition(matches.map { $0.0 } == ["Harbor", "Current attachment"])
        let linked = Research.evidence(matches + [("Harbor", "duplicate")], maxBytes: 300)
        precondition(linked.labels == ["Harbor", "Current attachment"])
        precondition(!linked.text.contains("sensitive") && !linked.text.contains("particular"))
        let bounded = Research.evidence([("a", String(repeating: "路", count: 700)), ("b", "test")], maxBytes: 150)
        precondition(bounded.labels == ["a"] && bounded.text.utf8.count <= 150 && !bounded.text.contains("�"))
        try await store.remove("memory", id: old.id)
        let removed = try await store.matching(false, query: question, thread: thread.id)
        precondition(removed.items.isEmpty)

        let complete = Answer(text: "useful", done: true)
        let valid = try ChatTransport.completeText(complete)
        precondition(valid == "useful")
        for reply in [
            Answer(text: "clipped", done: true, incomplete: true),
            Answer(text: "stopped", done: true, refused: true),
            Answer(text: "partial"), Answer(text: " ", done: true),
            Answer(text: "tool", calls: [Object()], done: true),
        ] {
            let rejected = try? ChatTransport.completeText(reply)
            precondition(rejected == nil)
        }
        for symbol in ["a", "名", "👩‍💻"] {
            let reports = (0..<3).map { i in
                ["id": "r\(i)", "text": "start\(i) " + String(repeating: symbol, count: 4200) + " finish\(i)"]
            }
            let packet = ResearchDraft(question: question, reports: reports, sources: [])
            for budget in [4096, 8192, 24576] {
                var payload: Object = [
                    "op": "prepare", "research": true, "budget": budget,
                    "messages": [["role": "user", "content": question]], "retrieval_query": question,
                ]
                let (prepared, reduced) = try packet.prepare(&payload)
                let text = prepared.objects("messages").last!.string("content")
                precondition(reduced && prepared.integer("estimated_tokens") <= budget)
                precondition(text.contains(question) && !text.contains("�"))
                for i in 0..<3 { precondition(text.contains("start\(i)") && text.contains("finish\(i)")) }
                print("Research projection", symbol, budget, prepared.integer("estimated_tokens"))
            }
        }
        let reports = [["id": "a", "text": "Known"], ["id": "b"], ["id": "c"]]
        let draft = ResearchDraft(question: question, reports: reports, sources: [])
        let projected = try draft.render(maxBytes: 4096)
        precondition(projected.text.contains("Missing reports: 2") && !projected.reduced)
        print("Old notes, document eligibility, incomplete responses and bounded research checks passed")
    }
}
