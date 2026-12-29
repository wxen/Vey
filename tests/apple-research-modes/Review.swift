// SPDX-License-Identifier: MIT
import Foundation

extension Integration {
    /// The same request projection is used for review and the live agent. Old attachments
    /// may provide context but cannot displace the current attachment or chosen sources.
    static func followUp() async throws {
        let db = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".follow"), origin: "test")
        let chat = Conversation(id: "follow", title: "New query")
        var history = [Message]()
        for index in 0..<5 {
            history.append(Message(role: "user", text: "Previous file", time: 400 + index * 2,
                                   filename: "File \(index)", attachmentExcerpt: "Risk, archive \(index), copper."))
            history.append(Message(role: "assistant", text: "Read", time: 401 + index * 2))
        }
        history.append(Message(role: "user", text: "Any other issues?", time: 700, filename: "Brief",
                               attachmentExcerpt: "Current attachment alpha."))
        try await db.persist(chat, messages: history)
        var items = [Recall]()
        for index in 0..<8 {
            let doc = Recall(id: "choice-\(index)", title: "Duplicate", text: "Copper witness-\(index) at the pier.")
            try await db.save(doc, document: true)
            items.append(doc)
        }
        var plan = ResearchPlan()
        plan.count = 1
        plan.documents = try items.map(ResearchDocument.init)
        let turn = UserTurn(conversation: chat, history: history, research: true, image: nil, mime: nil, researchPlan: plan)
        let (agent, service) = configured(db)
        await Fixture.shared.reset(["stop"])
        let (packet, _, bench) = try await agent.prepare(turn, routes: [service])
        let (calls, _) = await Fixture.shared.result()
        precondition(calls.count == 1 && bench.attachmentCount == 6)
        for text in [String(decoding: calls[0], as: UTF8.self), try Native.json(packet)] {
            precondition(text.contains("Current attachment alpha"))
            for i in 0..<8 { precondition(text.contains("witness-\(i)"), "Missing hand-picked source \(i)") }
        }
        precondition(bench.evidence.documents.count == 8)
        let tool = try await bench.run(["id": uuid(), "name": "document_find", "arguments": ["query": "copper"]])
        precondition(tool.outcome == .matches(5) && tool.evidence.documents.count == 5)
        precondition(!tool.message.string("content").contains("archive"))
        let huge = (0..<8).map { index in
            Recall(id: "huge-\(index)", title: String(repeating: "嶺", count: 250) + String(index), text: "fitted")
        }
        let jobs = try plan.jobs(question: turn.query)
        do {
            _ = try Research.localInputs(documents: huge, question: turn.query, attachedID: nil, scope: chat.id,
                                         attachmentCount: 0, selected: huge.map(ResearchDocument.init), jobs: jobs,
                                         budget: 4096)
            preconditionFailure("Do not silently drop an approved source")
        } catch VeyFault.native("research_selection_limit") {}
        print("Eight manual documents plus the current attachment reached the worker and synthesis. Oversized selection blocked.")
    }

    @MainActor static func reviewLifecycle() async throws {
        func setup() -> Session {
            let app = Session()
            let model = Service.preset(.chat, "deepseek")
            app.prefs.services = [model]
            app.prefs.selectedChat = model.id
            app.prefs.useDocuments = true
            app.mode = .research
            app.researchPlan.worker = .fast
            app.researchPlan.search = false
            app.draft = "What else?"
            return app
        }
        do {
            let session = setup()
            let observed = VoiceReader.shared
            let original = observed.stops
            let automatic = observed.automaticStops
            precondition(!session.prefs.readAloud)
            session.prefs.readAloud = true
            precondition(observed.automaticStops == automatic)
            session.prefs.readAloud = false
            session.prefs.readAloud = false
            precondition(observed.automaticStops == automatic + 1 && observed.stops == original)
        }
        print("Turning off automatic reading stopped that mode exactly once. No manual stop was issued.")
        do {
            let session = setup()
            let boundary = session.voiceBoundary
            let initial = boundary.revocations
            let readerStops = VoiceReader.shared.stops
            boundary.dictating = true
            let previous = session.prefs.depth
            session.prefs.depth = previous == 3 ? 1 : 3
            precondition(boundary.dictating && boundary.revocations == initial)
            precondition(VoiceReader.shared.stops == readerStops)
            var changed = session.prefs
            changed.depth = previous
            changed.voiceLanguage = "ja-JP"
            session.prefs = changed
            precondition(!boundary.dictating && boundary.revocations == initial + 1)
            precondition(VoiceReader.shared.stops == readerStops + 1)
            boundary.dictating = true
            session.prefs.services[0].model += "-new"
            precondition(!boundary.dictating && boundary.revocations == initial + 2)
            precondition(session.draft == "What else?" && session.mode == .research)
        }
        print("Depth-only edits preserve dictation. Changing the language or model revokes the original input.")
        for first in ["", "中", "📚"] {
            let valid = setup()
            valid.draft = first + String(repeating: "a", count: 65_536 - first.utf8.count)
            valid.send()
            precondition(valid.delivery != nil && valid.error == nil)
            let invalid = setup()
            invalid.draft = valid.draft + "b"
            invalid.send()
            precondition(invalid.error != nil && invalid.delivery == nil && invalid.lastPlan == nil)
            precondition(invalid.draft.utf8.count == 65_537)
        }
        for action in ["removed", "edited", "changedDraft", "changedModel", "changedPlan", "stable"] {
            let app = setup()
            let doc = Recall(id: "file-" + action, title: "In-memory review", text: "Snapshot.", updated: 193)
            try await app.store.save(doc, document: true)
            let ref = try ResearchDocument(doc)
            app.researchPlan.documents = [ref]
            app.researchPlan.knowledge = false
            precondition(app.activeResearchPlan.documents == nil && app.researchPlan.documents == [ref])
            app.researchPlan.knowledge = true
            app.prefs.useDocuments = false
            precondition(app.activeResearchPlan.documents == nil && app.researchPlan.documents == [ref])
            app.prefs.useDocuments = true
            precondition(app.activeResearchPlan.documents == [ref] && app.activeResearchPlan.requiresReview)
            app.attachment = Attachment(name: "Brief", text: "The selected brief.")
            let id = app.attachment!.id
            app.send()
            let approval = app.delivery!
            precondition(!approval.fingerprint.contains(doc.title) && !approval.fingerprint.contains(doc.text))
            if action == "removed" { try await app.store.remove("document", id: doc.id) }
            if action == "edited" {
                var different = doc
                different.text += " New."
                try await app.store.save(different, document: true)
            }
            app.approve(approval, remember: true)
            precondition(app.reviewingLibrary != nil)
            if action == "changedDraft" { app.draft += " Edited." }
            if action == "changedModel" { app.prefs.services[0].model = "deepseek-v4-pro" }
            if action == "changedPlan" { app.researchPlan.documents = nil }
            for _ in 0..<1000 {
                if app.reviewingLibrary == nil { break }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            precondition(app.reviewingLibrary == nil && app.prefs.approvals.isEmpty)
            if action == "stable" {
                precondition(app.lastPlan?.documents == [ref] && app.lastPlan?.worker == .fast)
                precondition(app.researchPlan.worker == .standard)
            } else {
                precondition(app.lastPlan == nil && app.messages.isEmpty && !app.draft.isEmpty)
                precondition(app.attachment?.id == id)
                if action == "removed" || action == "edited" {
                    precondition(app.error != nil && app.researchPlan.worker == .fast)
                }
            }
        }
        print("Approval changes, document edits, saved draft, attachment, UTF-8 limits and plan restoration passed.")
    }
}
