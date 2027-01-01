// SPDX-License-Identifier: MIT
import Foundation

private actor IncludedNoteLog {
    private(set) var included = [InitialNote]()
    private(set) var rendered = [String]()
    func record(_ event: TurnEvent) {
        switch event {
        case .initialNotes(let notes): included += notes
        case .notice(let text), .detail(let text): rendered.append(text)
        default: break
        }
    }
}

extension Checks {
    static func noteTitleEdits() {
        let original = "  Keep these spaces.\n下一行\n"
        for name in ["Plan", "項目", "青い机", "🕊️", "café"] {
            var draft = NoteTitleDraft()
            guard let added = draft.edit(title: "  " + name + " ", text: original) else {
                preconditionFailure("Cannot add a valid title")
            }
            precondition(added == "[\(name)]\n" + original && draft.canUndo(added))
            precondition(NoteTitleDraft.prefix(title: name, text: added) == nil)
            precondition(NoteTitleDraft.prefix(title: name, text: name + "\r\n" + original) == nil)
            precondition(NoteTitleDraft.prefix(title: name, text: " [" + name + "] \n" + original) == nil)
            let later = added + "edited below"
            draft.observe(later)
            precondition(draft.edit(title: "renamed", text: later) == original + "edited below")
            precondition(!draft.canUndo(added))
            _ = draft.edit(title: name, text: original)
            draft.observe("Changed the first line\n" + original)
            precondition(!draft.canUndo(added))
            var reopened = NoteTitleDraft()
            precondition(reopened.edit(title: name, text: added) == nil)
        }
        let lastByte = String(repeating: "语", count: 2729) + "x"
        var draft = NoteTitleDraft()
        let limit = draft.edit(title: "a", text: lastByte)
        precondition(limit?.utf8.count == 8192)
        precondition(NoteTitleDraft.prefix(title: "a", text: lastByte + "y") == nil)
        let full = String(repeating: "📝", count: 256)
        precondition(NoteTitleDraft.prefix(title: full, text: original) != nil)
        for bad in ["","   ",full + "x","a\n","\tA","A\u{0000}","B\u{0085}","A\u{2028}B","a\u{2029}"] {
            precondition(NoteTitleDraft.prefix(title: bad, text: original) == nil)
        }
        precondition(NoteTitleDraft.prefix(title: "reference", text: " \n\t ") == nil)
        precondition(draft.edit(title: "a", text: "a different first line") == nil)
        var same = NoteTitleDraft()
        _ = same.edit(title: "é", text: original)
        precondition(!same.canUndo("[e\u{301}]\n" + original))
        print("Optional title insertion retained edits, UTF-8 limits and exact first-line ownership.")
    }

    private static func pairedNoteChecks(_ path: URL) async throws {
        let store = LocalStore(at: path, origin: "paired-notes")
        let chat = Conversation(title: "Harbor schedule")
        let user = Message(role: "user", text: "Where do we meet?")
        let body = "Use the south gate. " + String(repeating: "Bring the original pass. ", count: 10)
        let source = Recall(text: body, tags: ["Ship-217", "Pier-451"], scope: chat.id)
        let other = Recall(text: body, tags: ["Route-782"])
        let short = Recall(text: "Use the stairs.", tags: ["Steps-213", "Ramp-317"])
        try await store.persist(chat, messages: [user])
        for note in [source, other, short] { try await store.save(note, document: false) }
        var prefs = Preferences()
        prefs.useMemory = true
        let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
        let turn = UserTurn(conversation: chat, history: [user], research: false, image: nil, mime: nil)
        let (_, _, bench) = try await agent.prepare(turn, routes: [Service.preset(.chat, "openai-responses")])

        func check(_ queries: [String], _ expected: [Recall], shared: Bool) async throws {
            let calls: [Object] = queries.map { ["id": uuid(), "name": "memory_search", "arguments": ["query": $0]] }
            let assistant: Object = ["role": "assistant", "content": "", "calls": calls]
            var batch = try FollowUpBatch(assistant: assistant, pending: calls, capacity: 4096, bench: bench)
            var full = [assistant]
            for (index, call) in calls.enumerated() {
                let result = try await bench.run(call)
                precondition(result.enteredHandler && result.outcome == .matches(1))
                precondition(result.evidence.memories == [expected[index]] && result.content == expected[index].text)
                full.append(result.message)
                try batch.append(result, at: index)
            }
            let fitted = try batch.finish(capacity: 4096)
            let charge = try ContextPlan.toolAllowance(full)
            let rows = fitted.messages.dropFirst()
            precondition(fitted.charge == charge && rows.map { $0.string("tool_call_id") } == calls.map { $0.string("id") })
            let receipt = "Same saved note as the preceding result in this pair. Count one source."
            let contents = shared ? [body, receipt] : expected.map(\.text)
            precondition(rows.map { $0.string("content") } == contents)
        }
        try await check(["Ship-217", "Pier-451"], [source, source], shared: true)
        try await check(["Ship-217", "Route-782"], [source, other], shared: false)
        try await check(["Steps-213", "Ramp-317"], [short, short], shared: false)
        var changed = source
        changed.text = "Use the north gate."
        changed.updated += 1
        try await store.save(changed, document: false)
        try await check(["Ship-217"], [changed], shared: false)
    }

