// SPDX-License-Identifier: MIT
import Foundation

@main struct Checks {
    static func main() async throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        try await conversationWriteChecks(path.appendingPathExtension(uuid()))
        try await catalogChecks(path)
        try await localChatChecks(path)
        try await queueChecks()
        try await activityChecks(path)
        try await discoveryChecks()
        try await researchChecks(path)
        try await wholeAttachmentChecks(path)
        try await previewBoundaryChecks(path)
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

    // An old file must either fit in history or be left out. A 480-byte
    // opening or related excerpt would keep the old price without its correction.
    static func wholeAttachmentChecks(_ path: URL) async throws {
        let model = Service(id: "fixture", kind: .chat, provider: "openai",
                            baseURL: "https://example.invalid/v1", model: "gpt-4.1", stream: true, useTools: true)
        let text = "EARLY_PRICE was 25. " + String(repeating: "Archived inventory. ", count: 450)
            + " FINAL_PRICE is 12."
        for mode in ["opening", "related", "current", "private", "checkpoint", "earlier", "far", "ordinary"] {
            let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "fixture")
            var thread = Conversation(title: "Lakeview", privateMode: mode == "private")
            if mode == "checkpoint" { thread.checkpoint = "CHECKPOINT: review the record." }
            var records = [Message]()
            func add(_ role: String, _ text: String, _ attachment: String? = nil, complete: Bool = true) {
                records.append(Message(role: role, text: text, time: 1_760_000_000_000 + records.count,
                                       filename: attachment == nil ? nil : "sample.txt",
                                       attachmentExcerpt: attachment, complete: complete))
            }
            // SDK indices must be based on the rows that survive filtering.
            if mode == "related" {
                add("assistant", "Orphaned reply.")
                add("user", "Interrupted.", "INCOMPLETE", complete: false)
                add("assistant", "Orphaned reply.")
                add("user", "OPENING: check the schedule.")
                add("assistant", "Ready.")
            }
            let original = "Lakeview concert rate. ORIGINAL_ASK"
            if mode == "ordinary" {
                add("user", original + " <attachment> " + text)
            } else {
                add("user", original, text)
            }
            add("assistant", String(repeating: "Staff inventory. ", count: 361))
            if mode == "far" {
                for _ in 0..<8 { add("user", "Next?"); add("assistant", "Ready.") }
            }
            add("user", "Which rate applies to the Lakeview concert?", mode == "current" ? "CURRENT_FILE" : nil)
            if !thread.privateMode { try await store.persist(thread, messages: records) }
            for budget in [4096, 24576] {
                var prefs = Preferences()
                prefs.enabledTools = false
                prefs.builtInSearch = false
                prefs.useDocuments = false
                prefs.singleTimeline = mode == "earlier"
                prefs.longID = prefs.singleTimeline ? thread.id : nil
                prefs.useMemory = prefs.singleTimeline
                prefs.retrieveEarlier = prefs.singleTimeline
                prefs.contextBudget = budget
                let turn = UserTurn(conversation: thread, history: records, research: false, image: nil, mime: nil)
                let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
                let (plan, rows, bench) = try await agent.prepare(turn, routes: [model])
                let all = rows.map { $0.string("content") }.joined(separator: "\n")
                precondition(bench.selected.isEmpty && !all.contains("INCOMPLETE"))
                precondition(all.contains("CURRENT_FILE") == (mode == "current"))
                precondition(all.contains("EARLY_PRICE") == (budget == 24576 || mode == "ordinary"))
                precondition(all.contains("FINAL_PRICE") == (budget == 24576))
                if budget == 4096 {
                    precondition(plan.integer("omitted_messages") > 0)
                    precondition(all.contains("CHECKPOINT") == (mode == "checkpoint"))
                    precondition(all.contains("ORIGINAL_ASK") == (mode == "earlier" || mode == "ordinary"))
                    if mode == "related" { precondition(all.contains("OPENING")) }
                    if mode == "far" { precondition(bench.attachmentCount == 0 && bench.externalContext) }
                }
            }
        }
        print("Whole attachment, reindexing, current file, private chat, checkpoint and earlier request checks passed")
    }

    static func previewBoundaryChecks(_ path: URL) async throws {
        let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "fixture")
        let model = Service.preset(.chat, "deepseek")
        let question = "Which entrance?"
        let head = String(repeating: "a", count: 11_999) + "👩🏽‍💻"
        let visible = question + "\n\n<attachment>\n" + head + "\n</attachment>"
        let note = "\n[Attachment continues beyond this preview. If available, document_find can search the attached text.]"
        let plain = "\n[Attachment preview ends here. Later text is omitted.]"
        for enabled in [true, false] {
            var prefs = Preferences()
            prefs.services = [model]
            prefs.selectedChat = model.id
            prefs.setChatTool("document_find", enabled: enabled)
            let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
            var systems = Set<String>()
            var costs = [Int]()
            for suffix in ["", "HIDDEN_DESTINATION"] {
                let thread = Conversation(title: "Preview", modelID: model.id)
                let user = Message(role: "user", text: question, filename: "schedule.txt", attachmentExcerpt: head + suffix)
                try await store.persist(thread, messages: [user])
                let turn = UserTurn(conversation: thread, history: [user], research: false, image: nil, mime: nil)
                let (plan, rows, bench) = try await agent.prepare(turn, routes: [model])
                let expected = visible + (suffix.isEmpty ? "" : enabled ? note : plain)
                precondition(rows.last?.string("content").utf8.elementsEqual(expected.utf8) == true)
                precondition(plan.objects("messages").last?.string("content") == expected)
                precondition(bench.availableTools.contains("document_find") == enabled)
                precondition(bench.documents.first?.text == head + suffix)
                let original = try await store.transcript(thread.id)
                precondition(original == [user])
                systems.insert(plan.string("system"))
                costs.append(plan.integer("estimated_tokens"))
            }
            precondition(systems.count == 1 && costs[1] > costs[0])
            var tight: Object = ["estimated_tokens": costs[0], "messages": [["role":"user","content":visible]]]
            let original = try Native.json(tight)
            try Agent.markPreviewEnd(&tight, budget: costs[1] - 1, canFind: enabled)
            let same = try Native.json(tight)
            precondition(same == original)
            try Agent.markPreviewEnd(&tight, budget: costs[1], canFind: enabled)
            precondition(tight.integer("estimated_tokens") == costs[1])
            try Agent.markPreviewEnd(&tight, budget: 24576, canFind: enabled)
            precondition(tight.objects("messages").last?.string("content") == visible + (enabled ? note : plain))
        }
        print("Verified clipped current file, exact boundary, local tool policy, spare room and immutable history")
    }

    private static func conversationWriteChecks(_ file: URL) async throws {
        let store = LocalStore(at: file, origin: "writer")
        let thread = Conversation(title: "Conversation", instructions: "before\0after", deviceOnly: true)
        let user = Message(role: "user", text: "First", time: 100)
        let reply = Message(
            role: "assistant", text: "e\u{301} / 中文\n\t\\\"🌏", time: 101, notes: ["before\0after"],
            initialNotes: [InitialNote(id: "note", updated: 99)], searchWithoutPage: false)
        try await store.persist(thread, messages: [reply, user])

        var edit = thread
        edit.title = "Discard this edit"
        var replacement = user
        replacement.text = "Discard this message"
        for (text, expected) in [
            ("a\0b", "bad_field"), (String(repeating: "\n", count: 1_048_576), "record_too_large"),
        ] {
            do {
                try await store.persist(edit, messages: [replacement, Message(role: "assistant", text: text)])
                preconditionFailure("Invalid final record was accepted")
            } catch VeyFault.native(let code) { precondition(code == expected) }
        }
        let reader = LocalStore(at: file, origin: "reader")
        let threads = try await reader.threads()
        let messages = try await reader.timeline(thread.id).page
        precondition(threads == [thread] && messages == [user, reply])
        precondition(messages[1].text.utf8.elementsEqual(reply.text.utf8))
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
