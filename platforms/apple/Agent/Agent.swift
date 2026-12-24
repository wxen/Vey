import Foundation

struct UserTurn: Sendable {
    let conversation: Conversation
    let history: [Message]
    let research: Bool
    let image: Data?
    let mime: String?
    var researchPlan = ResearchPlan()
    var query: String { history.last?.text ?? "" }
}

/// One worker owns its in-memory tool context. The UI receives only public events.
struct Agent {
    let prefs: Preferences
    let store: LocalStore
    let events: EventSink
    let allow: Permission

    /// Exposed separately for offline regression tests of real prompt inputs.
    func prepare(_ turn: UserTurn, routes: [Service]) async throws -> (Object, [Object], ToolBench) {
        guard let first = routes.first else { throw VeyFault.noProvider }
        let selected = self.prefs.forChat(preferred: first.id, requireLocal: turn.conversation.deviceOnly == true)
        if first.isLocalChat || turn.conversation.deviceOnly == true {
            guard selected.isLocalTurn, selected.services.first == first else { throw VeyFault.disabled }
            _ = try first.validated()
        }
        let prefs = turn.research
            ? turn.researchPlan.settings(selected, privateMode: turn.conversation.privateMode) : selected
        let instructions = [prefs.instructions, turn.conversation.instructions].filter { !$0.isEmpty }.joined(
            separator: "\n")
        if turn.research {
            try turn.researchPlan.preflight(
                question: turn.query, instructions: instructions, budget: prefs.contextBudget)
        }
        var context = ModelHistory(rows: turn.history)
        let useEarlier =
            !turn.conversation.privateMode && prefs.singleTimeline && prefs.longID == turn.conversation.id
            && prefs.retrieveEarlier
        if !turn.conversation.privateMode, let last = turn.history.last {
            context = try await store.recent(
                thread: turn.conversation.id, endingAt: last.id, budget: prefs.contextBudget,
                includeEarlier: false, query: turn.query)
        }
        var notes = RecallWindow(), files = RecallWindow()
        let scope = turn.conversation.id
        if !turn.conversation.privateMode {
            if prefs.useMemory {
                notes = try await store.matching(false, query: turn.query, thread: scope)
            }
            if prefs.useDocuments {
                if turn.research, let selected = turn.researchPlan.documents {
                    files = try await store.selectedDocuments(selected, thread: scope)
                } else {
                    files = try await store.matching(true, query: turn.query, thread: scope)
                }
            }
            if notes.limited || files.limited {
                await events(
                    .notice(L("The local search reached its size limit. Some older records may be missing.")))
            }
        }
        let memories = notes.items
        var attachments = [Recall]()
        for msg in context.rows.suffix(12) {
            if let text = msg.attachmentExcerpt, !text.isEmpty {
                attachments.insert(Recall(id: msg.id, title: msg.filename ?? "Attachment", text: text), at: 0)
            }
        }
        let documents = attachments + files.items
        let exchangeID = turn.history.last?.id ?? uuid()
        var bench = ToolBench(
            prefs: prefs, store: store, memories: memories, documents: documents, events: events, allow: allow,
            exchangeID: exchangeID, privateMode: turn.conversation.privateMode, scope: turn.conversation.id)
        bench.hasNotes = notes.hasEligibleRecords
        bench.hasFiles = files.hasEligibleRecords
        bench.restrictedDocuments = turn.research && turn.researchPlan.documents != nil
        bench.attachmentCount = attachments.count
        if prefs.enabledTools && (first.useTools || (prefs.autoFallback && routes.contains(where: { $0.useTools })))
        {
            if !prefs.toolServers(for: turn.query).isEmpty { await events(.phase(L("Finding relevant tools"))) }
            try await bench.setup(turn.query, research: turn.research)
        }
        var sendable = context.rows.filter { $0.complete && !$0.promptText.isEmpty }
        while sendable.first?.role == "assistant" { sendable.removeFirst() }
        let history: [Object] = sendable.map {
            let text =
                $0.attachmentExcerpt == nil
                ? $0.text
                : $0.text + "\n\n<attachment>\n" + ($0.attachmentExcerpt ?? "").prefixString(12000)
                    + "\n</attachment>"
            return ["role": $0.role, "content": text]
        }
        guard history.last?.string("role") == "user" else { throw VeyFault.malformed }
        var researchDraft: ResearchDraft?
        if turn.research {
            let research = Research(prefs: prefs, service: first, events: events, authorize: allow)
            researchDraft = try await research.collect(
                question: turn.query, documents: documents,
                attachedID: turn.history.last?.attachmentExcerpt == nil ? nil : turn.history.last?.id,
                scope: turn.conversation.id, plan: turn.researchPlan, store: store, attachmentCount: attachments.count)
        }
        let localContext = HistoryNotes.passages(
            context, checkpoint: turn.conversation.checkpoint, budget: prefs.contextBudget)
        let sharedNotes = try memories.map { try Encode.object($0) }
        var input: Object = [
            "op": "prepare", "scope": turn.conversation.id, "messages": history, "instructions": instructions,
            "depth": prefs.effort,
            "description": prefs.description, "budget": prefs.contextBudget, "research": turn.research,
            "checkpoint": context.truncated ? "" : turn.conversation.checkpoint, "tools": !bench.selected.isEmpty,
            "memories": localContext + sharedNotes,
        ]
        if turn.research { input["retrieval_query"] = turn.query }
        if turn.conversation.privateMode { input["memory_enabled"] = false }
        var prep: Object
        if let draft = researchDraft {
            let (projection, reduced) = try draft.prepare(&input)
            prep = projection
            if reduced { await events(.notice(L("Research excerpts were shortened to fit the selected context."))) }
        } else {
            prep = try Native.agent(input)
        }
        // The SDK can compact a page that already fits the storage byte cap.
        // Search only the older portion and only in the selected ongoing chat.
        let omitted = prep.integer("omitted_messages")
        if useEarlier && (context.truncated || omitted > 0) && sendable.indices.contains(omitted) {
            let lookup = try await store.earlier(
                thread: turn.conversation.id, before: sendable[omitted].time, query: turn.query)
            context.anchors = lookup.0
            context.limited = lookup.1
            if !lookup.0.isEmpty {
                var expanded = context
                expanded.truncated = true
                let earlier = HistoryNotes.passages(
                    expanded, checkpoint: turn.conversation.checkpoint, budget: prefs.contextBudget)
                input["memories"] = earlier + sharedNotes
                input["checkpoint"] = ""
                prep = try Native.agent(input)
            }
        }
        let used = prep["used_memories"] as? [String] ?? []
        bench.evidence = researchDraft?.evidence ?? RequestEvidence()
        bench.evidence.memories = memories.filter { used.contains($0.id) }
        try await bench.evidence.validation(in: store, thread: scope)?()
        let globalIDs = used.filter { $0 != HistoryNotes.checkpointID && $0 != HistoryNotes.passageID }
        let initialNotes = InitialNote.selection(
            globalIDs, from: memories, thread: scope, privateMode: turn.conversation.privateMode)
        if !initialNotes.isEmpty {
            await events(.initialNotes(initialNotes))
            await events(.notice("\(initialNotes.count) · " + L("Saved notes included")))
        }
        if used.contains(HistoryNotes.passageID) {
            await events(.notice("\(context.anchors.count) · " + L("Earlier messages referenced")))
        }
        let flags = prep["notes"] as? [String] ?? []
        if used.contains(HistoryNotes.checkpointID) || flags.contains("checkpoint") {
            await events(.notice(L("Chat checkpoint included")))
        }
        if context.limited {
            await events(.notice(L("Earlier history search was limited to preserve performance.")))
        }
        if context.truncated && prep.integer("omitted_messages") == 0 {
            await events(.notice(L("The reply uses a limited window of this chat.")))
        }
        if prep.integer("omitted_messages") > 0 {
            await events(.notice("\(prep.integer("omitted_messages")) · " + L("Older messages kept locally")))
        }
        if prefs.diagnostics {
            await events(
                .detail(
                    "\(prep.integer("estimated_tokens")) " + L("estimated input tokens") + " · "
                        + prep.string("depth")))
            if !bench.selected.isEmpty {
                await events(.detail(bench.selected.map { $0.string("name") }.joined(separator: ", ")))
            }
        }
        var base = prep.objects("messages")
        guard !base.isEmpty else { throw VeyFault.malformed }
        if let image = turn.image {
            let parts: [Object] = [
                ["type": "text", "text": base.last!.string("content")],
                ["type": "image", "mimeType": turn.mime ?? "image/jpeg", "data": image.base64EncodedString()],
            ]
            base[base.count - 1]["content"] = parts
        }
        return (prep, base, bench)
    }