    static func noteChecks(_ path: URL) async throws {
        try await pairedNoteChecks(path.appendingPathExtension(uuid()))
        noteTitleEdits()
        try await duplicateSourceChecks(path.appendingPathExtension(uuid()))
        try await notebookEditChecks(path.appendingPathExtension(uuid()))
        try await ignoredNoteChecks(path.appendingPathExtension(uuid()))
        let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "references")
        let thread = Conversation(title: "Test conversation")
        let question = Message(role: "user", text: "Which berth for vessel Solandra?")
        let item = Recall(title: "Pier schedule", text: "Vessel Solandra takes berth 312.", scope: thread.id)
        let second = Recall(text: "Weather on a mountain", updated: ClockStamp.now - 500)
        let hidden = Recall(text: "Solandra under repair", enabled: false)
        let unrelated = Recall(text: "Solandra in another port", scope: "other")
        let input = [item, second, hidden, unrelated]
        try await store.persist(thread, messages: [question])
        for note in input { try await store.save(note, document: false) }
        let capture = IncludedNoteLog()
        var prefs = Preferences()
        prefs.useMemory = true
        prefs.diagnostics = true
        prefs.enabledTools = false
        let service = Service.preset(.chat, "openai-responses")
        let host = Agent(prefs: prefs, store: store, events: { await capture.record($0) }, allow: { _ in false })
        let prompt = UserTurn(conversation: thread, history: [question], research: false, image: nil, mime: nil)
        let (plan, _, _) = try await host.prepare(prompt, routes: [service])
        let ids = plan["used_memories"] as? [String] ?? []
        let refs = await capture.included
        let diagnostics = await capture.rendered.joined(separator: " ")
        precondition(ids == [item.id] && refs == [InitialNote(id: item.id, updated: item.updated)])
        precondition(!diagnostics.contains(item.id) && !diagnostics.contains(item.text))
        let repeats = [item.id, item.id, "missing", "bad/input", unrelated.id, hidden.id, HistoryNotes.passageID]
        precondition(InitialNote.selection(repeats, from: input, thread: thread.id, privateMode: false) == refs)
        precondition(InitialNote.selection(ids, from: input, thread: thread.id, privateMode: true).isEmpty)
        let guest = Conversation(title: "New thread", privateMode: true)
        let privateTurn = UserTurn(conversation: guest, history: [question], research: false, image: nil, mime: nil)
        let (privatePlan, _, _) = try await host.prepare(privateTurn, routes: [service])
        let after = await capture.included
        precondition(after == refs && (privatePlan["used_memories"] as? [String])?.isEmpty == true)
        let response = Message(role: "assistant", text: "Recorded", initialNotes: refs, importedHistory: true)
        let data = try JSONEncoder().encode(response)
        let local = String(decoding: data, as: UTF8.self)
        precondition(local.contains(item.id) && !local.contains(item.title) && !local.contains(item.text))
        let exported = try JSONEncoder().encode(response.portableCopy)
        precondition(!String(decoding: exported, as: UTF8.self).contains(item.id))
        let old = try JSONDecoder().decode(Message.self, from: exported)
        precondition(old.initialNotes == nil && old.importedHistory == nil && old.text == response.text)
        precondition(!String(decoding: exported, as: UTF8.self).contains("importedHistory"))
        try await store.persist(thread, messages: [response])
        let saved = try await store.timeline(thread.id).page
        precondition(saved.contains(response))
        let row = try await store.referencedNote(item.id, in: thread.id)
        let forbidden = try await store.referencedNote(item.id, in: "elsewhere")
        let blank = try await store.referencedNote("", in: thread.id)
        precondition(row == item && forbidden == nil && blank == nil)
        var edit = item
        edit.text = "Vessel Solandra takes berth 514."
        let applied = try await store.changeReferencedNote(item, in: thread.id, to: edit)
        let changed = try await store.referencedNote(item.id, in: thread.id)!
        precondition(applied && changed.text == edit.text && changed.updated > refs[0].updated)
        let raced = try await store.changeReferencedNote(item, in: thread.id, to: nil)
        precondition(!raced)
        var invalid = changed
        invalid.scope = ""
        let widened = try await store.changeReferencedNote(changed, in: thread.id, to: invalid)
        precondition(!widened)
        var disabled = changed
        disabled.enabled = false
        let paused = try await store.changeReferencedNote(changed, in: thread.id, to: disabled)
        let pausedNote = try await store.referencedNote(item.id, in: thread.id)!
        let (filtered, _, _) = try await host.prepare(prompt, routes: [service])
        precondition(paused && !pausedNote.enabled && (filtered["used_memories"] as? [String])?.isEmpty == true)
        let removed = try await store.changeReferencedNote(pausedNote, in: thread.id, to: nil)
        let stale = try await store.changeReferencedNote(pausedNote, in: thread.id, to: item)
        let missing = try await store.referencedNote(item.id, in: thread.id)
        precondition(removed && !stale && missing == nil)

