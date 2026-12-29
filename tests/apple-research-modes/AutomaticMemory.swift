// SPDX-License-Identifier: MIT
import Foundation
import Observation

extension Integration {
    @MainActor static func automaticMemoryDiagnostics() async throws {
        let app = Session()
        var model = Service.preset(.chat, "deepseek")
        model.name = "Synthetic recipient"
        var approved = Preferences()
        approved.services = [model]
        approved.selectedChat = model.id
        approved.memoryModel = model.id
        approved.singleTimeline = false
        approved.useMemory = true
        approved.autoRemember = true
        approved.diagnostics = true
        let thread = Conversation(title: "Synthetic title", chatRecipientRevision: approved.chatRevision(model))
        let user = Message(role: "user", text: "I prefer cream paper.")
        let reply = Message(role: "assistant", text: "Understood.")
        let note = "Prefers cream paper."
        func restore() {
            app.prefs = approved
            app.current = thread
            app.conversations = [thread]
            app.messages = [user, reply]
            app.inspector = []
        }
        func check(_ outcome: String?) {
            guard let outcome else { precondition(app.inspector.isEmpty); return }
            let key = "Automatic memory · " + outcome
            precondition(Language.table[key]?.count == 3)
            let fields = app.inspector.first?.components(separatedBy: "   ")
            precondition(app.inspector.count == 1 && fields?.count == 2 && fields?.last == L(key), outcome)
        }
        let before = try await app.store.notebookCounts()
        var request: Data?
        for (answer, outcome) in [
            ("length", "Output limit reached"), ("partial", "Output limit reached"),
            ("note: ", "No text returned"), ("interrupted", "Extraction failed"),
            ("denied", "Request declined"), ("note: NONE ", "No note proposed"),
            ("note:None of the above", "Failed local checks"),
            ("note:" + String(repeating: "x", count: 420), "Failed local checks"),
            ("note:" + note, "Note saved"), ("note:" + note, "Note already exists"),
        ] {
            restore()
            await Fixture.shared.reset([answer])
            await app.maintain(thread, approved: approved)
            check(outcome)
            let (calls, _) = await Fixture.shared.result()
            precondition(calls.count == 1 && app.messages == [user, reply] && app.error == nil)
            if let request { precondition(calls[0] == request) } else { request = calls[0] }
            let body = try Native.object(calls[0])
            let rows = body.objects("messages")
            precondition(rows.count == 2 && rows[0].string("role") == "system" && rows[1].string("content") == user.text)
            precondition(body.integer("max_tokens") == 280 && body["tools"] == nil && !body.flag("stream"))
        }
        let after = try await app.store.notebookCounts()
        precondition(after.memory == before.memory + 1 && app.notebookRevision == 1)
        let stored = try await app.store.recalls()
        precondition(stored.filter { $0.text == note && $0.source == thread.id }.count == 1)
        for answer in ["canceled", "url-cancelled", "note:password=sample"] {
            restore()
            await Fixture.shared.reset([answer])
            await app.maintain(thread, approved: approved)
            check(nil)
        }
        for change in [
            { app.current.privateMode = true }, { app.current.deviceOnly = true },
            { app.messages[0].complete = false }, { app.messages[0].text = "password=sample" },
            { app.messages[0].text = String(repeating: "x", count: 4097) },
            { app.prefs.autoRemember = false }, { app.prefs.disabledChatTools = ["memory_search"] },
        ] {
            restore()
            change()
            await Fixture.shared.reset([])
            await app.maintain(app.current, approved: approved)
            check(nil)
        }
        // Change state after one dispatch, before the production parser and store resume.
        let changes: [@MainActor @Sendable () -> Void] = [
            { app.prefs.useMemory = false }, { app.prefs.autoRemember = false },
            { app.prefs.services[0].model += "-changed" }, { app.prefs.diagnostics = false },
            { app.current.privateMode = true }, { app.current = Conversation(title: "Another chat") },
            { app.messages.append(Message(role: "user", text: "Another turn")) }, { app.resetTurn() },
            { app.conversations = [] }, { withUnsafeCurrentTask { $0?.cancel() } },
        ]
        for change in changes {
            restore()
            await Fixture.shared.reset(["partial"], beforeReply: change)
            await Task { @MainActor in await app.maintain(thread, approved: approved) }.value
            check(nil)
            let (calls, _) = await Fixture.shared.result()
            precondition(calls.count == 1)
        }
        restore()
        await Fixture.shared.reset(["note:Another preference"]) { app.prefs.useMemory = false }
        await app.maintain(thread, approved: approved)
        check(nil)
        let revoked = try await app.store.notebookCounts()
        precondition(revoked.memory == after.memory)
        restore()
        var off = approved
        off.diagnostics = false
        await Fixture.shared.reset(["note:Prefers plain covers."])
        await app.maintain(thread, approved: off)
        check(nil)
        precondition(app.notebookCounts.memory == after.memory + 1)
        let (withoutDiagnostics, _) = await Fixture.shared.result()
        precondition(withoutDiagnostics == [request!])
        restore()
        app.prefs.diagnostics = false
        await Fixture.shared.reset(["partial"]) { app.prefs.diagnostics = true }
        await app.maintain(thread, approved: approved)
        check(nil)
        // A commit is final even if permission changes during the count refresh.
        restore()
        withObservationTracking {
            _ = app.notebookRevision
        } onChange: {
            MainActor.assumeIsolated { app.prefs.autoRemember = false }
        }
        await Fixture.shared.reset(["note:Prefers narrow margins."])
        await app.maintain(thread, approved: approved)
        check(nil)
        precondition(!app.prefs.autoRemember && app.notebookCounts.memory == after.memory + 2)
        await Fixture.shared.reset(["partial"])
        do {
            _ = try await ChatTransport.short(model, prefs: approved, system: "Example",
                messages: [["role": "user", "content": user.text]], limit: 280)
            preconditionFailure("A clipped ordinary short reply must fail")
        } catch VeyFault.unavailable {}
        print("Automatic memory checked single dispatch, local commits, duplicate detection and late privacy changes.")
    }
}
