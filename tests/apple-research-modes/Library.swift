// SPDX-License-Identifier: MIT
import Foundation

extension Integration {
    struct Cases: Decodable {
        struct Row: Decodable {
            struct Note: Decodable { let title, text: String }
            let id, query: String
            let notes: [Note]
        }
        let cases: [Row]
    }

    static func libraryChecks() async throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let file = URL(fileURLWithPath: "tests/research-schedules/design/cases.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases
        var automatic = 0, total = 0, related = 0
        for example in cases {
            let scope = "documents-" + example.id
            let db = LocalStore(at: path.appendingPathExtension(scope), origin: scope)
            for (index, note) in example.notes.enumerated() {
                try await db.save(Recall(id: "source-\(index)", title: note.title, text: note.text,
                                         updated: 2_000_000 - index), document: true)
            }
            let ordinary = try await db.matching(true, query: example.query, thread: scope)
            let matches = try await db.researchMatches(query: example.query, thread: scope)
            let later = try await db.matching(true, query: example.query, thread: scope)
            precondition(later.items == ordinary.items && ordinary.suggestions.isEmpty && later.suggestions.isEmpty)
            let offered = matches.candidates.filter(\.related)
            precondition(Set(ordinary.items.map(\.id)).isDisjoint(with: Set(offered.map(\.id))))
            precondition(matches.candidates.count == example.notes.count && !matches.limited)
            let chosen = try await db.selectedDocuments(matches.candidates.map(\.document), thread: scope)
            precondition(chosen.items.count == example.notes.count && chosen.suggestions.isEmpty)
            for option in matches.candidates {
                let justOne = try await db.selectedDocuments([option.document], thread: scope)
                precondition(justOne.items.count == 1 && justOne.items.first?.id == option.id)
                precondition(option.preview == justOne.items[0].text)
            }
            total += matches.candidates.count
            automatic += ordinary.items.count
            related += offered.count
        }
        precondition(total == 31 && automatic == 22 && related == 9)
        print("Six pinned cases: 22 automatic sources before and after review. Nine local additions require selection.")
        try await restrictedSearch(path: path)
        for edit in ["text", "title", "disabled", "moved", "expired", "removed"] {
            try await staleDocument(edit, path: path)
        }
        print("Six invalidations blocked preparation, including same-timestamp text and title edits.")
    }

    static func configured(_ db: LocalStore) -> (Agent, Service) {
        var service = Service.preset(.chat, "deepseek")
        service.stream = false
        service.useTools = true
        var prefs = Preferences()
        prefs.useDocuments = true
        prefs.useMemory = false
        prefs.enabledTools = true
        prefs.builtInSearch = false
        prefs.autoFallback = false
        prefs.services = [service]
        prefs.contextBudget = 8192
        return (Agent(prefs: prefs, store: db, events: { _ in }, allow: { _ in false }), service)
    }

    private static func prepared(_ db: LocalStore, ref: ResearchDocument) async throws -> UserTurn {
        let chat = Conversation(id: "desk", title: "Synthetic")
        let ask = Message(id: "request", role: "user", text: "Find the Ember Theatre door in the documents.")
        try await db.persist(chat, messages: [ask])
        var plan = ResearchPlan()
        plan.count = 1
        plan.documents = [ref]
        precondition(plan.valid && plan.requiresReview)
        return UserTurn(conversation: chat, history: [ask], research: true, image: nil, mime: nil, researchPlan: plan)
    }