        var voice = Service.preset(.speech)
        let proxy = ProxyProfile(name: "fixture", secretID: "fixture-one")
        var chat = service
        chat.proxyID = proxy.id
        voice.proxyID = proxy.id
        prefs.proxies = [proxy]
        prefs.services = [chat, voice]
        prefs.memoryModel = chat.id
        prefs.autoRemember = true
        prefs.readAloud = true
        precondition(
            prefs.approvedMemoryService(current: prefs) == chat && prefs.approvedSpeechRoute(current: prefs))
        for i in 0...5 {
            var current = prefs
            switch i {
            case 0: current.proxies.removeAll()
            case 1: current.proxies[0].secretID = "fixture-two"
            case 2: current.services[0].baseURL = "https://changed.example"; current.services[1].model = "other"
            case 3: current.services[0].keyID = "new"; current.services[1].enabled = false
            case 4: current.useMemory = false; current.readAloud = false
            default: current.memoryModel = nil; current.services.removeLast()
            }
            precondition(
                prefs.approvedMemoryService(current: current) == nil && !prefs.approvedSpeechRoute(current: current)
            )
        }
        print(
            "Initial note references, scope changes, stale edits, deletion, export and background recipients passed"
        )
    }

    private static func duplicateSourceChecks(_ path: URL) async throws {
        let store = LocalStore(at: path, origin: "writer")
        let reader = LocalStore(at: path, origin: "reader")
        let thread = Conversation(title: "Test")
        let question = Message(role: "user", text: "Which berth for Solandra?")
        let copy = Recall(id: "a-copy", text: "Solandra takes berth 308.", updated: 4000)
        let pinned = Recall(id: "z-original", text: copy.text, updated: 3000, pinned: true)
        let disabled = Recall(id: "a-disabled", text: copy.text, updated: 5000, pinned: true, enabled: false)
        let elsewhere = Recall(id: "a-elsewhere", text: copy.text, updated: 6000, pinned: true, scope: "other")
        try await store.persist(thread, messages: [question])
        for entry in [copy, pinned, disabled, elsewhere] {
            try await store.save(entry, document: false)
        }
        var prefs = Preferences()
        prefs.useMemory = true
        let route = Service.preset(.chat, "openai-responses")
        let log = IncludedNoteLog()
        let host = Agent(prefs: prefs, store: reader, events: { await log.record($0) }, allow: { _ in false })
        let turn = UserTurn(conversation: thread, history: [question], research: false, image: nil, mime: nil)
        let (plan, messages, bench) = try await host.prepare(turn, routes: [route])
        let wire = try Native.json(messages)
        let refs = await log.included
        guard (plan["used_memories"] as? [String]) == [pinned.id],
              bench.evidence.memories == [pinned],
              refs == [InitialNote(id: pinned.id, updated: pinned.updated)] else {
            throw VeyFault.native("planned_duplicate_source")
        }
        precondition(wire.components(separatedBy: pinned.text).count == 2)
        precondition(!wire.contains(pinned.id) && !wire.contains(copy.id))
        let hit = try await bench.run(["id": uuid(), "name": "memory_search", "arguments": ["query": "Solandra"]])
        precondition(hit.evidence.memories == [pinned])
        let pending = [bench.evidence, hit.evidence].map { $0.validation(in: reader, thread: thread.id)! }
        for validate in pending { try await validate() }
        let removed = try await store.setNote(pinned, ignored: true, in: thread.id)
        precondition(removed)
        for validate in pending {
            do {
                try await validate()
                preconditionFailure("A newly ignored pin cannot be replaced in flight by a matching copy")
            } catch VeyFault.native("memory_changed") {}
        }
        let removedCopy = try await store.setNote(copy, ignored: true, in: thread.id)
        precondition(removedCopy)
        let (_, finalMessages, finalBench) = try await host.prepare(turn, routes: [route])
        let finalWire = try Native.json(finalMessages)
        precondition(finalBench.evidence.memories.isEmpty && !finalWire.contains(pinned.text))
        print("Duplicate source attribution, single inclusion and revocation passed")
    }

    private static func ignoredNoteChecks(_ path: URL) async throws {
        func check(_ result: Bool, line: UInt = #line) {
            precondition(result, "Ignored note check failed at line \(line)")
        }
        let reader = LocalStore(at: path, origin: "reader")
        let writer = LocalStore(at: path, origin: "writer")
        let chat = Conversation(title: "Port")
        let peer = Conversation(title: "Other port")
        let note = Recall(text: "Solandra takes berth NAMED-PIER.", pinned: true)
        let doc = Recall(id: note.id, text: "Solandra document")
        let first = Message(role: "user", text: "Record this exchange.", time: 1)
        let answer = Message(role: "assistant", text: "Original quotation remains.", time: 2,
                             initialNotes: [InitialNote(id: note.id, updated: note.updated)])
        let question = Message(role: "user", text: "Which berth for vessel Solandra?", time: 3)
        let history = [first, answer, question]
        try await reader.save(note, document: false)
        try await reader.save(doc, document: true)
        check(try await !reader.setNote(note, ignored: true, in: chat.id))
        try await reader.persist(chat, messages: history)
        try await reader.persist(peer)
        check(try await !reader.setNote(note, ignored: true, in: String(repeating: "a", count: 129)))
        check(try await !reader.setNote(Recall(id: "", text: "empty"), ignored: true, in: chat.id))
        var prefs = Preferences()
        prefs.useMemory = true
        let route = Service.preset(.chat, "openai-responses")
        let agent = Agent(prefs: prefs, store: reader, events: { _ in }, allow: { _ in false })
        let turn = UserTurn(conversation: chat, history: history, research: false, image: nil, mime: nil)
        let (_, original, bench) = try await agent.prepare(turn, routes: [route])
        check(try Native.json(original).contains("NAMED-PIER"))
        check(bench.evidence.memories == [note] && bench.availableTools.contains("memory_search"))
        func search() async throws -> ToolDelivery {
            try await bench.run(["id": uuid(), "name": "memory_search", "arguments": ["query": "Solandra"]])
        }
        let hit = try await search()
        check(hit.evidence.memories == [note] && hit.content.contains("NAMED-PIER"))
        let pending = [bench.evidence, hit.evidence].map { $0.validation(in: reader, thread: chat.id)! }
        for validate in pending { try await validate() }
        check(try await writer.setNote(note, ignored: true, in: chat.id))
        check(try await !reader.setNote(note, ignored: true, in: chat.id))
        check(try await reader.ignoredNotes(in: chat.id) == [note.id])
        check(try await reader.referencedNote(note.id, in: chat.id) == note)
        check(try await reader.transcript(chat.id) == history)
        check(try await reader.recalls() == [note])
        for validate in pending {
            do {
                try await validate()
                preconditionFailure("A previously prepared request still quotes a newly ignored note")
            } catch VeyFault.native("memory_changed") {}
        }
        try await RequestEvidence(documents: [doc]).validation(in: reader, thread: chat.id)?()
        try await RequestEvidence(memories: [note]).validation(in: reader, thread: peer.id)?()
        check(try await reader.matching(false, query: "Solandra", thread: peer.id).items == [note])
        check(try await reader.matching(true, query: "Solandra", thread: chat.id).items == [doc])
        let late = try await search()
        check(late.outcome == .empty && late.evidence.memories.isEmpty && !late.content.contains("NAMED-PIER"))
        let (plan, messages, current) = try await agent.prepare(turn, routes: [route])
        let input = try Native.json(messages)
        check(input.contains(answer.text) && !input.contains("NAMED-PIER") && !input.contains(note.id))
        check((plan["used_memories"] as? [String])?.isEmpty == true)
        check(!current.hasNotes && current.memories.isEmpty && !current.availableTools.contains("memory_search"))

        // An independently editable fork spans multiple native batches. A
        // repeated fork cannot reapply the choice or erase the existing chat.
        let branch = Conversation(title: "Branch", parentThread: chat.id)
        let rows = (0..<502).map { Message(role: "user", text: "row \($0)", time: $0) }
        try await reader.fork(branch, messages: rows)
        check(try await reader.ignoredNotes(in: branch.id) == [note.id])
        check(try await writer.setNote(note, ignored: false, in: branch.id))
        do {
            try await reader.fork(branch, messages: [])
            preconditionFailure("Duplicate fork overwrote the local branch")
        } catch VeyFault.native("id_collision") {}
        check(try await reader.ignoredNotes(in: branch.id).isEmpty)
        check(try await reader.transcript(branch.id) == rows)
        let broken = Conversation(title: "Interrupted", parentThread: chat.id)
        let partial = (0..<500).map { Message(role: "user", text: "copy \($0)", time: $0) }
        do {
            try await reader.fork(broken, messages: partial + [first])
            preconditionFailure("A fork overwrote a message from another chat")
        } catch VeyFault.native("id_collision") {}
        check(try await reader.ignoredNotes(in: broken.id).isEmpty)
        check(try await reader.transcript(broken.id).isEmpty)
        check(try await reader.transcript(chat.id) == history)
        check(try await reader.ignoredNotes(in: chat.id) == [note.id])
        check(try await writer.setNote(note, ignored: false, in: chat.id))
        check(try await !reader.setNote(note, ignored: false, in: chat.id))
        check(try await search().evidence.memories == [note])

        // Scope and expiry remain independent of this chat's local choice.
        var dated = note
        dated.scope = chat.id
        dated.expiresAt = Date(timeIntervalSinceReferenceDate: 2_000_000_000.1234567)
        try await writer.save(dated, document: false)
        check(try await !reader.setNote(note, ignored: true, in: chat.id))
        check(try await !reader.setNote(dated, ignored: true, in: peer.id))
        check(try await reader.setNote(dated, ignored: true, in: chat.id))
        var expired = dated
        expired.expiresAt = .distantPast
        check(try await writer.changeRecall(dated, document: false, to: expired))
        check(try await !reader.setNote(dated, ignored: false, in: chat.id))
        check(try await reader.ignoredNotes(in: chat.id) == [note.id])
        let latest = try await reader.referencedNote(note.id, in: chat.id)!
        check(try await reader.setNote(latest, ignored: false, in: chat.id))
        check(try await !reader.matching(false, query: "Solandra", thread: chat.id).hasEligibleRecords)
        check(try await writer.setNote(latest, ignored: true, in: chat.id))
        check(try await reader.changeReferencedNote(latest, in: chat.id, to: nil))
        check(try await reader.ignoredNotes(in: chat.id).isEmpty)
        check(try await !writer.setNote(latest, ignored: true, in: chat.id))
        print("Chat-local note choices, live search, pending requests, branches and expiry passed")
    }

    private static func notebookEditChecks(_ path: URL) async throws {
        func check(_ result: Bool, line: UInt = #line) {
            precondition(result, "Notebook check failed at line \(line)")
        }
        let editor = LocalStore(at: path, origin: "editor")
        let other = LocalStore(at: path, origin: "other")
        let thread = Conversation(title: "Harbor")
        let archived = Conversation(title: "Old chart", archived: true)
        let question = Message(role: "user", text: "Which berth for vessel Solandra?")
        try await editor.persist(thread, messages: [question])
        try await editor.persist(archived)
        let source = Recall(
            title: "Schedule", text: "Solandra berth 101", pinned: true, tags: ["dock"], source: thread.id)
        try await editor.save(source, document: false)
        let original = try await editor.notebookPage(documents: false, query: "", offset: 0).items[0]
        var draft = original
        draft.text = "Solandra stale draft"
        let pending = RequestEvidence(memories: [original]).validation(in: editor, thread: thread.id)!

        // Nearby preserves local metadata and disables a note when its body changes.
        var paired = original
        paired.updated += 60_000
        paired.text = "Solandra berth 202"
        paired.enabled = false
        let row: Object = [
            "kind": "memory", "id": paired.id, "origin": "peer", "stamp": paired.updated + 1,
            "order": paired.updated, "data": try Encode.object(paired),
        ]
        let merge: Object = ["op": "merge", "records": [row]]
        check(try await other.request(merge).integer("changed") == 1)
        check(try await !editor.changeRecall(original, document: false, to: draft))
        check(try await !editor.changeRecall(original, document: false, to: nil))
        check(try await editor.recalls() == [paired])
        do {
            try await pending()
            preconditionFailure("Prepared evidence survived a paired replacement")
        } catch VeyFault.native("memory_changed") {}

        // Same ID in a different collection, then a local scope change to an archived chat.
        check(try await editor.changeRecall(nil, document: true, to: source))
        let document = try await editor.recalls(true)[0]
        var restricted = document
        restricted.scope = archived.id
        restricted.expiresAt = Date(timeIntervalSinceReferenceDate: 2_000_000_000.1234567)
        check(try await other.changeRecall(document, document: true, to: restricted))
        check(try await !editor.changeRecall(document, document: true, to: draft))
        check(try await !editor.changeRecall(document, document: true, to: nil))
        let scoped = try await editor.recalls(true)[0]
        check(scoped.scope == archived.id && scoped.source == source.source && scoped.tags == source.tags)
        var prefs = Preferences()
        prefs.useMemory = true
        prefs.useDocuments = true
        let agent = Agent(prefs: prefs, store: editor, events: { _ in }, allow: { _ in false })
        let prompt = UserTurn(conversation: thread, history: [question], research: false, image: nil, mime: nil)
        let (plan, messages, tools) = try await agent.prepare(prompt, routes: [.preset(.chat, "openai-responses")])
        check((plan["used_memories"] as? [String])?.isEmpty == true)
        check(tools.memories.isEmpty && tools.documents.isEmpty)
        let visible = try Native.json(messages)
        check(![source.text, paired.text, draft.text].contains { visible.contains($0) })
        check(try await editor.changeRecall(scoped, document: true, to: document))
        check(try await editor.recalls(true)[0].scope.isEmpty)

        var corrected = paired
        corrected.enabled = true
        corrected.text = "Solandra berth 303"
        check(try await editor.changeRecall(paired, document: false, to: corrected))
        check(try await other.request(merge).integer("changed") == 0)
        let fresh = try await editor.recalls()[0]
        check(fresh.enabled && fresh.text == corrected.text && fresh.updated > paired.updated)
        // A title-only change with the exact same payload timestamp must also conflict.
        var renamed = fresh
        renamed.title = "Revised timetable"
        try await other.save(renamed, document: false)
        check(try await !editor.changeRecall(fresh, document: false, to: draft))
        check(try await !editor.changeReferencedNote(fresh, in: thread.id, to: nil))
        check(try await editor.recalls() == [renamed])
        var local = renamed
        local.scope = archived.id
        check(try await !editor.changeReferencedNote(renamed, in: thread.id, to: local))
        check(try await editor.changeRecall(renamed, document: false, to: local))
        let moved = try await editor.recalls()[0]
        check(try await !editor.changeRecall(renamed, document: false, to: draft))
        check(try await !editor.changeReferencedNote(moved, in: thread.id, to: nil))
        check(try await editor.changeRecall(moved, document: false, to: nil))
        check(try await !editor.changeRecall(moved, document: false, to: draft))
        check(try await !editor.changeRecall(nil, document: false, to: draft))
        check(try await other.request(merge).integer("changed") == 0)
        check(try await editor.recalls().isEmpty)
        let copy = Recall(text: draft.text)
        check(try await editor.changeRecall(nil, document: false, to: copy))
        check(try await !editor.insertAutomaticNote(Recall(text: copy.text)))
        check(try await editor.changeRecall(nil, document: false, to: Recall(text: copy.text)))
        check(try await editor.notebookCounts().memory == 2)
        // Two processes can own distinct actors backed by the same SQLite file.
        // Race the same automatic extraction under independent fresh IDs.
        var writes = 0
        for turn in 1...24 {
            let text = "Shared automatic preference \(turn)"
            async let left = editor.insertAutomaticNote(Recall(text: text))
            async let right = other.insertAutomaticNote(Recall(text: text))
            let results = try await [left, right]
            writes += results.filter { $0 }.count
        }
        print("Automatic writes across two store handles: \(writes) of 24 distinct notes")
        check(writes == 24)
        check(try await editor.notebookCounts().memory == 26)
        print("Notebook and document edits, paired replay, scope, draft conflicts and explicit copies passed")
    }
}
