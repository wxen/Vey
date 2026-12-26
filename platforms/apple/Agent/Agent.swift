import Foundation

struct UserTurn: Sendable {
    let conversation: Conversation
    let history: [Message]
    let research: Bool
    let image: Data?
    let mime: String?
    var researchPlan = ResearchPlan()
    /// Normal chat can be prepared with an uncommitted last message. The host
    /// writes it only after routing and consent, immediately before dispatch.
    var staged = false
    // A normal send names one model. A different provider is a distinct disclosure.
    var verifyBackup = false
    var query: String { history.last?.text ?? "" }
    var previousInstruction: String? { TurnContextPolicy.previous(in: history.dropLast()) }
    var runsAnalyses: Bool { research && researchPlan.runsAnalyses }
    func resolved() -> Self {
        guard research else { return self }
        var copy = self
        copy.researchPlan = researchPlan.resolved(for: query)
        return copy
    }
}

/// One worker owns its in-memory tool context. The UI receives only public events.
struct Agent {
    let prefs: Preferences
    let store: LocalStore
    let events: EventSink
    let allow: Permission

    /// Exposed separately for offline regression tests of real prompt inputs.
    func prepare(_ turn: UserTurn, routes: [Service]) async throws -> (Object, [Object], ToolBench) {
        let turn = turn.resolved()
        guard let first = routes.first else { throw VeyFault.noProvider }
        guard !turn.research || (turn.researchPlan.valid && !(turn.runsAnalyses && turn.staged)) else {
            throw VeyFault.config
        }
        let policy = TurnContextPolicy(turn.query, previous: turn.previousInstruction)
        let selected = policy.applying(to: self.prefs.forChat(
            preferred: first.id, requireLocal: turn.conversation.deviceOnly == true))
        if first.isLocalChat || turn.conversation.deviceOnly == true {
            guard selected.isLocalTurn, selected.services.first == first else { throw VeyFault.disabled }
            _ = try first.validated()
        }
        var prefs = turn.research
            ? turn.researchPlan.settings(selected, privateMode: turn.conversation.privateMode) : selected
        prefs.contextBudget = prefs.boundedInput
        let mayUseLonger = prefs.canRouteLonger && !turn.research && turn.image == nil && !first.isLocalChat
        let readBudget = first.totalWindow > 0 && !mayUseLonger
            ? min(prefs.contextBudget, first.totalWindow) : prefs.contextBudget
        let threadInstructions = policy.currentOnly ? "" : turn.conversation.instructions
        let checkpoint = policy.currentOnly ? "" : turn.conversation.checkpoint
        let instructions = [prefs.instructions, threadInstructions].filter { !$0.isEmpty }.joined(
            separator: "\n")
        if turn.runsAnalyses {
            let receipt = try ResearchWorkerReceipt(turn.researchPlan.worker, for: first)
            let main = try ModelCapacity(first, depth: prefs.effort == "auto" ? "high" : prefs.effort)
            try turn.researchPlan.preflight(
                question: turn.query, instructions: instructions,
                budget: main.available(prefs.boundedInput), workerBudget: receipt.inputBudget(prefs.boundedInput),
                instructionProfile: first.instructionProfile)
        }
        var context = ModelHistory(rows: turn.history)
        if policy.currentOnly {
            context = ModelHistory(rows: Array(turn.history.suffix(1)))
        } else if turn.conversation.privateMode {
            context = ModelHistory.bounded(turn.history, budget: readBudget)
        }
        let useEarlier =
            !turn.conversation.privateMode && prefs.singleTimeline && prefs.longID == turn.conversation.id
            && prefs.retrieveEarlier
        if !policy.currentOnly, !turn.conversation.privateMode, let last = turn.history.last {
            let anchor = turn.staged ? turn.history.dropLast().last(where: { $0.complete }) : last
            if let anchor {
                context = try await store.recent(
                    thread: turn.conversation.id, endingAt: anchor.id, budget: readBudget,
                    includeEarlier: false, query: turn.query)
                if turn.staged {
                    context.rows.append(last)
                    if context.rows.count > 12_288 {
                        context.rows.removeFirst()
                        context.truncated = true
                    }
                }
            } else { context = ModelHistory(rows: [last]) }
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
        bench.researchCanReadLinks = turn.research && turn.researchPlan.search
            && turn.researchPlan.followUpTools && turn.researchPlan.readLinks && prefs.enabledTools
        bench.hasNotes = notes.hasEligibleRecords
        bench.hasFiles = files.hasEligibleRecords
        bench.restrictedDocuments = turn.research && turn.researchPlan.documents != nil
        bench.attachmentCount = attachments.count
        // A previous file can survive outside the twelve-message document index.
        // Exclude the typed reader before its schema enters routing estimates.
        bench.externalContext = turn.image != nil || context.rows.contains { $0.attachmentExcerpt?.isEmpty == false }
        bench.chat = first
        if prefs.enabledTools && prefs.maxRounds > 0
            && (first.useTools || (prefs.autoFallback && routes.contains(where: { $0.useTools })))
        {
            try await bench.setup(turn.query, research: turn.research, previous: turn.previousInstruction)
            await bench.readTrail.protect(instructions, userText: turn.query)
            _ = await bench.refreshReader()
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
        let sharedNotes = try memories.map { try Encode.object($0) }
        let plannedNotes = HistoryNotes.passages(
            context, checkpoint: checkpoint, budget: prefs.contextBudget) + sharedNotes
        if let plan = try await ContextPlan.decide(
            preferences: prefs, routes: routes, turn: turn, messages: history, instructions: instructions,
            schemas: first.useTools ? bench.selected : [], availableTools: first.useTools ? bench.availableTools : [],
            memories: plannedNotes, allow: allow)
        {
            prefs.contextBudget = plan.input
            bench.contextPlan = plan
            if plan.switched { await events(.notice(L("Using a longer context for this reply") + " · " + plan.chosen.service.title)) }
            if prefs.diagnostics && !turn.conversation.privateMode {
                await events(.detail(L("Input budget for this turn") + " · " + String(plan.input)
                    + " · " + L("Reserved output") + " · " + String(plan.chosen.reserved)))
            }
        }
        var researchDraft: ResearchDraft?
        if turn.runsAnalyses {
            let research = Research(prefs: prefs, service: first, events: events, authorize: allow,
                                    readTrail: bench.readTrail)
            researchDraft = try await research.collect(
                question: turn.query, documents: documents,
                attachedID: turn.history.last?.attachmentExcerpt == nil ? nil : turn.history.last?.id,
                scope: turn.conversation.id, plan: turn.researchPlan, store: store, attachmentCount: attachments.count,
                privateMode: turn.conversation.privateMode)
        }
        let localContext = HistoryNotes.passages(
            context, checkpoint: checkpoint, budget: prefs.contextBudget)
        var input: Object = [
            "op": "prepare", "scope": turn.conversation.id, "messages": history, "instructions": instructions,
            "depth": prefs.effort,
            "description": prefs.description, "budget": prefs.contextBudget, "research": turn.runsAnalyses,
            "checkpoint": context.truncated ? "" : checkpoint, "tools": first.useTools && !bench.selected.isEmpty,
            "available_tools": first.useTools ? bench.availableTools : [], "stable_prefix": true,
            "instruction_profile": first.instructionProfile,
            "memories": localContext + sharedNotes,
        ]
        if turn.runsAnalyses { input["retrieval_query"] = turn.query }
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
                    expanded, checkpoint: checkpoint, budget: prefs.contextBudget)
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
        if prefs.diagnostics && !turn.conversation.privateMode {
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
        // The twelve-message index is only for local document lookup. A much
        // older attachment can still be in the actual model payload or in a
        // clipped opening/related request retained after context compaction.
        let forwardedAttachment = sendable.suffix(base.count).contains { $0.attachmentExcerpt?.isEmpty == false }
        let retainedExcerpt = flags.contains("opening_excerpt") || flags.contains("related_excerpt")
        let attachmentInExcerpt = retainedExcerpt && base.last?.string("content").contains("<attachment>") == true
        bench.externalContext = turn.image != nil || forwardedAttachment || attachmentInExcerpt
        if let image = turn.image {
            let parts: [Object] = [
                ["type": "text", "text": base.last!.string("content")],
                ["type": "image", "mimeType": turn.mime ?? "image/jpeg", "data": image.base64EncodedString()],
            ]
            base[base.count - 1]["content"] = parts
        }
        return (prep, base, bench)
    }

    func run(_ turn: UserTurn, commit: (@Sendable () async throws -> Void)? = nil) async throws {
        let preferred = turn.conversation.modelID ?? prefs.selectedChat
        let settings = TurnContextPolicy(turn.query, previous: turn.previousInstruction).applying(to: prefs.forChat(
            preferred: preferred, requireLocal: turn.conversation.deviceOnly == true))
        let instance = Agent(prefs: settings, store: store, events: events, allow: allow)
        try await instance.execute(turn.resolved(), preferred: preferred, commit: commit)
    }

    private func execute(
        _ turn: UserTurn, preferred: String?, commit: (@Sendable () async throws -> Void)?
    ) async throws {
        var routes = prefs.ordered(.chat, preferred: preferred)
        // Never treat a local handler as an implicit backup for an external chat.
        if routes.first?.isLocalChat != true { routes.removeAll(where: \.isLocalChat) }
        let (prep, base, preparedBench) = try await prepare(turn, routes: routes)
        let required = prep.integer("estimated_tokens")
        let overhead = try ContextPlan.toolAllowance(preparedBench.selected)
        let depth = prep.string("depth")
        var longerUsed = preparedBench.contextPlan?.switched == true
        if let selected = preparedBench.contextPlan?.chosen.service, longerUsed {
            // Consent is for this destination only. A smaller route must not receive the larger prompt.
            routes = [selected]
        } else {
            routes = routes.enumerated().compactMap { position, service in
                if position == 0 || service.totalWindow == 0 { return service }
                guard let cap = try? ModelCapacity(service, depth: depth),
                    cap.available(prefs.boundedInput) >= required + (service.useTools ? overhead : 0)
                else { return nil }
                return service
            }
        }
        try Task.checkCancellation()
        if turn.staged {
            guard let commit, !turn.runsAnalyses else { throw VeyFault.config }
            try await commit()
        }
        var index = 0, alternate = false, hasStarted = false
        while index < routes.count {
            try Task.checkCancellation()
            let service = routes[index]
            var bench = preparedBench
            bench.activate(service, alternate: alternate)
            let route = try prefs.route(service, alternate: alternate)
            let capacity = try ModelCapacity(service, depth: depth, schemas: bench.selected)
            let remaining = capacity.available(prefs.boundedInput)
            var schemaCost = overhead
            var inputCount = required
            await events(.route(service.title))
            var messages = base
            var evidence = bench.evidence
            do {
                let exchange = try Exchange()
                var lastReview: ActivityReview?
                let canClose = service.useTools && !bench.selected.isEmpty && route.provider == "deepseek"
                    && Service.isDeepSeekRoot(route.baseURL)
                var stalledWebRounds = 0
                var closeNow = false
                for round in 0...prefs.maxRounds {
                    try Task.checkCancellation()
                    var reporter: Task<Void, Never>?
                    if let review = lastReview {
                        await events(.review(review))
                        reporter = startReporter(review, privateMode: turn.conversation.privateMode)
                    }
                    var started = [String: Task<ToolDelivery, Error>]()
                    defer {
                        reporter?.cancel()
                        for task in started.values { task.cancel() }
                    }
                    // Use an existing remaining request to finish with the evidence
                    // already collected. Never append a paid retry after this call.
                    let terminal = canClose && round > 0 && (closeNow || round == prefs.maxRounds)
                    if bench.referenceOnly, await bench.refreshReader() {
                        schemaCost = try ContextPlan.toolAllowance(bench.selected)
                    }
                    let available = service.useTools && (round < prefs.maxRounds || terminal) ? bench.selected : []
                    if inputCount + (available.isEmpty ? 0 : schemaCost) > remaining {
                        throw VeyFault.native("context_followup")
                    }
                    let selection = bench
                    let validate = evidence.validation(in: store, thread: bench.scope)
                    try await validate?()
                    let answer = try await ChatTransport.receive(
                        exchange, route: route, service: service, system: prep.string("system"),
                        messages: messages, tools: available, effort: prep.string("depth"), stream: service.stream,
                        incremental: prefs.incremental && !terminal,
                        budget: capacity.maximumOutput, finishOnly: terminal,
                        validate: validate, accountForEmpty: true, reuseConnection: !turn.conversation.privateMode,
                        onHeaders: {
                            if round == 0 && prefs.diagnostics && !turn.conversation.privateMode {
                                await events(.detail(L("Response headers")))
                            }
                        },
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
                    let u = ReportedUsage(answer.usage, provider: route.provider)
                    if prefs.diagnostics && !turn.conversation.privateMode {
                        await events(.detail(answer.timing.details))
                        if route.provider == "deepseek" {
                            await events(.detail(u.receipt(round: round + 1)))
                        }
                    }
                    if prefs.diagnostics && !turn.conversation.privateMode,
                        let settings = answer.effortReceipt
                    {
                        let field = settings.field ?? L("Vey instructions only")
                        let value = settings.value.map { " = " + $0 } ?? ""
                        await events(.detail(L("API effort") + " · " + field + value))
                    }
                    await events(.usage(u.input, u.output, u.cached))
                    if let issue = answer.emptyFailure { throw issue }
                    if answer.incomplete && !answer.refused {
                        await events(.incomplete)
                        await events(.notice(answer.outputLimitReached
                            ? L("The model reached its output limit.")
                            : L("The provider returned an incomplete reply.")))
                    }
                    if answer.refused { await events(.refused(service.id)) }
                    if answer.calls.isEmpty { return }
                    guard !terminal, !available.isEmpty, !answer.incomplete else { throw VeyFault.native("limit") }
                    if round > 0 { await bench.readTrail.confirmDelivery() }
                    hasStarted = true
                    let priorCount = messages.count
                    messages.append(["role": "assistant", "content": answer.text, "calls": answer.calls])
                    if inputCount + (try ContextPlan.toolAllowance([messages.last!])) > remaining {
                        throw VeyFault.native("context_followup")
                    }
                    let next = try Native.agent([
                        "op": "advance", "messages": messages, "round_limit": prefs.maxRounds, "call_limit": 24,
                    ])
                    guard next.string("action") == "tools" else {
                        // No result exists for this rejected batch. Discard its
                        // unapplied calls, retaining only earlier resolved batches.
                        if canClose && round > 0 && started.isEmpty
                            && ["repeat_limit", "call_limit"].contains(next.string("reason"))
                            && messages.dropLast().last?.string("role") == "tool" {
                            messages.removeLast()
                            closeNow = true
                            continue
                        }
                        throw VeyFault.native("limit")
                    }
                    let pending = next.objects("pending")
                    var outcomes = [ToolOutcome]()
                    var web: WebProgress?
                    for call in pending {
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
                        web = result.web
                    }
                    if !answer.text.isEmpty { await events(.delta("\n\n")) }
                    // Tool continuations obey the developer ceiling even on unknown model windows.
                    inputCount += try ContextPlan.toolAllowance(Array(messages.dropFirst(priorCount)))
                    let stalled = !outcomes.isEmpty && outcomes.allSatisfy { $0.failed || $0 == .empty }
                        && pending.allSatisfy { ["web_search", "page_read"].contains($0.string("name")) }
                    stalledWebRounds = stalled ? stalledWebRounds + 1 : 0
                    // A wholly unavailable proposal cannot gain a capability
                    // by generating it again. Use a remaining answer round.
                    let unoffered = !pending.isEmpty && pending.allSatisfy {
                        bench.bindings.object($0.string("name")).isEmpty
                    }
                    if canClose && (unoffered || stalledWebRounds >= 2) { closeNow = true }
                    lastReview = ActivityReview(outcomes, web: web)
                }
                throw VeyFault.native("limit")
            } catch {
                try Task.checkCancellation()
                if case NetworkFault.contextLimit = error {
                    guard !longerUsed, !hasStarted, index == 0, !alternate,
                        let next = try await ContextPlan.afterLimit(
                            preferences: prefs, routes: routes, turn: turn, depth: depth,
                            used: required, overhead: service.useTools ? overhead : 0,
                            schemas: service.useTools ? bench.selected : [], allow: allow)
                    else { throw error }
                    longerUsed = true
                    routes = [next.chosen.service]
                    await events(.notice(L("Using a longer context for this reply") + " · " + next.chosen.service.title))
                    continue
                }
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
                    guard routes.indices.contains(index + 1) else { throw error }
                    if turn.verifyBackup {
                        let next = routes[index + 1]
                        let host = URL(string: next.baseURL)?.host ?? L("Unavailable")
                        let profile = prefs.proxies.first { $0.id == next.proxyID }
                        let path = profile?.name ?? (next.proxyID == nil ? L("Direct") : L("Unavailable"))
                        let detail = [L("Your current message"), L("Relevant chat context and enabled instructions"),
                                      L("Results from permitted tools"),
                                      next.directOnProxyAuth ? L("Direct requests can disclose your source IP.") : ""]
                            .filter { !$0.isEmpty }.joined(separator: "\n")
                        let request = Decision(name: L("Backup"), destination: next.title + " · " + host + " · " + path,
                                               preview: detail)
                        guard await allow(request) else { throw CancellationError() }
                        try Task.checkCancellation()
                    }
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
