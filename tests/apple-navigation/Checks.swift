// SPDX-License-Identifier: MIT
import Foundation

@main @MainActor struct Checks {
    static func settle(_ app: Session) async throws {
        for _ in 0..<200 where app.changingChat { try await Task.sleep(nanoseconds: 1_000_000) }
        precondition(!app.changingChat)
    }
    static func service(_ id: String, local: Bool = false) -> Service {
        var s = Service.preset(.chat)
        s.id = id
        s.model = id
        s.baseURL = local ? "http://127.0.0.1:18991/v1" : "https://test.invalid/v1"
        return s
    }
    static func correction(_ app: Session, other: Conversation) async throws {
        let store=app.store
        let chat=Conversation(title:"Local exception", modelID:"model-a")
        let old=Recall(title:"Billing",text:"Send invoices to the central office.",pinned:true,
                       tags:["accounting"],expiresAt:Date().addingTimeInterval(86_400))
        let ref=InitialNote(id:old.id,updated:old.updated)
        let request=Message(role:"user",text:"Where does the invoice go?")
        let reply=Message(role:"assistant",text:"Earlier visible reply.",time:request.time+1,initialNotes:[ref])
        try await store.save(old,document:false)
        try await store.persist(chat,messages:[request,reply])
        await app.choose(chat)?.value
        func check(_ ok: Bool, line: UInt = #line) {
            precondition(ok,"Local correction failed at line \(line)")
        }
        let body="For this event send invoices to the local office."
        func save() async throws -> Bool {
            try await app.correctChatNote(old,thread:chat.id,reply:reply.id,title:"Local billing",text:body)
        }
        check(app.current.id==chat.id && app.canChangeChatNoteUse)
        check(try await !app.correctChatNote(old,thread:chat.id,reply:request.id,title:"",text:body))
        check(try await !app.correctChatNote(old,thread:chat.id,reply:reply.id,title:"",text:old.text))
        app.running=true
        check(try await !save())
        app.running=false
        let cancelled=Task { @MainActor in try await save() }
        cancelled.cancel()
        check(try await !cancelled.value)
        check(try await store.ignoredNotes(in:chat.id).isEmpty)
        check(try await save())
        check(try await !save())
        let choices=try await store.noteChoices(in:chat.id)
        check(choices.ignored==[old.id] && choices.corrections==[old.id])
        check(try await !app.changeChatNoteUse(old,ignored:false,thread:chat.id))
        let review=try await store.reviewCorrection(old,in:chat.id)!
        check(review.restore && review.id != old.id)
        let local=try await store.referencedNote(review.id,in:chat.id)!
        check(local.text==body && local.title=="Local billing" && local.scope==chat.id)
        check(choices.originals==[local.id:old.id])
        let fromLatest=try await store.reviewOriginal(for:local,originalID:old.id,in:chat.id)
        check(fromLatest?.restore==true && fromLatest?.id==review.id && fromLatest?.originalPreview==old.text)
        check(try await store.reviewOriginal(for:local,originalID:old.id,in:other.id)==nil)
        check(try await store.reviewOriginal(for:local,originalID:local.id,in:chat.id)==nil)
        check(local.expiresAt==old.expiresAt && local.enabled && !local.pinned && local.tags.isEmpty)
        check(try await store.referencedNote(review.id,in:other.id)==nil)
        check(try await store.referencedNote(old.id,in:other.id)==old)
        check(try await store.transcript(chat.id)==[request,reply])
        await app.choose(other)?.value
        check(try await !app.finishChatCorrection(review))
        await app.choose(chat)?.value
        app.preparing=true
        check(try await !app.finishChatCorrection(review))
        app.preparing=false
        check(try await app.finishChatCorrection(fromLatest!))
        check(try await !app.finishChatCorrection(review))
        check(try await store.reviewOriginal(for:local,originalID:old.id,in:chat.id)==nil)
        check(try await store.noteChoices(in:chat.id).originals.isEmpty)
        check(try await store.ignoredNotes(in:chat.id).isEmpty)
        check(try await store.referencedNote(review.id,in:chat.id)?.enabled==false)
        check(try await store.referencedNote(old.id,in:chat.id)==old)
        check(try await save())
        let newPair=try await store.reviewCorrection(old,in:chat.id)!
        check(newPair.id != review.id && newPair.restore)
        check(try await !app.finishChatCorrection(review))
        let active=try await store.referencedNote(newPair.id,in:chat.id)!
        var edited=active
        edited.text="The local office now has a new address."
        check(try await store.changeReferencedNote(active,in:chat.id,to:edited))
        check(try await !app.finishChatCorrection(newPair))
        check(try await store.reviewOriginal(for:active,originalID:old.id,in:chat.id)==nil)
        let fresh=try await store.referencedNote(newPair.id,in:chat.id)!
        check(try await store.reviewOriginal(for:fresh,originalID:old.id,in:chat.id)?.restore==false)
        let unlink=try await store.reviewCorrection(old,in:chat.id)!
        check(!unlink.restore && unlink.id==newPair.id)
        check(try await app.finishChatCorrection(unlink))
        check(try await store.ignoredNotes(in:chat.id)==[old.id])
        check(try await store.referencedNote(unlink.id,in:chat.id)?.text==edited.text)
        check(try await store.referencedNote(old.id,in:chat.id)==old)
        check(app.reviewingLibrary==nil)
        for key in [old.id,review.id,newPair.id] {try await store.remove("memory",id:key)}
        try await store.remove("thread",id:chat.id)
        print("Explicit correction, changed revision, independent notes, cancellation and restore passed.")
    }
    static func messageHits() async throws {
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".hits"), origin: "search")
        let thread = Conversation(title: "Old conversation")
        var messages = [Message]()
        for i in 0..<618 {
            let end = i == 2 ? "🚏 運行 票 MixedMatch" : "other"
            let payload = i == 0 ? "別の答え" : "Message \(i)"
            messages.append(Message(role: i.isMultiple(of: 2) ? "user" : "assistant",
                text: payload + String(repeating: "例", count: 70) + end, time: 7000 + i,
                attachmentExcerpt: "FILE_ONLY", starred: i.isMultiple(of: 7)))
        }
        for start in stride(from: 0, to: messages.count, by: 100) {
            try await store.persist(thread, messages: Array(messages[start...].prefix(100)))
        }
        let page = try await store.historyPage("🚏 運行 票 mixedmatch", starred: false, after: nil)
        precondition(page.hits.count == 1 && page.hits[0].id == messages[2].id && page.next == nil)
        precondition(page.hits[0].title == thread.title && page.hits[0].match == "🚏 運行 票 MixedMatch")
        let rows = try await store.search("FILE_ONLY")
        precondition(rows.isEmpty)
        let stars = try await store.historyPage("", starred: true, after: nil)
        precondition(stars.hits.count == 60 && stars.next != nil)
        let older = try await store.historyPage("", starred: true, after: stars.next)
        precondition((stars.hits + older.hits).map(\.id) == messages.reversed().filter(\.starred).map(\.id))
        let localized = Message(role: "user", text: String(repeating: "Z", count: 420) + "Québec 🧭", time: 9000,
                                starred: true)
        try await store.persist(thread, messages: [localized])
        let accent = try await store.historyPage("QUE\u{301}BEC", starred: true, after: nil)
        precondition(accent.hits.count == 1 && accent.hits[0].match == "Québec")
        let canceled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.historyPage("例", starred: false, after: nil)
        }
        do { _ = try await canceled.value; preconditionFailure("Expected canceled search") }
        catch is CancellationError {}
        // A read-only excerpt does not navigate, change a pending draft or
        // collect all the newer turns and their attachment text.
        let untouched = try await store.transcript(thread.id)
        let local = Session(store)
        local.panel = .library
        local.draft = "Keep this draft."
        local.attachment = Attachment(name:"Draft.txt",text:"Untouched")
        let source = local.navigationSource
        let detail = try await store.historyInspection(page.hits[0],starred:false)!
        precondition(detail.id == messages[2].id && detail.rows.map(\.id) == messages[1...3].map(\.id))
        precondition(detail.rows[1].match == page.hits[0].match && detail.rows[1].time == messages[2].time)
        precondition(detail.rows.allSatisfy { !($0.prefix + $0.match + $0.suffix).contains("FILE_ONLY") })
        let earliest = try await store.historyInspection(older.hits.last!,starred:true)!
        precondition(earliest.rows.map(\.id) == messages[0...1].map(\.id))
        let recent = try await store.historyInspection(accent.hits[0],starred:true)
        precondition(recent == nil)
        let interrupted = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.historyInspection(page.hits[0],starred:false)
        }
        do { _ = try await interrupted.value; preconditionFailure("Expected canceled inspection") }
        catch is CancellationError {}
        let unchanged = try await store.transcript(thread.id)
        precondition(unchanged == untouched && source == local.navigationSource && local.panel == .library)
        precondition(local.draft == "Keep this draft." && local.attachment?.text == "Untouched")
        precondition(local.messages.isEmpty && local.departure == nil && local.focusedMessage == nil)
        let session = Session(store)
        session.panel = .library
        let hit = page.hits[0]
        session.openFromLibrary(Conversation(id: hit.threadID, title: hit.title), message: hit.id)
        session.navigationPanelDismissed()
        for _ in 0..<1000 where session.focusedMessage != hit.id { try await Task.sleep(for: .milliseconds(2)) }
        precondition(session.current.id == thread.id && session.focusedMessage == hit.id)
        precondition(session.messages.contains(where: { $0.id == hit.id }))
        try await store.remove("thread", id: thread.id)
        var unavailable = false
        do { _ = try await store.historyInspection(hit,starred:false) } catch { unavailable = true }
        precondition(unavailable)
        let removed = try await store.search("MixedMatch")
        precondition(removed.isEmpty)
        print("Local snippets, unseen chats, paginated stars, Unicode, cancellation and navigation passed.")
    }
    static func main() async throws {
        try await messageHits()
        let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1]), origin: "navigation")
        let a = Conversation(title: "A", modelID: "model-a")
        let b = Conversation(title: "B", modelID: "model-b")
        let message = Message(role: "user", text: "Original question")
        try await store.persist(a, messages: [message])
        try await store.persist(b, messages: [Message(role: "user", text: "Another question")])
        let first = service("model-a")
        let second = service("model-b")
        func session() -> Session {
            let s = Session(store)
            s.prefs.services = [first, second]
            s.prefs.selectedChat = first.id
            s.conversations = [a, b]
            return s
        }
        do {
            let parent = Conversation(title: "Read result", modelID: first.id)
            let question = Message(role: "user", text: "Find the opening date.")
            let reply = Message(role: "assistant", text: "The search result says July.",
                                time: question.time + 1, searchWithoutPage: true)
            try await store.persist(parent, messages: [question, reply])
            let notice = "This search returned results. The page reader returned no usable text."
            let app = session()
            app.conversations.append(parent)
            await app.choose(parent)?.value
            precondition(app.messages.last == reply && reply.pageNotice == notice)
            precondition(reply.qualifiedText == notice + "\n\n" + reply.text)
            precondition(reply.promptText == reply.text && reply.portableCopy.searchWithoutPage == nil)
            for format in ["md", "txt"] {
                let rendered = try await app.exported(format)
                precondition(rendered.contains(reply.qualifiedText))
                precondition(rendered.components(separatedBy: notice).count == 2)
            }
            let json = try await app.exported("json")
            let decoded = try JSONDecoder().decode([Message].self, from: Data(json.utf8))
            precondition(!json.contains(notice) && !json.contains("searchWithoutPage"))
            precondition(decoded.last == reply.portableCopy && decoded.last?.qualifiedText == reply.text)
            await app.branch(reply)?.value
            let branch = app.current
            precondition(branch.parentThread == parent.id && app.messages.count == 2)
            precondition(app.messages.last?.id != reply.id && app.messages.last?.qualifiedText == reply.qualifiedText)
            let restored = try await store.transcript(branch.id)
            precondition(restored == app.messages && restored.last?.showsPageNotice == true)
            for k in 0..<10 {
                var invalid = reply
                switch k {
                case 0: invalid.role = "user"
                case 1: invalid.complete = false
                case 2: invalid.importedHistory = true
                case 3: invalid.attachmentExcerpt = "Text"
                case 4: invalid.imageLocal = "Image"
                case 5: invalid.text = ""
                case 6: invalid.initialNotes = [InitialNote(id: "n", updated: 1)]
                case 7: invalid.filename = "PDF"
                case 8: invalid.searchWithoutPage = false
                default: invalid.searchWithoutPage = nil; invalid.text = notice
                }
                precondition(!invalid.showsPageNotice && invalid.pageNotice == nil)
                precondition(invalid.qualifiedText == invalid.text && invalid.portableCopy.searchWithoutPage == nil)
            }
            try await store.remove("thread", id: branch.id)
            try await store.remove("thread", id: parent.id)
            print("The local notice survived a reload and a branch. Only human-readable exports added it.")
        }
        do {
            let thread = Conversation(title: "More than one export page")
            let rows = (0..<425).map { index in
                Message(role: "assistant", text: "**Entry \(index)**", time: index + 1,
                        filename: index == 0 ? "first.md" : nil, searchWithoutPage: index == 410 ? true : nil)
            }
            try await store.persist(thread, messages: Array(rows.prefix(220)))
            try await store.persist(thread, messages: Array(rows.dropFirst(220)))
            let app = session()
            app.conversations.append(thread)
            await app.choose(thread)?.value
            precondition(app.messages.count < rows.count && app.hasOlder)
            let markdown = try await app.exported("md")
            let plain = try await app.exported("txt")
            let json = try await app.exported("json")
            let decoded = try JSONDecoder().decode([Message].self, from: Data(json.utf8))
            precondition(decoded == rows.map(\.portableCopy))
            for text in [markdown, plain] {
                precondition(text.contains("**Entry 0**\n\n[first.md]") && text.contains("**Entry 424**"))
                precondition(text.components(separatedBy: rows[410].pageNotice!).count == 2)
            }
            precondition(markdown.hasPrefix("# \(thread.title)\n\n## Vey\n\n"))
            precondition(plain.hasPrefix("\(thread.title)\n\nVey\n\n"))
            app.current.privateMode = true
            app.messages = [Message(role: "user", text: "Only in memory")]
            let temporary = try await app.exported("txt")
            precondition(temporary == thread.title + "\n\nYou\n\nOnly in memory\n\n")
            try await store.remove("thread", id: thread.id)
            print("All 425 stored messages exported in order. A temporary export used only its current in-memory rows.")
        }
        do {
            let s = session()
            let entry = Recall(title: "Cartridge", text: "Look for the ochre package.", pinned: true)
            try await store.save(entry, document: false)
            func check(_ ok: Bool, line: UInt = #line) {
                precondition(ok, "Per-chat note choice failed at line \(line)")
            }
            check(!s.canChangeChatNoteUse)
            await s.choose(a)?.value
            check(s.canChangeChatNoteUse)
            for phase in 0...5 {
                switch phase {
                case 0: s.running = true
                case 1: s.preparing = true
                case 2: s.delivery = "waiting"
                case 3: s.decision = "waiting"
                case 4: s.reviewingLibrary = "active"
                default: s.current.privateMode = true
                }
                check(try await !s.changeChatNoteUse(entry, ignored: true, thread: a.id))
                s.running = false; s.preparing = false; s.delivery = nil; s.decision = nil
                s.reviewingLibrary = nil; s.current.privateMode = false
            }
            let transition = s.choose(b)
            check(s.navigationPending && !s.canChangeChatNoteUse)
            check(try await !s.changeChatNoteUse(entry, ignored: true, thread: a.id))
            await transition?.value
            await s.choose(a)?.value
            check(try await store.ignoredNotes(in: a.id).isEmpty)
            check(try await s.changeChatNoteUse(entry, ignored: true, thread: a.id))
            check(s.reviewingLibrary == nil && s.noteUseRevision == 1)
            check(try await store.ignoredNotes(in: a.id) == [entry.id])
            check(try await !s.changeChatNoteUse(entry, ignored: true, thread: a.id))
            await s.choose(b)?.value
            check(try await !s.changeChatNoteUse(entry, ignored: false, thread: a.id))
            check(try await store.ignoredNotes(in: b.id).isEmpty)
            await s.choose(a)?.value
            await s.branch(message)?.value
            let child = s.current.id
            check(s.current.parentThread == a.id)
            check(try await store.ignoredNotes(in: child) == [entry.id])
            check(try await s.changeChatNoteUse(entry, ignored: false, thread: child))
            check(try await store.ignoredNotes(in: child).isEmpty)
            check(try await store.ignoredNotes(in: a.id) == [entry.id])
            check(try await store.referencedNote(entry.id, in: a.id) == entry)
            let edit = session()
            await edit.choose(a)?.value
            await edit.branch(message, editing: true)?.value
            let empty = edit.current.id
            check(empty != a.id && edit.messages.isEmpty && edit.draft == message.text)
            check(edit.canOwnChatNoteChoices && edit.canChangeChatNoteUse)
            check(try await store.ignoredNotes(in: empty) == [entry.id])
            check(try await edit.changeChatNoteUse(entry, ignored: false, thread: empty))
            check(try await store.ignoredNotes(in: a.id) == [entry.id])
            try await store.remove("thread", id: empty)
            let next = session()
            await next.choose(a)?.value
            check(try await next.changeChatNoteUse(entry, ignored: false, thread: a.id))
            check(try await store.ignoredNotes(in: a.id).isEmpty)
            check(next.reviewingLibrary == nil)
            try await store.remove("thread", id: child)
            try await store.remove("memory", id: entry.id)
        }
        print("Saved note opt-out, transient state guards, independent branches and restoration passed.")
        try await correction(session(), other: b)
        let alpha = "Draft-only A · 文字 🌑"
        let beta = "Draft-only B · テスト"
        do {
            let s = session()
            await s.choose(a)?.value
            s.draft = alpha
            s.previousTools = true
            s.finishedTools = true
            await s.choose(b)?.value
            precondition(s.current.id == b.id && s.draft.isEmpty && s.departure == nil)
            precondition(s.previousTools == nil && s.finishedTools == nil)
            s.draft = beta
            await s.choose(a)?.value
            precondition(s.current.id == a.id && s.draft == alpha && s.current.reviewNextModel != true)
            await s.choose(a, scrollTo: message.id)?.value
            precondition(s.focusedMessage == message.id && s.draft == alpha && s.departure == nil)
            s.draft = ""
            await s.choose(b)?.value
            precondition(s.draft == beta && s.parkedDrafts.isEmpty)
            await s.choose(a)?.value
            precondition(s.draft.isEmpty && s.parkedDrafts.count == 1)
            let hits = try await store.search("Draft-only")
            let serialized = try JSONEncoder().encode(s.prefs)
            let stored = try await store.transcript(b.id)
            precondition(hits.isEmpty && !String(decoding: serialized, as: UTF8.self).contains("Draft-only"))
            precondition(stored.count == 1 && !stored[0].text.contains("Draft-only"))
            let another = session()
            await another.choose(b)?.value
            precondition(another.draft.isEmpty && another.parkedDrafts.isEmpty)
        }
        do {
            let s = session()
            let empty = s.current.id
            s.draft = alpha
            s.fresh()
            precondition(s.current.id != empty && s.parkedDrafts.count == 1)
            s.draft = beta
            let old = s.current.id
            s.prefs.selectedChat = second.id
            s.restoreDraft(empty)
            try await settle(s)
            precondition(s.current.id == empty && s.draft == alpha && s.selected?.id == first.id)
            precondition(s.current.reviewNextModel != true && s.parkedDrafts.first?.id == old)
            let saved = try await store.threads()
            precondition(saved.count == 2 && saved.allSatisfy { $0.id != empty && $0.id != old })
            s.fresh()
            s.prefs.services[0].name = "Cosmetic edit"
            s.restoreDraft(empty)
            try await settle(s)
            precondition(s.current.reviewNextModel != true)
            s.fresh()
            s.prefs.services[0].baseURL = "https://changed.invalid/v1"
            s.restoreDraft(empty)
            try await settle(s)
            precondition(s.current.reviewNextModel == true && s.draft == alpha && s.delivery == nil)
            s.fresh()
            s.restoreDraft(empty)
            try await settle(s)
            precondition(s.current.reviewNextModel == true)
        }
        print("Per-thread recovery, unsent chats, stable recipients, edited services and no durable drafts passed.")
        do {
            let s = session()
            var ids = [String]()
            for n in 0..<Session.parkedDraftCount {
                ids.append(s.current.id)
                s.draft = "Temporary text " + String(n)
                s.fresh()
                precondition(s.departure == nil && s.draft.isEmpty)
            }
            let id = s.current.id
            s.draft = alpha
            s.fresh()
            let prompt = s.departure!
            precondition(s.parkedDrafts.count == Session.parkedDraftCount)
            s.cancelDeparture(prompt.id)
            precondition(s.current.id == id && s.draft == alpha)
            s.restoreDraft(ids[0])
            try await settle(s)
            precondition(s.draft == "Temporary text 0" && s.parkedDrafts.contains { $0.id == id })
            s.fresh()
            let current = s.departure!
            s.confirmDeparture(prompt.id)
            precondition(s.departure?.id == current.id)
            s.confirmDeparture(current.id)
            precondition(s.parkedDrafts.count == Session.parkedDraftCount && s.draft.isEmpty)
        }
        do {
            let s = session()
            for _ in 0..<2 { s.draft = String(repeating: "夢", count: 60_000); s.fresh() }
            s.draft = String(repeating: "夢", count: 60_000)
            s.fresh()
            precondition(s.departure != nil && s.parkedDrafts.count == 2 && s.draft.utf8.count == 180_000)
            s.cancelDeparture(s.departure!.id)
            s.draft = String(repeating: "a", count: 200_001)
            s.fresh()
            precondition(s.departure != nil && s.parkedDrafts.count == 2)
        }
        print("Bounded entry count, UTF-8 size, full-cache swapping and no silent eviction passed.")
        do {
            let s = session()
            let old = s.composerEpoch
            let importer = s.navigationSource
            s.draft = alpha
            precondition(s.acceptsAttachment(from: importer))
            s.fresh()
            let prior = s.parkedDrafts.first!.id
            precondition(!s.acceptsAttachment(from: importer))
            s.editDraft("Late keyboard callback", from: old)
            precondition(s.draft.isEmpty)
            s.restoreDraft(prior)
            try await settle(s)
            s.editDraft("Late callback after return", from: old)
            precondition(s.draft == alpha)
            s.draft = ""
            s.voiceBoundary.dictating = true
            s.fresh()
            let offer = s.departure!
            s.cancelDeparture(offer.id)
            precondition(s.voiceBoundary.dictating)
            s.fresh()
            s.confirmDeparture(s.departure!.id)
            precondition(!s.voiceBoundary.dictating && s.draft.isEmpty)
            s.draft = "   \n"
            s.fresh()
            precondition(s.departure == nil && s.parkedDrafts.isEmpty)
        }
        do {
            let s = session()
            s.prefs.services = [service("on-device", local: true)]
            s.prefs.selectedChat = s.prefs.services[0].id
            var guest = a
            guest.deviceOnly = true
            guest.modelID = s.prefs.selectedChat
            s.current = guest
            s.messages = [message]
            await s.branch(message)?.value
            precondition(s.departure == nil && s.current.parentThread == a.id && s.current.deviceOnly == true)
            let copy = s.current
            s.fresh()
            precondition(s.departure == nil && s.draft.isEmpty && s.current.id != copy.id)
            await s.choose(copy)?.value
            precondition(s.current.id == copy.id && s.departure == nil)
            await s.choose(b)?.value
            precondition(s.current.id == b.id && s.departure == nil)
        }
        print("Stale keyboard callbacks, active dictation and uninterrupted saved local branches passed.")
        do {
            let s = session()
            s.fresh(privateMode: true)
            s.fresh()
            precondition(s.departure == nil && !s.current.privateMode)
            s.fresh(privateMode: true)
            s.draft = alpha
            let prior = s.current.id
            await s.choose(a)?.value
            let choice = s.departure!
            precondition(s.current.id == prior && s.draft == alpha && s.parkedDrafts.isEmpty)
            s.cancelDeparture(choice.id)
            await s.choose(a)?.value
            await s.confirmDeparture(s.departure!.id)?.value
            precondition(s.current.id == a.id && s.draft.isEmpty && s.parkedDrafts.isEmpty)
            s.fresh(privateMode: true)
            s.messages = [message]
            s.fresh()
            precondition(s.departure != nil)
            s.confirmDeparture(s.departure!.id)
            precondition(s.messages.isEmpty && s.parkedDrafts.isEmpty)
            s.prefs.services = [service("on-device", local: true)]
            s.current.deviceOnly = true
            s.current.modelID = "on-device"
            s.messages = [message]
            s.fresh()
            precondition(s.departure == nil && s.messages.isEmpty)
            s.draft = alpha
            s.fresh()
            precondition(s.departure != nil && s.draft == alpha)
            s.confirmDeparture(s.departure!.id)
            precondition(s.parkedDrafts.isEmpty && s.draft.isEmpty)
        }
        do {
            let s = session()
            s.fresh(privateMode: true)
            let initial = s.current.id
            s.draft = alpha
            s.fresh()
            let accepted = s.departure!
            let revision = s.editorRevision
            s.editDraft(alpha, from: s.composerEpoch)
            precondition(s.editorRevision == revision)
            s.confirmDeparture(accepted.id)
            s.cancelDeparture(accepted.id)
            precondition(s.current.id != initial && !s.current.privateMode && s.draft.isEmpty)
            precondition(s.parkedDrafts.isEmpty && s.departure == nil)
        }
        do {
            let s = session()
            let initial = s.current.id
            s.draft = alpha
            s.attachment = Attachment(name: "Fixture", text: "Unsent attachment")
            s.fresh()
            let old = s.departure!
            s.draft += " changed"
            s.draft = alpha
            s.confirmDeparture(old.id)
            precondition(s.current.id == initial && s.draft == alpha && s.attachment != nil)
            s.fresh()
            let previous = s.departure!
            s.prefs.services[0].keyID = "rotated"
            s.confirmDeparture(previous.id)
            precondition(s.current.id == initial && s.attachment != nil && s.draft == alpha)
            s.fresh()
            s.confirmDeparture(s.departure!.id)
            precondition(s.attachment == nil && s.parkedDrafts.isEmpty)
            s.preparing = true
            let oldTicket = s.fileTicket
            s.fresh()
            precondition(s.departure != nil)
            s.confirmDeparture(s.departure!.id)
            precondition(!s.preparing && s.fileTicket != oldTicket)
            s.mode = .research
            s.researchPlan.hasCustomAngle = true
            s.fresh()
            precondition(s.departure != nil)
        }
        print("Private, local, attachment, source-change, delayed file and plan checks passed.")
        do {
            let s = session()
            let prefix = "PrivateMarker-Excluded-Before\n" + String(repeating: "開", count: 12_050)
            let focus = " A\u{301} 👩🏽‍💻\r\nKeep the loading bay closed. 閉鎖中。 "
            let full = prefix + focus + "\nPrivateMarker-Excluded-After"
            s.draft = "Check the last sentence."
            s.attachment = Attachment(name: "PrivateMarker-name", text: full)
            let prior = s.reviewAttachment()!
            let initialID = s.attachment!.id
            let selection = (full as NSString).range(of: focus)
            precondition(selection.location > 12_000)
            let emoji = (full as NSString).range(of: "👩🏽‍💻")
            let newline = (full as NSString).range(of: "\r\n")
            for range in [NSRange(location: 0,length: 0), NSRange(location: -1,length: 1),
                          NSRange(location: NSNotFound,length: 1), NSRange(location: 1,length: Int.max),
                          NSRange(location: emoji.location,length: 1), NSRange(location: emoji.location,length: 2),
                          NSRange(location: newline.location,length: 1), NSRange(location: newline.location + 1,length: 8),
                          NSRange(location: emoji.location + 1,length: 6),
                          NSRange(location: selection.location + 1,length: 1),
                          NSRange(location: selection.location,length: 1)] {
                precondition(!s.keepAttachmentSelection(range, in: prior))
                precondition(s.attachment?.id == initialID)
            }
            s.delivery = "pending"
            precondition(!s.keepAttachmentSelection(selection,in: prior))
            s.delivery = nil
            s.running = true
            precondition(!s.canUpdateAttachment(prior))
            s.running = false
            s.prefs.selectedChat = second.id
            precondition(!s.canUpdateAttachment(prior))
            s.prefs.selectedChat = first.id
            precondition(prior.focus == nil && s.keepAttachmentSelection(selection, in: prior, focus: emoji))
            let outbound = s.attachment!.outbound
            precondition(outbound.text?.utf8.elementsEqual(focus.utf8) == true && outbound.original == nil)
            precondition(outbound.id != initialID && outbound.name == "Attachment excerpt")
            precondition(s.draft == "Check the last sentence." && !s.canUpdateAttachment(prior))
            let selected = s.reviewAttachment()!
            precondition(selected.isExcerpt && selected.attached == focus && selected.text == full)
            precondition(selected.selection == selection && selected.focus == emoji)
            let secondHit = (full as NSString).range(of: "K")
            precondition(s.keepAttachmentSelection(selection, in: selected, focus: secondHit))
            let retargeted = s.reviewAttachment()!
            precondition(retargeted.focus == secondHit && !s.canUpdateAttachment(selected))
            precondition(s.attachment?.id == outbound.id && retargeted.attached.utf8.elementsEqual(focus.utf8))
            let sentence = (full as NSString).range(of: "Keep the loading bay closed. 閉鎖中。")
            precondition(s.keepAttachmentSelection(sentence, in: retargeted))
            let adjusted = s.reviewAttachment()!
            precondition(adjusted.selection == sentence && adjusted.focus == secondHit)
            let narrowed = (full as NSString).range(of: "閉鎖中。")
            precondition(s.keepAttachmentSelection(narrowed, in: adjusted))
            precondition(!s.restoreAttachment(selected))
            let again = s.reviewAttachment()!
            precondition(again.attached == "閉鎖中。" && again.selection == narrowed && again.focus == nil)
            precondition(s.attachment?.id != outbound.id)
            let message = Message(role: "user", text: s.draft, filename: outbound.name, attachmentExcerpt: outbound.text)
            let record = try JSONEncoder().encode(message)
            precondition(!String(decoding: record, as: UTF8.self).contains("PrivateMarker"))
            let saved = Conversation(title: "Selection review", modelID: first.id)
            try await store.persist(saved, messages: [message])
            let restored = try await store.transcript(saved.id)
            precondition(restored.last?.attachmentExcerpt?.utf8.elementsEqual(focus.utf8) == true)
            precondition(s.restoreAttachment(again))
            precondition(s.attachment?.text?.utf8.elementsEqual(full.utf8) == true)
            precondition(s.attachment?.name == "PrivateMarker-name" && s.attachment?.original == nil)
            precondition(!s.restoreAttachment(again) && s.attachment?.id != initialID)
            for target in [NSRange(location: selection.location - 1, length: 1),
                           NSRange(location: NSMaxRange(selection), length: 1),
                           NSRange(location: NSNotFound, length: 1), NSRange(location: -1, length: 1),
                           NSRange(location: emoji.location, length: Int.max),
                           NSRange(location: emoji.location, length: 2),
                           NSRange(location: emoji.location + 1, length: emoji.length - 1),
                           NSRange(location: newline.location + 1, length: 1),
                           NSRange(location: secondHit.location, length: 0),
                           NSRange(location: secondHit.location, length: 2)] {
                precondition(s.keepAttachmentSelection(selection, in: s.reviewAttachment()!, focus: target))
                let reviewed = s.reviewAttachment()!
                precondition(reviewed.focus == nil && reviewed.selection == selection)
                precondition(reviewed.attached.utf8.elementsEqual(focus.utf8))
            }
            precondition(s.keepAttachmentSelection(selection, in: s.reviewAttachment()!, focus: emoji))
            precondition(s.restoreAttachment(s.reviewAttachment()!))
            let valid = s.reviewAttachment()!
            precondition(valid.focus == nil && valid.selection == nil)
            s.attachment = nil
            precondition(!s.keepAttachmentSelection(selection, in: valid))
            s.attachment = Attachment(name: "Same word", text: "word and word")
            let identical = s.reviewAttachment()!
            let last = NSRange(location: 9, length: 4)
            let hit = NSRange(location: last.location, length: 1)
            precondition(s.keepAttachmentSelection(last, in: identical, focus: hit))
            let lastReview = s.reviewAttachment()!
            precondition(lastReview.selection == last && lastReview.attached == "word" && lastReview.focus == hit)
            s.loadingToken = uuid()
            precondition(!s.restoreAttachment(lastReview))
            s.attachment = Attachment(name: "Same word", text: "word and word")
            precondition(s.reviewAttachment()?.focus == nil)
            s.attachment = Attachment(name: "Photo", image: Data([1]), mime: "image/png")
            precondition(s.reviewAttachment() == nil)
            s.attachment = Attachment(name: "Transfer", text: TransferMarker.header + ".." + String(repeating: "A", count: 60))
            precondition(s.reviewAttachment() == nil)
            s.current.privateMode = true
            s.attachment = Attachment(name: "Notes", text: "private preview")
            let temporary = s.reviewAttachment()!
            s.current.privateMode = false
            precondition(!s.canUpdateAttachment(temporary))
        }
        print("Attachment preview, exact excerpt, restore, invalidation and local history boundaries passed.")
        do {
            let s = session()
            await s.choose(a)?.value
            s.running = true
            s.draft = alpha
            let token = s.token
            await s.choose(a, scrollTo: message.id)?.value
            precondition(s.running && s.token == token && s.departure == nil && s.draft == alpha)
            await s.choose(b)?.value
            let choice = s.departure!
            precondition(s.token == token && s.running && s.stopped == 0 && !s.maySend)
            s.cancelDeparture(choice.id)
            precondition(s.running && s.draft == alpha && s.current.id == a.id)
            await s.choose(b)?.value
            let stale = s.departure!
            s.token = uuid()
            await s.confirmDeparture(stale.id)?.value
            precondition(s.running && s.current.id == a.id && s.stopped == 0)
            await s.choose(b)?.value
            await s.confirmDeparture(s.departure!.id)?.value
            precondition(!s.running && s.token != token && s.stopped > 0 && s.current.id == b.id)
            await s.choose(a)?.value
            precondition(s.draft == alpha)
            s.reviewingLibrary = "awaiting-check"
            s.fresh()
            s.confirmDeparture(s.departure!.id)
            precondition(s.reviewingLibrary == nil && s.draft.isEmpty && s.current.id != a.id)
        }
        do {
            let s = session()
            await s.choose(a)?.value
            s.draft = alpha
            s.panel = .library
            s.openFromLibrary(b, message: nil)
            precondition(s.navigationPending && !s.maySend && !s.mayAcceptShare)
            s.draft = beta
            s.navigationPanelDismissed()
            try await settle(s)
            precondition(s.current.id == a.id && s.draft == beta && s.departure == nil)
            s.panel = .library
            s.openFromLibrary(b, message: nil)
            s.navigationPanelDismissed()
            try await settle(s)
            precondition(s.current.id == b.id && s.draft.isEmpty)
            await s.choose(a)?.value
            precondition(s.draft == beta)
            s.attachment = Attachment(name: "Attachment")
            await s.choose(b)?.value
            let delayed = s.confirmDeparture(s.departure!.id)
            s.draft = "Later edit"
            await delayed?.value
            precondition(s.current.id == a.id && s.draft == "Later edit" && !s.changingChat)
            s.attachment = nil
            await s.choose(Conversation(title: "Removed"))?.value
            precondition(s.error != nil && s.current.id == a.id && s.draft == "Later edit")
        }
        print("Same-chat jumps, running tasks, stale replies, failed loads and deferred selections passed.")
        do {
            let s = session()
            let queue = DraftInbox.shared
            let owner = UUID()
            try queue.offer(.plain("Incoming"))
            let item = queue.claim(owner)!
            let original = s.current.id
            UserDefaults.standard.items["vey.action"] = "draft"
            s.handleShortcut()
            precondition(s.current.id == original && s.departure == nil)
            precondition(queue.consume(item.id, by: owner))
            s.handleShortcut()
            precondition(s.current.id == original)
            s.draft = alpha
            let prior = s.boundaryUnderTest
            let file = s.navigationSource
            s.prefs.services[0].model = "different"
            precondition(prior != s.boundaryUnderTest && !s.acceptsAttachment(from: file))
            s.panel = .tasks
            s.insertReminder("Reminder")
            precondition(s.draft == alpha + "\n\nReminder" && s.panel == nil)
            UserDefaults.standard.items["vey.action"] = "draft"
            s.handleShortcut()
            precondition(s.current.id != original && s.draft.isEmpty)
            s.restoreDraft(original)
            try await settle(s)
            precondition(s.draft == alpha + "\n\nReminder")
        }
        do {
            let s = session()
            await s.choose(a)?.value
            s.draft = alpha
            await s.branch(message, editing: true)?.value
            precondition(s.current.parentThread == a.id && s.draft == message.text)
            let copy = s.current
            let disk = try await store.transcript(copy.id)
            precondition(disk.isEmpty)
            await s.choose(a)?.value
            precondition(s.draft == alpha)
            s.delete(copy)
            let remove = s.departure!
            s.cancelDeparture(remove.id)
            precondition(s.parkedDrafts.contains { $0.id == copy.id })
            s.delete(copy)
            await s.confirmDeparture(s.departure!.id)?.value
            precondition(!s.parkedDrafts.contains { $0.id == copy.id })
            precondition(s.current.id == a.id && s.draft == alpha)
            s.delete(a)
            await s.confirmDeparture(s.departure!.id)?.value
            precondition(s.current.id != a.id && s.draft.isEmpty && !s.parkedDrafts.contains { $0.id == a.id })
            let lookup = try await store.search("Draft-only")
            precondition(lookup.isEmpty)
        }
        print("Shortcut ownership, reminder append, branch isolation, deletion and durable search checks passed.")
    }
}