    private static func restrictedSearch(path: URL) async throws {
        let db = LocalStore(at: path.appendingPathExtension("choice"), origin: "desk")
        let chosen = Recall(id: "permitted", title: "Theatre", text: "Ember Theatre uses the copper door.")
        let other = Recall(id: "outside", title: "Theatre", text: "Ember Theatre has an unlisted turquoise exit.")
        let hidden = Recall(id: "unrelated", title: "Theatre", text: "Ember Theatre uses the indigo door.", scope: "other")
        for note in [chosen, other, hidden] { try await db.save(note, document: true) }
        let ref = try ResearchDocument(chosen)
        let turn = try await prepared(db, ref: ref)
        let candidates = try await db.researchMatches(query: turn.query, thread: turn.conversation.id)
        precondition(Set(candidates.candidates.map(\.id)) == Set([chosen.id, other.id]))
        let (agent, service) = configured(db)
        await Fixture.shared.reset(["stop"])
        let (packet, _, bench) = try await agent.prepare(turn, routes: [service])
        let (requests, _) = await Fixture.shared.result()
        precondition(requests.count == 1 && bench.restrictedDocuments && bench.documents == [chosen])
        for string in [try Native.json(packet), String(decoding: requests[0], as: UTF8.self)] {
            precondition(string.contains("copper") && !string.contains("turquoise") && !string.contains("indigo"))
        }
        for (word, count) in [("copper", 1), ("turquoise", 0), ("indigo", 0)] {
            let tool = try await bench.run(["id": uuid(), "name": "document_find", "arguments": ["query": word]])
            precondition(tool.outcome == (count == 0 ? .empty : .matches(1)))
            precondition(tool.evidence.documents == (count == 0 ? [] : [chosen]))
        }
        var duplicate = turn.researchPlan
        duplicate.documents = [ref, ref]
        precondition(!duplicate.valid)
        for invalid in [[], [ref, ref], Array(repeating: ref, count: 9)] {
            do { _ = try await db.selectedDocuments(invalid, thread: "desk"); preconditionFailure("Invalid selection") }
            catch VeyFault.config {}
        }
        for test in ["disabled", "private"] {
            var chat = turn.conversation
            chat.privateMode = test == "private"
            var isolated = UserTurn(conversation: chat, history: turn.history, research: true, image: nil, mime: nil,
                                    researchPlan: turn.researchPlan)
            if test == "disabled" { isolated.researchPlan.knowledge = false }
            await Fixture.shared.reset(["stop"])
            let (_, _, tools) = try await agent.prepare(isolated, routes: [service])
            let (sent, _) = await Fixture.shared.result()
            precondition(sent.count == 1 && !String(decoding: sent[0], as: UTF8.self).contains("copper"))
            precondition(tools.documents.isEmpty && !tools.hasFiles)
        }
        var changed = chosen
        changed.enabled = false
        try await db.save(changed, document: true)
        do {
            try await bench.evidence.validation(in: db, thread: "desk")?()
            preconditionFailure("Revoked evidence is no longer usable")
        } catch VeyFault.native("memory_changed") {}
        print("Worker, synthesis and follow-up searches used only the chosen record. Private and disabled paths excluded it.")
    }

    private static func staleDocument(_ edit: String, path: URL) async throws {
        let db = LocalStore(at: path.appendingPathExtension(edit), origin: "desk")
        var doc = Recall(id: "record", title: "Entry", text: "Ember Theatre uses the copper door.", updated: 12345)
        try await db.save(doc, document: true)
        let turn = try await prepared(db, ref: ResearchDocument(doc))
        switch edit {
        case "text": doc.text += " Different."
        case "title": doc.title = "Replaced"
        case "disabled": doc.enabled = false
        case "moved": doc.scope = "elsewhere"
        case "expired": doc.expiresAt = .distantPast
        case "removed": try await db.remove("document", id: doc.id)
        default: preconditionFailure()
        }
        if edit != "removed" { try await db.save(doc, document: true) }
        let (agent, service) = configured(db)
        await Fixture.shared.reset([])
        do {
            _ = try await agent.prepare(turn, routes: [service])
            preconditionFailure("Automatically widened a stale selection")
        } catch VeyFault.native("memory_changed") {}
        let (calls, _) = await Fixture.shared.result()
        precondition(calls.isEmpty)
    }
}
