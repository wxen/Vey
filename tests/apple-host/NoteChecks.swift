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
    static func noteChecks(_ path: URL) async throws {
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
}