    func run(_ turn: UserTurn) async throws {
        let preferred = turn.conversation.modelID ?? prefs.selectedChat
        let settings = prefs.forChat(preferred: preferred, requireLocal: turn.conversation.deviceOnly == true)
        let instance = Agent(prefs: settings, store: store, events: events, allow: allow)
        try await instance.execute(turn, preferred: preferred)
    }

    private func execute(_ turn: UserTurn, preferred: String?) async throws {
        var routes = prefs.ordered(.chat, preferred: preferred)
        // Never treat a local handler as an implicit backup for an external chat.
        if routes.first?.isLocalChat != true { routes.removeAll(where: \.isLocalChat) }
        let (prep, base, bench) = try await prepare(turn, routes: routes)
        var index = 0, alternate = false, hasStarted = false
        while index < routes.count {
            try Task.checkCancellation()
            let service = routes[index]
            let route = try prefs.route(service, alternate: alternate)
            await events(.route(service.title))
            var messages = base
            var evidence = bench.evidence
            do {
                let exchange = try Exchange()
                var lastReview: ActivityReview?
                for round in 0...prefs.maxRounds {
                    try Task.checkCancellation()
                    var reporter: Task<Void, Never>?
                    if let review = lastReview {
                        await events(.review(review))
                        reporter = startReporter(review, privateMode: turn.conversation.privateMode)
                    } else {
                        await events(.phase(L("Connecting to") + " " + service.title))
                    }
                    var started = [String: Task<ToolDelivery, Error>]()
                    defer {
                        reporter?.cancel()
                        for task in started.values { task.cancel() }
                    }
                    let available = service.useTools && round < prefs.maxRounds ? bench.selected : []
                    let selection = bench
                    let validate = evidence.validation(in: store, thread: bench.scope)
                    try await validate?()
                    let answer = try await ChatTransport.receive(
                        exchange, route: route, service: service, system: prep.string("system"),
                        messages: messages, tools: available, effort: prep.string("depth"), stream: service.stream,
                        incremental: prefs.incremental,
                        budget: service.isLocalConnector ? 2048
                            : (["high", "max"].contains(prep.string("depth")) ? 16384 : 8192),
                        validate: validate,
                        onDelta: { value in
                            reporter?.cancel()
                            hasStarted = true
                            await events(.delta(value))
                        },
                        onCall: { call in
                            reporter?.cancel()
                            let key = call.string("id")
                            if !available.isEmpty && selection.canBegin(call) && !key.isEmpty && started[key] == nil
                                && started.count < 8
                            {
                                hasStarted = true
                                started[key] = Task { try await selection.run(call) }
                            }
                        })
                    reporter?.cancel()
                    let u = answer.usage
                    if prefs.diagnostics && !turn.conversation.privateMode,
                        let settings = answer.effortReceipt
                    {
                        let field = settings.field ?? L("Vey instructions only")
                        let value = settings.value.map { " = " + $0 } ?? ""
                        await events(.detail(L("API effort") + " · " + field + value))
                    }
                    await events(
                        .usage(u.integer("inputTokens"), u.integer("outputTokens"), u.integer("cachedTokens")))
                    if answer.incomplete {
                        await events(.incomplete)
                        await events(.notice(L("The model reached its output limit.")))
                    }
                    if answer.refused { await events(.refused(service.id)) }
                    if answer.calls.isEmpty { return }
                    guard !available.isEmpty, !answer.incomplete else { throw VeyFault.native("limit") }
                    hasStarted = true
                    messages.append(["role": "assistant", "content": answer.text, "calls": answer.calls])
                    let next = try Native.agent([
                        "op": "advance", "messages": messages, "round_limit": prefs.maxRounds, "call_limit": 24,
                    ])
                    guard next.string("action") == "tools" else { throw VeyFault.native("limit") }
                    var outcomes = [ToolOutcome]()
                    for call in next.objects("pending") {
                        try Task.checkCancellation()
                        let result: ToolDelivery
                        if let job = started[call.string("id")] {
                            result = try await job.value
                        } else {
                            result = try await bench.run(call)
                        }
                        messages.append(result.message)
                        evidence.append(result.evidence)
                        outcomes.append(result.outcome)
                    }
                    if !answer.text.isEmpty { await events(.delta("\n\n")) }
                    lastReview = ActivityReview(outcomes)
                }
                throw VeyFault.native("limit")
            } catch {
                try Task.checkCancellation()
                if case VeyFault.native("provider_refused") = error {
                    await events(.refused(service.id))
                    await events(.delta(L("The provider declined the request.")))
                    return
                }
                let next = ChatTransport.next(
                    error, hasKey: !alternate && service.alternateKeyID != nil,
                    hasProvider: prefs.autoFallback && index + 1 < routes.count, started: hasStarted)
                switch next {
                case "next_key":
                    alternate = true
                    await events(.notice(L("Quota reached. Trying the backup key.")))
                case "next_provider":
                    index += 1
                    alternate = false
                    await events(.notice(L("Service unavailable. Trying the next configured route.")))
                default: throw error
                }
            }
        }
        throw VeyFault.noProvider
    }
    func startReporter(_ review: ActivityReview, privateMode: Bool) -> Task<Void, Never>? {
        guard !privateMode, prefs.description == "delegate", prefs.theme.showToolActivity,
            let selected = prefs.narrator,
            let narrator = prefs.ordered(.chat).first(where: { $0.id == selected })
        else { return nil }
        let settings = prefs
        let locale = Language.code
        return review.describeWhenNeeded(
            { item in
                let args = try item.request(locale: locale)
                guard !args.string("system").isEmpty else { return "" }
                var service = narrator
                service.timeout = min(service.timeout, 8)
                return try await ChatTransport.short(
                    service, prefs: settings, system: args.string("system"),
                    messages: args.objects("messages"), limit: 150)
            }, events: events)
    }
}
