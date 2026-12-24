import Foundation

struct UserTurn: Sendable {
    let conversation: Conversation
    let history: [Message]
    let research: Bool
    let image: Data?
    let mime: String?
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
        var context = ModelHistory(rows: turn.history)
        let useEarlier =
            !turn.conversation.privateMode && prefs.singleTimeline && prefs.longID == turn.conversation.id
            && prefs.retrieveEarlier
        if !turn.conversation.privateMode, let last = turn.history.last {
            context = try await store.recent(
                thread: turn.conversation.id, endingAt: last.id, budget: prefs.contextBudget,
                includeEarlier: false, query: turn.query)
        }
        var memories = [Recall](), documents = [Recall]()
        if !turn.conversation.privateMode {
            if prefs.useMemory {
                memories = try await store.recalls().filter { $0.available(in: turn.conversation.id) }
            }
            if prefs.useDocuments {
                documents = try await store.recalls(true).filter { $0.available(in: turn.conversation.id) }
            }
        }
        for msg in context.rows.suffix(12) {
            if let text = msg.attachmentExcerpt, !text.isEmpty {
                documents.insert(Recall(title: msg.filename ?? "Attachment", text: text), at: 0)
            }
        }
        let exchangeID = turn.history.last?.id ?? uuid()
        var bench = ToolBench(
            prefs: prefs, store: store, memories: memories, documents: documents, events: events, allow: allow,
            exchangeID: exchangeID, privateMode: turn.conversation.privateMode, scope: turn.conversation.id)
        if prefs.enabledTools && (first.useTools || (prefs.autoFallback && routes.contains(where: { $0.useTools })))
        {
            if !prefs.ordered(.mcp).isEmpty { await events(.phase(L("Finding relevant tools"))) }
            try await bench.setup(turn.query, research: turn.research)
        }
        var sendable = context.rows.filter { $0.complete && !$0.promptText.isEmpty }
        while sendable.first?.role == "assistant" { sendable.removeFirst() }
        var history: [Object] = sendable.map {
            let text =
                $0.attachmentExcerpt == nil
                ? $0.text
                : $0.text + "\n\n<attachment>\n" + ($0.attachmentExcerpt ?? "").prefixString(12000)
                    + "\n</attachment>"
            return ["role": $0.role, "content": text]
        }
        guard history.last?.string("role") == "user" else { throw VeyFault.malformed }
        if turn.research {
            let research = Research(prefs: prefs, service: first, events: events, authorize: allow)
            let draft = try await research.collect(question: turn.query, documents: documents)
            history[history.count - 1]["content"] = draft
        }
        let instructions = [prefs.instructions, turn.conversation.instructions].filter { !$0.isEmpty }.joined(
            separator: "\n")
        let localContext = HistoryNotes.passages(
            context, checkpoint: turn.conversation.checkpoint, budget: prefs.contextBudget)
        let sharedNotes = try memories.prefix(350).map { try Encode.object($0) }
        var input: Object = [
            "op": "prepare", "scope": turn.conversation.id, "messages": history, "instructions": instructions,
            "depth": prefs.effort,
            "description": prefs.description, "budget": prefs.contextBudget, "research": turn.research,
            "checkpoint": context.truncated ? "" : turn.conversation.checkpoint, "tools": !bench.selected.isEmpty,
            "memories": localContext + sharedNotes,
        ]
        if turn.conversation.privateMode { input["memory_enabled"] = false }
        var prep = try Native.agent(input)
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
        let globalIDs = used.filter { $0 != HistoryNotes.checkpointID && $0 != HistoryNotes.passageID }
        if !globalIDs.isEmpty { await events(.notice("\(globalIDs.count) · " + L("Saved notes used"))) }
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
        let routes = prefs.ordered(.chat, preferred: turn.conversation.modelID ?? prefs.selectedChat)
        let (prep, base, bench) = try await prepare(turn, routes: routes)
        var index = 0, alternate = false, hasStarted = false
        while index < routes.count {
            try Task.checkCancellation()
            let service = routes[index]
            let route = try prefs.route(service, alternate: alternate)
            await events(.route(service.title))
            var messages = base
            do {
                let exchange = try Exchange()
                for round in 0...prefs.maxRounds {
                    try Task.checkCancellation()
                    await events(
                        .phase(round == 0 ? L("Connecting to") + " " + service.title : L("Reading tool results")))
                    var started = [String: Task<Object, Error>]()
                    defer { for task in started.values { task.cancel() } }
                    let available = service.useTools && round < prefs.maxRounds ? bench.selected : []
                    let selection = bench
                    let answer = try await ChatTransport.receive(
                        exchange, route: route, service: service, system: prep.string("system"),
                        messages: messages, tools: available, effort: prep.string("depth"), stream: service.stream,
                        incremental: prefs.incremental,
                        budget: ["high", "max"].contains(prep.string("depth")) ? 16384 : 8192,
                        onDelta: { value in
                            hasStarted = true
                            await events(.delta(value))
                        },
                        onCall: { call in
                            let key = call.string("id")
                            if !available.isEmpty && selection.canBegin(call) && !key.isEmpty && started[key] == nil
                                && started.count < 8
                            {
                                hasStarted = true
                                started[key] = Task { try await selection.run(call) }
                            }
                        })
                    let u = answer.usage
                    await events(
                        .usage(u.integer("inputTokens"), u.integer("outputTokens"), u.integer("cachedTokens")))
                    if answer.incomplete { await events(.notice(L("The model reached its output limit."))) }
                    if answer.calls.isEmpty { return }
                    guard !available.isEmpty, !answer.incomplete else { throw VeyFault.native("limit") }
                    hasStarted = true
                    messages.append(["role": "assistant", "content": answer.text, "calls": answer.calls])
                    let next = try Native.agent([
                        "op": "advance", "messages": messages, "round_limit": prefs.maxRounds, "call_limit": 24,
                    ])
                    guard next.string("action") == "tools" else { throw VeyFault.native("limit") }
                    for call in next.objects("pending") {
                        try Task.checkCancellation()
                        let result: Object
                        if let job = started[call.string("id")] {
                            result = try await job.value
                        } else {
                            result = try await bench.run(call)
                        }
                        messages.append(result)
                    }
                    if !answer.text.isEmpty { await events(.delta("\n\n")) }
                    if prefs.description == "delegate" && !turn.conversation.privateMode {
                        await summarize(answer.calls)
                    }
                }
                throw VeyFault.native("limit")
            } catch {
                try Task.checkCancellation()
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
    private func summarize(_ calls: [Object]) async {
        guard let selected = prefs.narrator,
            let s = prefs.ordered(.chat).first(where: { $0.id == selected })
        else { return }
        // Only activity descriptors cross this boundary. Arguments and results stay in the exchange.
        let facts =
            calls.map {
                [
                    "type": "result", "label": $0.string("name").prefixString(80),
                    "summary": L("Tool response received"),
                ]
            }
            + [["type": "start", "label": L("Reading tool results")]]
        guard let args = try? Native.agent(["op": "progress", "events": facts, "locale": Language.code]),
            !args.string("system").isEmpty
        else { return }
        let text = try? await ChatTransport.short(
            s, prefs: prefs, system: args.string("system"), messages: args.objects("messages"), limit: 150)
        if let text, !text.isEmpty { await events(.phase(text.prefixString(300))) }
    }
}
