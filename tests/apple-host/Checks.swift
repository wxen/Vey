// SPDX-License-Identifier: MIT
import Foundation

@main struct Checks {
    static func main() async throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        try await catalogChecks(path)
        try await localChatChecks(path)
        try await queueChecks()
        try await activityChecks(path)
        try await discoveryChecks()
        try await researchChecks(path)
        try await noteChecks(path)
        try planChecks()
        try webEvidenceChecks()
        guard let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [Object] else {
            fatalError("bad fixture")
        }
        let model = Service.preset(.chat, "deepseek")
        var good = 0, expected = 0
        for fixture in fixtures {
            let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "fixture")
            let task = fixture.object("task")
            let thread = Conversation(title: task.string("topic"))
            let other = Conversation(title: "Outside scope")
            var messages = [Message]()
            var index = 1_760_000_000_000
            for item in fixture.objects("history") + [fixture.object("question")] {
                messages.append(Message(role: item.string("role"), text: item.string("content"), time: index))
                index += 1000
            }
            try await store.persist(thread, messages: messages)
            let keyword = task.string("topic")
            let decoy = Message(role: "user", text: keyword + " must-not-appear", time: messages[3].time)
            try await store.persist(other, messages: [decoy])
            let viewport = try await store.timeline(thread.id)
            precondition(viewport.page.count == 80 && viewport.more)
            var prefs = Preferences()
            prefs.enabledTools = false
            prefs.singleTimeline = true
            prefs.longID = thread.id
            prefs.depth = 1
            prefs.useMemory = true
            for stale in [
                Recall(text: keyword + " obsolete-note", pinned: true, expiresAt: .distantPast),
                Recall(text: keyword + " wrong-thread", pinned: true, scope: other.id),
                Recall(text: keyword + " disabled-note", pinned: true, enabled: false),
            ] {
                try await store.save(stale, document: false)
            }
            try await store.save(
                Recall(text: keyword + " incomplete-scope", pinned: true, scope: "absent"), document: false)
            for budget in [4096, 24576, 65536] {
                prefs.contextBudget = budget
                let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
                let turn = UserTurn(
                    conversation: thread, history: viewport.page, research: false, image: nil, mime: nil)
                let start = ProcessInfo.processInfo.systemUptime
                let (plan, rows, bench) = try await agent.prepare(turn, routes: [model])
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                let visible = rows.map { $0.string("content") }.joined(separator: "\n")
                precondition(bench.selected.isEmpty && plan.integer("estimated_tokens") <= budget)
                precondition(visible.hasSuffix(task.string("question")))
                for label in [
                    "must-not-appear", "obsolete-note", "wrong-thread", "incomplete-scope", "disabled-note",
                ] {
                    precondition(!visible.contains(label), "Unexpected record in model input")
                }
                let facts = task.objects("facts").filter { $0.string("class") == "active" }
                let hits = facts.filter { visible.contains($0.string("text")) }.count
                let extras = task.objects("facts").filter {
                    $0.string("class") != "active" && visible.contains($0.string("text"))
                }.count
                print(
                    task.string("id"), budget, rows.count, "facts", hits, facts.count, "other", extras, "ms",
                    elapsed, "used", plan["used_memories"] ?? [])
                precondition(hits == facts.count, "A necessary statement dropped from the bounded context")
                good += hits; expected += facts.count
                if budget == 4096 {
                    var privateThread = thread
                    privateThread.privateMode = true
                    privateThread.checkpoint = ""
                    let fresh = UserTurn(
                        conversation: privateThread, history: [messages.last!], research: false, image: nil,
                        mime: nil)
                    let (_, short, tools) = try await agent.prepare(fresh, routes: [model])
                    precondition(short.count == 1 && short[0].string("content") == task.string("question"))
                    precondition(tools.memories.isEmpty && tools.documents.isEmpty)
                    var changed = thread
                    changed.checkpoint = "The compact user checkpoint is present."
                    let updated = UserTurn(
                        conversation: changed, history: viewport.page, research: false, image: nil, mime: nil)
                    let (_, answer, _) = try await agent.prepare(updated, routes: [model])
                    precondition(answer.last?.string("content").contains(changed.checkpoint) == true)
                }
            }
            if task.string("group") == "recovery" {
                try await noiseMatrix(thread: thread, task: task, base: messages, outputDir: path, model: model)
            }
        }
        print("Total fact coverage", good, expected)
        for s in ["こんにちは河口", "👩‍💻⛴️", "𝛁dérivées", "Vey"] {
            for bytes in 3...22 {
                let v = HistoryNotes.clipped(s, bytes: bytes)
                precondition(v.utf8.count <= bytes && !v.contains("�"))
            }
        }
        print("Context, checkpoint, private chat, expiry, isolation and UTF-8 checks passed")
    }

    static func noiseMatrix(thread: Conversation, task: Object, base: [Message], outputDir: URL, model: Service)
        async throws
    {
        for count in [0, 4, 24, 36, 92, 100] {
            var messages = base
            let store = LocalStore(at: outputDir.appendingPathExtension(uuid()), origin: "extra")
            var prefs = Preferences()
            prefs.depth = 1; prefs.contextBudget = 4096; prefs.enabledTools = false
            prefs.singleTimeline = true; prefs.longID = thread.id
            let insert = base.count / 2
            for i in 0..<count {
                let topic = task.string("topic")
                let unrelated =
                    task.string("language") == "zh"
                    ? "\(topic) 活动记录 \(i) 号，摄影组周末去北门采集树木影像。"
                    : "\(topic) note \(i). The design committee will meet to discuss picture frames and paper color."
                messages.insert(
                    Message(role: "user", text: unrelated, time: messages[insert - 1].time + 1 + i), at: insert + i)
            }
            try await store.persist(thread, messages: messages)
            let visible = try await store.timeline(thread.id)
            let turn = UserTurn(conversation: thread, history: visible.page, research: false, image: nil, mime: nil)
            let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
            let (_, rows, _) = try await agent.prepare(turn, routes: [model])
            let sent = rows.map { $0.string("content") }.joined(separator: "\n")
            let relevant = task.objects("facts").filter { $0.string("class") == "active" }
            let recovered = relevant.filter { sent.contains($0.string("text")) }.count
            precondition(recovered == relevant.count, "Noise obscured an active record")
            print("Noise", task.string("id"), count, recovered, relevant.count)
        }
    }
}
