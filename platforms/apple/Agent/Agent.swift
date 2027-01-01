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
    var toolContinuity: ToolContinuity?
    var correction: ReplyCorrection?
    // Ephemeral UI handoff. Leave the original thrown error and recovery policy intact.
    var searchAnswerFailure: (@MainActor @Sendable (Int) -> Void)?
    var exhaustedReply: (@MainActor @Sendable (ReplyBudgetAdvice) -> Void)?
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

/// Local guidance after an empty answer. No new request, setting or persisted field.
struct ReplyBudgetAdvice: Equatable, Sendable {
    let used: Int
    let higher: Int

    init?(answer: Answer, capacity: ModelCapacity, preferences: Preferences, input: Int, tools: [Object]) {
        let service = capacity.service
        guard service.kind == .chat, service.provider == "deepseek", service.model == "deepseek-flash",
              Service.isDeepSeekRoot(service.baseURL), service.pluginID == nil, !service.isLocalChat,
              service.extra.isEmpty, ["auto", "medium"].contains(preferences.effort),
              preferences.longTokenLimit == 0, capacity.sustained == nil,
              answer.done, answer.incomplete, answer.textOnlyLimit, answer.finishReason == "length",
              answer.timing.firstToolMS == nil, answer.emptyFailure == .native("model_output_limit"),
              let receipt = answer.effortReceipt, receipt.field == "reasoning_effort", receipt.value == "high",
              let limit = receipt.outputLimit, limit == capacity.maximumOutput, limit == capacity.reserved
        else { return nil }
        let usage = ReportedUsage(answer.usage, provider: service.provider)
        guard usage.output == limit, usage.reasoning == limit, limit > 0,
              let next = try? ModelCapacity(service, depth: "high", schemas: tools, preferences: preferences),
              next.maximumOutput > limit, next.maximumOutput == next.reserved,
              input >= 0, input <= next.available(preferences.boundedInput)
        else { return nil }
        let room = next.available(preferences.boundedInput)
        if answer.usage["inputTokens"] != nil && usage.input == nil { return nil }
        if let reported = usage.input, reported > room { return nil }
        if let total = answer.usage["totalTokens"] {
            guard let count = total as? Int, count >= limit, count - limit <= room,
                  usage.input == nil || usage.input == count - limit
            else { return nil }
        }
        used = limit
        higher = next.maximumOutput
    }

    var message: String {
        let summary = L("The service reported using all {used} output tokens for reasoning. No reply text arrived.")
            .replacingOccurrences(of: "{used}", with: used.formatted())
        let action = L("Choose Edit below your question to open a branch. High in Thinking depth allows up to {higher} output tokens per request and stays selected. Resending may take longer and cost more.")
            .replacingOccurrences(of: "{higher}", with: higher.formatted())
        return summary + "\n\n" + action
    }
}

/// Every provider response, including pre-tool text, is saved in one
/// assistant row. Bound the *displayed* UTF-8 prefix before publishing it.
/// Keep space for metadata under the store's separate 2 MiB JSON payload cap.
private struct ReplyBudget {
    private var bytes = 1_048_576
    private var escaped = 2_097_152 - 65_536

    mutating func prefix(of value: String) throws -> (String, Bool) {
        var accepted = 0
        for byte in value.utf8 {
            let cost: Int
            switch byte {
            case 0: throw VeyFault.malformed
            case 8, 9, 10, 12, 13, 34, 92: cost = 2
            case 1...31: cost = 6
            default: cost = 1
            }
            guard bytes > 0, escaped >= cost else {
                return (accepted >= 3 ? HistoryNotes.clipped(value, bytes: accepted) : "", false)
            }
            bytes -= 1
            escaped -= cost
            accepted += 1
        }
        return (value, true)
    }
}

/// One worker owns its in-memory tool context. The UI receives only public events.
struct Agent: Sendable {
    let prefs: Preferences
    let store: LocalStore
    let events: EventSink
    let allow: Permission

    /// Charge the notice only from spare space after model selection and
    /// compaction. It cannot evict a prior turn, change effort or cause a
    /// longer-route prompt. This is never part of the saved user message.
    static func markPreviewEnd(_ prepared: inout Object, budget: Int, canFind: Bool) throws {
        let note = canFind
            ? "\n[Attachment continues beyond this preview. If available, document_find can search the attached text.]"
            : "\n[Attachment preview ends here. Later text is omitted.]"
        let cost = try ContextPlan.toolAllowance([["role": "user", "content": note]])
        let used = prepared.integer("estimated_tokens")
        var rows = prepared.objects("messages")
        guard used > 0, cost <= budget - used, let last = rows.last, last.string("role") == "user",
              let text = last["content"] as? String, text.hasSuffix("\n</attachment>") else { return }
        rows[rows.count - 1]["content"] = text + note
        prepared["messages"] = rows
        prepared["estimated_tokens"] = used + cost
    }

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
            let main = try ModelCapacity(first, depth: prefs.effort == "auto" ? "high" : prefs.effort, preferences: prefs)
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
        if let chosen = turn.correction {
            guard !turn.research, turn.image == nil, !turn.conversation.privateMode, !first.isLocalChat,
                  first == chosen.service, prefs.useMemory, !policy.noMemory, chosen.note.scope == scope,
                  let latest = context.rows.last, latest == turn.history.last, latest.importedHistory != true,
                  latest.attachmentExcerpt?.isEmpty == false,
                  let prior = context.rows.dropLast().last, prior.role == "assistant", prior.complete,
                  prior.id == chosen.reply, prior.initialNotes == [chosen.reference], prior.importedHistory != true,
                  try await store.correction(for: chosen.reference, in: scope) == chosen.note
            else { throw VeyFault.native("memory_changed") }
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
        bench.cacheableChat = !turn.research && !turn.conversation.privateMode && !policy.noRecord && !bench.externalContext
        if prefs.enabledTools && prefs.maxRounds > 0 && first.useTools,
           try ModelCapacity.canStartTools(first, preferences: prefs) {
            try await bench.setup(turn.query, research: turn.research, previous: turn.previousInstruction)
            await bench.readTrail.protect(instructions, userText: turn.query)
            _ = await bench.refreshReader()
        }
        var sendable = context.rows.filter { $0.complete && !$0.promptText.isEmpty }
        while sendable.first?.role == "assistant" { sendable.removeFirst() }
        var clippedCurrentFile = false
        let history: [Object] = sendable.enumerated().map { index, message in
            guard let file = message.attachmentExcerpt else { return ["role": message.role, "content": message.text] }
            let preview = file.prefix(12_000)
            if index == sendable.count - 1, message.id == turn.history.last?.id {
                clippedCurrentFile = preview.endIndex != file.endIndex
            }
            let text = message.text + "\n\n<attachment>\n" + preview + "\n</attachment>"
            return ["role": message.role, "content": text]
        }
        guard history.last?.string("role") == "user" else { throw VeyFault.malformed }
        // Positions belong to this filtered SDK input, not the stored transcript.
        // An opening or related prefix could omit a later correction in the same file.
        let wholeTurnIndices = sendable.indices.dropLast().filter {
            sendable[$0].role == "user" && sendable[$0].attachmentExcerpt?.isEmpty == false
        }
        let sharedNotes = try memories.map { try Encode.object($0) }
        let plannedNotes = HistoryNotes.passages(
            context, checkpoint: checkpoint, budget: prefs.contextBudget) + sharedNotes
        if let plan = try await ContextPlan.decide(
            preferences: prefs, routes: routes, turn: turn, messages: history, instructions: instructions,
            schemas: first.useTools ? bench.selected : [], availableTools: first.useTools ? bench.availableTools : [],
            memories: plannedNotes, wholeTurnIndices: wholeTurnIndices, allow: allow)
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
            "instruction_profile": first.instructionProfile, "link_sources": !turn.research,
            "memories": localContext + sharedNotes,
        ]
        if !wholeTurnIndices.isEmpty { input["whole_turn_indices"] = wholeTurnIndices }
        // Rebuild only the trusted text if a different authorized route
        // cannot receive every original function. Do not copy the transcript.
        bench.instructionOptions = input.filter { key, _ in
            ["stable_prefix", "instruction_profile", "link_sources", "instructions", "description", "research", "depth"].contains(key)
        }
        if turn.runsAnalyses { input["retrieval_query"] = turn.query }
        if turn.conversation.privateMode { input["memory_enabled"] = false }
        var prep: Object
        if let draft = researchDraft {
            let (projection, reduced) = try draft.prepare(&input)
            bench.singleResearchReply = draft.reports.isEmpty && !turn.researchPlan.automatic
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
        // Explicit inclusion must fit alongside all earlier selections and
        // retained turns. Restrict the second local pass to those sources.
        if let chosen = turn.correction {
            let kept = Set(prep["used_memories"] as? [String] ?? [])
            if !kept.contains(chosen.note.id) {
                var local = try Encode.object(chosen.note)
                local["pinned"] = true
                var explicit = input
                explicit["memories"] = input.objects("memories").filter { kept.contains($0.string("id")) } + [local]
                let candidate = try Native.agent(explicit)
                let retained = Set(prep["notes"] as? [String] ?? [])
                guard candidate.integer("omitted_messages") == prep.integer("omitted_messages"),
                      retained.isSubset(of: candidate["notes"] as? [String] ?? []),
                      Set(candidate["used_memories"] as? [String] ?? []) == kept.union([chosen.note.id])
                else { throw VeyFault.native("correction_budget") }
                prep = candidate
            }
        }
        if clippedCurrentFile, !turn.research, turn.image == nil {
            try Self.markPreviewEnd(&prep, budget: prefs.contextBudget,
                                     canFind: bench.availableTools.contains("document_find"))
        }
        let used = prep["used_memories"] as? [String] ?? []
        bench.evidence = researchDraft?.evidence ?? RequestEvidence()
        bench.evidence.memories = memories.filter { used.contains($0.id) }
        if let chosen = turn.correction {
            bench.evidence.correction = chosen
            if !bench.evidence.memories.contains(chosen.note) { bench.evidence.memories.append(chosen.note) }
        }
        try await bench.evidence.validation(in: store, thread: scope)?()
        let globalIDs = used.filter { $0 != HistoryNotes.checkpointID && $0 != HistoryNotes.passageID }
        let initialNotes = InitialNote.selection(
            globalIDs, from: turn.correction == nil ? memories : bench.evidence.memories,
            thread: scope, privateMode: turn.conversation.privateMode)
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
        let fileOutsideWindow = (wholeTurnIndices.first ?? Int.max) < prep.integer("omitted_messages")
        if prep.integer("omitted_messages") > 0 {
            var notice = "\(prep.integer("omitted_messages")) · " + L("Older messages kept locally")
            if fileOutsideWindow { notice += " · " + L("An earlier attachment was not included in full.") }
            await events(.notice(notice))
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
        // Keep the same external-read restrictions even when a protected file
        // outside the twelve-message index would otherwise lose its prefix.
        let forwardedAttachment = sendable.suffix(base.count).contains { $0.attachmentExcerpt?.isEmpty == false }
        let retainedExcerpt = flags.contains("opening_excerpt") || flags.contains("related_excerpt")
        let attachmentInExcerpt = retainedExcerpt && base.last?.string("content").contains("<attachment>") == true
        let omittedFile = fileOutsideWindow && !flags.contains("checkpoint")
        bench.externalContext = turn.image != nil || forwardedAttachment || attachmentInExcerpt || omittedFile
        if let image = turn.image {
            let parts: [Object] = [
                ["type": "text", "text": base.last!.string("content")],
                ["type": "image", "mimeType": turn.mime ?? "image/jpeg", "data": image.base64EncodedString()],
            ]
            base[base.count - 1]["content"] = parts
        }
        if !policy.currentOnly, !bench.externalContext, let continuity = turn.toolContinuity {
            let siteRoom = used.isEmpty && !bench.researchTurn && prefs.allowsChatTool("page_read")
                && prefs.alwaysAllowReadTools && !prefs.confirmEveryTime
                ? prefs.contextBudget - prep.integer("estimated_tokens") : 0
            bench.priorToolReceipt = continuity.receipt(turn, stored: context.rows, projected: base, siteRoom: siteRoom)
        }
        return (prep, base, bench)
    }

    func run(_ turn: UserTurn, commit: (@Sendable () async throws -> Void)? = nil) async throws {
        let preferred = turn.conversation.modelID ?? prefs.selectedChat
        let settings = TurnContextPolicy(turn.query, previous: turn.previousInstruction).applying(to: prefs.forChat(
            preferred: preferred, requireLocal: turn.conversation.deviceOnly == true))
        let instance = Agent(prefs: settings, store: store, events: events, allow: allow)
        let resolved = turn.resolved()
        let start = ContinuousClock.now
        guard settings.longTokenLimit > 0, !settings.isLocalTurn else {
            try await instance.execute(resolved, preferred: preferred, commit: commit, start: start)
            return
        }
        try await Self.before(start.advanced(by: .seconds(settings.longMinuteLimit * 60))) {
            try await instance.execute(resolved, preferred: preferred, commit: commit, start: start)
        }
    }

    /// A single continuous deadline covers streaming, backpressure, authorization
    /// waits, tool work and further model requests. The first completion wins.
    static func before(_ deadline: ContinuousClock.Instant,
                       perform: @escaping @Sendable () async throws -> Void) async throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw VeyFault.native("sustained_timeout") }
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await perform() }
            group.addTask {
                try await Task.sleep(until: deadline, clock: .continuous)
                try Task.checkCancellation()
                throw VeyFault.native("sustained_timeout")
            }
            try await group.next()
        }
        try Task.checkCancellation()
    }

    private func activeSystem(_ prep: Object, original: ToolBench, active: ToolBench,
                              offered: Bool) throws -> String {
        let names = offered ? active.availableTools : []
        let originalText = prep.string("system")
        if offered == !original.selected.isEmpty && names == original.availableTools { return originalText }
        var options = original.instructionOptions
        options["op"] = "instructions"
        options["tools"] = offered
        options["available_tools"] = names
        let result = try Native.agent(options).string("system")
        guard !result.isEmpty, result.utf8.count <= originalText.utf8.count else { throw VeyFault.malformed }
        return result
    }

    private func execute(
        _ turn: UserTurn, preferred: String?, commit: (@Sendable () async throws -> Void)?,
        start: ContinuousClock.Instant
    ) async throws {
        var routes = prefs.ordered(.chat, preferred: preferred)
        // Never treat a local handler as an implicit backup for an external chat.
        if routes.first?.isLocalChat != true { routes.removeAll(where: \.isLocalChat) }
        // The correction was reviewed for one model only.
        if turn.correction != nil { routes = Array(routes.prefix(1)) }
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
                guard let cap = try? ModelCapacity(service, depth: depth, preferences: preparedBench.prefs),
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
        var replyBudget = ReplyBudget()
        func publish(_ value: String) async throws {
            let (text, complete) = try replyBudget.prefix(of: value)
            if !text.isEmpty { await events(.delta(text)) }
            guard complete else { throw NetworkFault.tooLarge }
        }
        var index = 0, alternate = false, hasStarted = false
        while index < routes.count {
            try Task.checkCancellation()
            let service = routes[index]
            var bench = preparedBench
            bench.activate(service, alternate: alternate)
            let route = try prefs.route(service, alternate: alternate)
            let capacity = try ModelCapacity(service, depth: depth, schemas: bench.selected,
                                             preferences: bench.prefs)
            var sustained = capacity.sustained
            sustained?.start = start
            // A count-only recovery spends just the original main request, with no new tool rounds.
            let maxRounds = bench.singleResearchReply ? 0 : (sustained?.rounds ?? bench.prefs.maxRounds)
            let remaining = capacity.available(prefs.boundedInput)
            var schemaCost = try ContextPlan.toolAllowance(bench.selected)
            var inputCount = required
            await events(.route(service.title))
            var messages = base
            // Charge only spare capacity on the same recipient after routing.
            // Never trim input or switch destinations to fit this local record.
            let sameRoute = service == preparedBench.chat && !alternate && service.id == turn.conversation.modelID
            if sameRoute {
                inputCount += ToolContinuity.attach(bench.priorToolReceipt, to: &messages,
                                                   room: remaining - required - schemaCost)
            }
            var toolLog = ToolContinuity.Log()
            var evidence = bench.evidence
            var pendingTiming: ChatTiming?
            var searchFailure = turn.searchAnswerFailure
            if !sameRoute || longerUsed || index != 0 || sustained != nil || service.isLocalChat
                || !bench.cacheableChat || bench.externalContext || turn.toolContinuity?.reportCounts != true
                || bench.searchSource.service?.directOnProxyAuth == true {
                searchFailure = nil
            }
            do {
                let exchange = try Exchange()
                var lastReview: ActivityReview?
                let canClose = service.useTools && !bench.selected.isEmpty && route.provider == "deepseek"
                    && Service.isDeepSeekRoot(route.baseURL)
                let directResponses = service.useTools && !bench.selected.isEmpty &&
                    ChatTransport.directResponses(route.provider, root: route.baseURL)
                let primary = service == preparedBench.chat && !alternate && sustained == nil
                var publicOnly = canClose && primary
                // Only call IDs survive a batch. Never reuse page text across model requests.
                var coalescedIDs = [String]()
                var previousPageID: String?
                var hasPublicSearch = false
                var priorPages = Set<String>()
                var stalledWebRounds = 0
                var closeNow = false
                for round in 0...maxRounds {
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
                    // Resume and tool-use are separate transitions. A server pause
                    // neither spends a tool round nor authorizes a client action.
                    var nextStep = try sustained?.next(resuming: false)
                    let lastBatch = closeNow || round == maxRounds || nextStep?.allowTools == false
                    let projectResults = canClose && round > 0 && lastBatch
                    if bench.referenceOnly, await bench.refreshReader() {
                        schemaCost = try ContextPlan.toolAllowance(bench.selected)
                    }
                    // A subsequent Messages request must keep the reviewed
                    // tool schemas byte-stable, including on the final turn.
                    let pinned = sustained != nil && route.provider == "anthropic" && round > 0
                    // A direct Responses request can forbid calls while keeping the cached
                    // schemas. If the last batch used their space, omit them as before.
                    let freezeMenu = directResponses && round > 0 && lastBatch && inputCount + schemaCost <= remaining
                    let available = service.useTools && (!lastBatch || projectResults || pinned || freezeMenu)
                        ? bench.selected : []
                    let cost = available.isEmpty ? 0 : schemaCost
                    guard inputCount + cost <= remaining else { throw VeyFault.native("context_followup") }
                    let selection = bench
                    let validate = evidence.validation(in: store, thread: bench.scope)
                    // A stateless Responses tool exchange is bound to its
                    // original instructions, including on answer-only requests.
                    let retainPrefix = route.provider == "openai-responses" && round > 0 && !bench.selected.isEmpty
                    let system = try activeSystem(prep, original: preparedBench, active: bench,
                                                  offered: retainPrefix || (!available.isEmpty && !projectResults))
                    var continuation = false
                    var carry = ""
                    var answer: Answer
                    var extraCharge = 0
                    repeat {
                        try Task.checkCancellation()
                        try await validate?()
                        // An evidence revision or cancellation while waiting for a
                        // connection is checked a second time at the handoff.
                        let step = nextStep
                        var callRoute = route
                        if bench.singleResearchReply || (sustained != nil && (continuation || round > 0)) {
                            callRoute.directOnProxyAuth = false
                        }
                        let isFirst = round == 0 && !continuation
                        #if os(iOS)
                            if !turn.conversation.privateMode && !turn.research && !service.isLocalChat
                                && !bench.externalContext && validate == nil && sustained == nil {
                                callRoute.networkWait = { pending in
                                    await events(.phase(pending
                                        ? L("Waiting for network access. Check the wireless data prompt.")
                                        : L("Working on your request")))
                                }
                            }
                        #endif
                        answer = try await ChatTransport.receive(
                            exchange, route: callRoute, service: service, system: system, messages: messages,
                            tools: available, effort: step?.effort ?? depth, stream: service.stream,
                            incremental: prefs.incremental && !lastBatch && sustained == nil,
                            budget: step?.output ?? capacity.maximumOutput, finishOnly: projectResults || freezeMenu,
                            sustainedSeconds: step?.timeLeft, resume: continuation,
                            validate: validate, accountForEmpty: true, reuseConnection: !turn.conversation.privateMode,
                            messageCache: service.cachePolicy(
                                privateMode: turn.conversation.privateMode, research: turn.research,
                                customInstructions: !preparedBench.instructionOptions.string("instructions").isEmpty,
                                externalTools: !available.isEmpty && bench.availableTools.count != available.count,
                                originalRecipient: bench.cacheableChat && sustained == nil
                                    && !alternate && service == preparedBench.chat
                            )?.rawValue,
                            onHeaders: {
                                if isFirst && prefs.diagnostics && !turn.conversation.privateMode {
                                    await events(.detail(L("Response headers")))
                                }
                            },
                            onDataBeforeContent: { signal in
                                // Later tool rounds already have their own progress.
                                if isFirst && !turn.research && !turn.conversation.privateMode {
                                    await events(signal == .first ? .responseData : .responseDataMore)
                                }
                            },
                            displayPaced: true, onTiming: { pendingTiming = $0 },
                            onDelta: { value in
                                reporter?.cancel()
                                hasStarted = true
                                try await publish(value)
                            },
                            onCall: { call in
                                reporter?.cancel()
                                let key = call.string("id")
                                if !lastBatch && !available.isEmpty && selection.canBegin(call) && !key.isEmpty && started[key] == nil
                                    && started.count < 8
                                {
                                    hasStarted = true
                                    started[key] = Task { try await selection.run(call) }
                                }
                            })
                        reporter?.cancel()
                        pendingTiming = nil
                        // A successful POST after a physical retry is ambiguous.
                        if answer.timing.attempts.count != 1 { searchFailure = nil }
                        let u = ReportedUsage(answer.usage, provider: route.provider)
                        sustained?.record(output: u.charge(upTo: answer.effortReceipt?.outputLimit),
                                          resumed: continuation)
                        if sustained != nil { hasStarted = true }
                        if prefs.diagnostics && !turn.conversation.privateMode {
                            await events(.detail(answer.timing.details))
                            if ["deepseek", "openai-responses", "anthropic"].contains(route.provider) {
                                await events(.detail(u.receipt(round: sustained?.requests ?? (round + 1))))
                            }
                            if let settings = answer.effortReceipt {
                                await events(.detail(L("API effort") + " · " + settings.apiLabel))
                            }
                        }
                        await events(.usage(u))
                        try Task.checkCancellation()
                        guard carry.utf8.count + answer.text.utf8.count <= 1048576 else { throw NetworkFault.tooLarge }
                        if answer.resumable {
                            guard route.provider == "anthropic", let work = sustained,
                                  answer.continuationBytes > 0, answer.calls.isEmpty, !answer.refused else {
                                await events(.incomplete)
                                throw VeyFault.native("unavailable_continuation")
                            }
                            // Cumulative count for this response, not a new copy
                            // of all prior bytes at each interruption.
                            extraCharge = answer.continuationBytes
                            guard inputCount + cost + extraCharge <= remaining else {
                                throw VeyFault.native("context_followup")
                            }
                            nextStep = try work.next(resuming: true)
                            carry += answer.text
                            continuation = true
                            if prefs.theme.showToolActivity {
                                await events(.phase(L("Continuing the same provider response")))
                            }
                        }
                    } while answer.resumable
                    if continuation { answer.text = carry + answer.text }
                    if answer.incomplete && !answer.refused &&
                        ["pause_turn", "server_timeout"].contains(answer.finishReason) {
                        await events(.incomplete)
                        throw VeyFault.native("unavailable_continuation")
                    }
                    if let issue = answer.emptyFailure {
                        if issue == .native("model_output_limit"), round == 0, index == 0,
                           !hasStarted, started.isEmpty,
                           sameRoute, !longerUsed, !turn.research, !turn.conversation.privateMode,
                           bench.cacheableChat, !bench.externalContext, prep.integer("omitted_messages") == 0,
                           turn.toolContinuity?.reportCounts == true,
                           let report = turn.exhaustedReply,
                           let advice = ReplyBudgetAdvice(answer: answer, capacity: capacity, preferences: prefs,
                                                          input: inputCount + schemaCost, tools: bench.selected) {
                            try Task.checkCancellation()
                            await report(advice)
                        }
                        throw issue
                    }
                    if answer.incomplete && !answer.refused {
                        await events(.incomplete)
                        await events(.notice(answer.outputLimitReached
                            ? L("The model reached its output limit.")
                            : L("The provider returned an incomplete reply.")))
                    }
                    if answer.refused { await events(.refused(service.id)) }
                    // Count only the menu actually supplied to the first request.
                    // A rejected proposal still counts, a denied operation never starts.
                    if turn.toolContinuity?.reportCounts == true {
                        toolLog.recordResponse(offered: available.count, proposed: answer.calls.count,
                                               closedWithResults: projectResults && answer.closedWithResults)
                    }
                    if answer.calls.isEmpty {
                        if let continuity = turn.toolContinuity, sameRoute, !turn.research,
                            !turn.conversation.privateMode, !bench.externalContext, !answer.refused,
                            !answer.incomplete, started.isEmpty,
                            evidence.memories.isEmpty, evidence.documents.isEmpty {
                            await continuity.receive(toolLog)
                        }
                        return
                    }
                    guard !lastBatch, !available.isEmpty, !answer.incomplete else { throw VeyFault.native("limit") }
                    if round > 0 { await bench.readTrail.confirmDelivery() }
                    hasStarted = true
                    let priorCount = messages.count
                    messages.append(["role": "assistant", "content": answer.text, "calls": answer.calls])
                    let assistantCharge = try ContextPlan.toolAllowance([messages[priorCount]])
                    if inputCount + assistantCharge > remaining { throw VeyFault.native("context_followup") }
                    var advance: Object = [
                        "op": "advance", "messages": messages, "round_limit": maxRounds,
                        "call_limit": nextStep?.callLimit ?? 24,
                    ]
                    if !coalescedIDs.isEmpty { advance["coalesced_call_ids"] = coalescedIDs }
                    if let id = previousPageID, answer.calls.count == 2, publicOnly, hasPublicSearch,
                       primary, index == 0, !longerUsed, started.isEmpty, !turn.research,
                       answer.text.isEmpty, !answer.refused {
                        advance["read_once_after"] = id
                    }
                    let next = try Native.agent(advance)
                    let refresh = next.string("action") == "read_once" && advance["read_once_after"] != nil
                    if next.string("action") != "tools" {
                        guard canClose, round > 0, started.isEmpty,
                            refresh || ["repeat_limit", "call_limit"].contains(next.string("reason")),
                            messages.dropLast().last?.string("role") == "tool"
                        else { throw VeyFault.native("limit") }
                        // Keep the same answer-only request. A repeated pair
                        // may first spend one remaining automatic page read.
                        closeNow = true
                        guard refresh, try await bench.reserveRefresh(messages[priorCount], plan: next,
                            room: remaining - inputCount - schemaCost) else {
                            messages.removeLast()
                            continue
                        }
                    }
                    // Reserve the whole batch before executing even the first
                    // operation. Do not count a rejected batch as performed.
                    let pending = refresh ? answer.calls : next.objects("pending")
                    if !started.keys.allSatisfy({ key in pending.contains { $0.string("id") == key } }) {
                        toolLog.loseAccounting()
                    }
                    try sustained?.reserve(calls: pending.count)
                    try sustained?.requireFollowUp()
                    let wireCharge = sustained == nil ? 0 : max(answer.assistantWireBytes, extraCharge)
                    if sustained != nil && inputCount + max(assistantCharge, wireCharge) + cost > remaining {
                        throw VeyFault.native("context_followup")
                    }
                    let correction = max(0, wireCharge - assistantCharge)
                    let needsMenu = round + 1 < maxRounds || canClose || (sustained != nil && route.provider == "anthropic")
                    let allowance = remaining - inputCount - correction - (needsMenu ? schemaCost : 0)
                    // Some gateways pad tool-only rounds. Keep the original text in the
                    // charged history. Only spaces, LF and paired CRLF may qualify here.
                    let onlyToolSpacing = answer.text.isEmpty || (publicOnly && !bench.externalContext
                        && bench.attachmentCount == 0
                        && answer.text.allSatisfy { $0 == " " || $0 == "\n" || $0 == "\r\n" })
                    publicOnly = publicOnly && onlyToolSpacing && !answer.refused && started.isEmpty
                    let mayFinish = publicOnly && hasPublicSearch && evidence.memories.isEmpty
                        && evidence.documents.isEmpty && messages.dropLast().last?.string("role") == "tool"
                    let reserve = mayFinish ? await bench.automaticPages(pending, excluding: priorPages) : false
                    let currentFile = primary && !longerUsed && index == 0 && !turn.research
                        && (canClose || directResponses) && turn.history.last?.attachmentExcerpt?.isEmpty == false
                        ? turn.history.last?.id : nil
                    var batch: FollowUpBatch
                    do {
                        batch = try FollowUpBatch(assistant: messages[priorCount], pending: pending,
                                                  capacity: allowance, bench: bench, reservePageExcerpts: reserve,
                                                  currentAttachment: currentFile)
                    } catch VeyFault.native("context_followup") where reserve {
                        // No call in this proposal has started. Retain every earlier
                        // exchange and consume the existing answer-only round.
                        try Task.checkCancellation()
                        messages.removeLast()
                        closeNow = true
                        lastReview = nil
                        await events(.notice(L("Page reading did not start because too little context remained. Answering from earlier results.")))
                        continue
                    }
                    publicOnly = publicOnly && batch.publicBatch
                    var outcomes = [ToolOutcome]()
                    var sites = [ToolContinuity.PageCandidate]()
                    var webItems = [(Int, ToolDelivery)]()
                    // A subsequent model request can deliberately ask for fresh data.
                    // Only identical proposals in this single batch share a successful read.
                    let trackWeb = (pending.count > 1 || (bench.referenceOnly && pending.first?.string("name") == "page_read"))
                        && primary && index == 0 && !longerUsed && bench.cacheableChat
                        && !turn.research && service.pluginID == nil && !service.directOnProxyAuth && !service.isLocalChat
                        && (canClose || service.chatRoot == Service.preset(.chat, service.provider).baseURL)
                    var deliveredWeb = Set<DeliveredWebKey>()
                    var web: WebProgress?
                    for (offset, call) in pending.enumerated() {
                        try Task.checkCancellation()
                        try sustained?.requireFollowUp()
                        let result: ToolDelivery
                        if refresh && offset == 1 {
                            // This ID was claimed before starting the first call.
                            // Even an unavailable or partial read must never
                            // trigger a second dispatch through its sibling.
                            let shared = !deliveredWeb.isEmpty
                            let skipped = #"{"status":"not_dispatched","message":"Update incomplete. Earlier text may be stale."}"#
                            if !shared {
                                await events(.notice(L("The page update could not be verified. Earlier text may be out of date.")))
                            }
                            result = ToolDelivery(id: call.string("id"), name: "page_read",
                                content: shared ? DeliveredWebKey.receipt : skipped,
                                outcome: shared ? .duplicate : .unavailable, evidence: RequestEvidence(), web: nil,
                                coalescedWeb: shared)
                        } else if let job = started[call.string("id")] {
                            result = try await job.value
                        } else {
                            result = try await bench.run(call, delivered: trackWeb ? deliveredWeb : nil,
                                                         automaticRefresh: refresh)
                        }
                        try batch.append(result, at: offset)
                        if let key = result.deliveredWebKey { deliveredWeb.insert(key) }
                        if result.coalescedWeb { coalescedIDs.append(result.id) }
                        if turn.toolContinuity?.reportCounts == true,
                            result.name == "web_search" || result.name == "page_read" {
                            webItems.append((offset, result))
                        }
                        if publicOnly {
                            if result.name == "page_read" { priorPages.insert(call.object("arguments").string("url")) }
                            if result.name == "web_search", result.enteredHandler, result.automaticPublicRead,
                                case .matches(let count) = result.outcome, count > 0,
                                case .results(let delivered, _) = result.web, delivered == count {
                                hasPublicSearch = true
                            }
                        }
                        if turn.toolContinuity != nil {
                            let reader = result.name == "page_read" && result.automaticPublicRead &&
                                sameRoute && bench.cacheableChat && !turn.research &&
                                bench.pageSource.service?.pluginID == nil && PublicReadTrail.standard(bench.pageSource) &&
                                (prep["used_memories"] as? [String])?.isEmpty == true
                            if let site = toolLog.record(result, bindings: bench.bindings, standardReader: reader) {
                                sites.append(site)
                            }
                        }
                        evidence.append(result.evidence)
                        outcomes.append(result.outcome)
                        web = result.web
                    }
                    if ReplyVisibility.hasText(answer.text) { try await publish("\n\n") }
                    if bench.referenceOnly, await bench.refreshReader() {
                        schemaCost = try ContextPlan.toolAllowance(bench.selected)
                    }
                    let finalRoom = remaining - inputCount - correction - (needsMenu ? schemaCost : 0)
                    let projected = try batch.finish(capacity: finalRoom)
                    previousPageID = nil
                    if publicOnly, bench.referenceOnly, !batch.shortenedPage, deliveredWeb.count == 1,
                       pending.count == 1 || (pending.count == 2 && pending.last?.string("id") == coalescedIDs.last),
                       case .page(_, .some, _)? = deliveredWeb.first {
                        previousPageID = pending[0].string("id")
                    }
                    if !webItems.isEmpty {
                        toolLog.projectWeb(webItems, messages: projected.messages, calls: pending,
                                           bench: selection, fitted: batch)
                    }
                    if !sites.isEmpty {
                        toolLog.project(sites, calls: pending, messages: projected.messages,
                                        shortened: batch.shortenedPageIndices)
                    }
                    messages.append(contentsOf: projected.messages.dropFirst())
                    inputCount += projected.charge + correction
                    if batch.shortenedSearchCount > 0 {
                        web = .results(batch.shortenedSearchCount, shortened: true)
                        await events(.notice(L("Some search excerpts were shortened.")))
                    }
                    if batch.shortenedDocument || batch.combinedDocument {
                        closeNow = true
                        let notice = batch.shortenedDocument
                            ? L("Document passages were shortened around matches to fit this reply.")
                            : L("Overlapping passages from this attachment were combined.")
                        await events(.notice(notice))
                    }
                    if batch.shortenedPage {
                        web = .page(shortened: true)
                        await events(.notice(L("Page excerpts were shortened to fit the remaining context.")))
                    }
                    let stalled = batch.publicBatch && !outcomes.isEmpty &&
                        outcomes.allSatisfy { $0.failed || $0 == .empty }
                    stalledWebRounds = stalled ? stalledWebRounds + 1 : 0
                    // An identical failed pair already used the per-call repeat
                    // allowance even if the provider sent both in one response.
                    let repeated: Bool
                    if stalled, pending.count == 2, pending[0].string("name") == pending[1].string("name") {
                        let first = try Native.json(pending[0].object("arguments"))
                        repeated = try first == Native.json(pending[1].object("arguments"))
                    } else { repeated = false }
                    // A wholly unavailable proposal cannot gain a capability
                    // by generating it again. Use a remaining answer round.
                    let unoffered = !pending.isEmpty && pending.allSatisfy {
                        bench.bindings.object($0.string("name")).isEmpty
                    }
                    // A clipped read has spent the available input. Re-offering it can
                    // strand the evidence in a loop with no room for another result.
                    if canClose && unoffered { closeNow = true }
                    if (canClose || directResponses) && (repeated || stalledWebRounds >= 2 ||
                        batch.needsAnswer(shortened: projected.shortened, remaining: finalRoom - projected.charge)) {
                        closeNow = true
                    }
                    lastReview = ActivityReview(outcomes, web: web)
                }
                throw VeyFault.native("limit")
            } catch {
                try Task.checkCancellation()
                if let timing = pendingTiming, timing.attempts.last?.resumed != nil,
                    (error as? URLError)?.code == .networkConnectionLost
                        || (error as? VeyFault) == .native("truncated_stream")
                {
                    // A lost POST can already have incurred usage. Do not
                    // present earlier rounds as a complete total or replay it.
                    await events(.usage(timing.terminalUsage ?? ReportedUsage([:], provider: route.provider)))
                    if prefs.diagnostics && !turn.conversation.privateMode {
                        await events(.detail(timing.details))
                    }
                    throw error
                }
                if case NetworkFault.contextLimit = error {
                    guard !longerUsed, !hasStarted, index == 0, !alternate,
                        let next = try await ContextPlan.afterLimit(
                            preferences: prefs, routes: routes, turn: turn, depth: depth,
                            used: required, overhead: service.useTools ? overhead : 0,
                            schemas: service.useTools ? bench.selected : [],
                            noteSearch: service.useTools && bench.availableTools.contains("memory_search"), allow: allow)
                    else { throw error }
                    longerUsed = true
                    routes = [next.chosen.service]
                    await events(.notice(L("Using a longer context for this reply") + " · " + next.chosen.service.title))
                    continue
                }
                if case VeyFault.native("provider_refused") = error {
                    await events(.refused(service.id))
                    try await publish(L("The provider declined the request."))
                    return
                }
                if turn.correction != nil || bench.singleResearchReply { throw error }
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
                        let noteSearch = next.useTools && preparedBench.availableTools.contains("memory_search")
                        let detail = [L("Your current message"), L("Relevant chat context and enabled instructions"),
                                      preparedBench.evidence.memories.isEmpty ? "" : L("Selected saved notes"),
                                      noteSearch ? Decision.noteSearchDisclosure : "",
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
                default:
                    // A successful model response clears pendingTiming before any
                    // tools run. A tool-side HTTP error cannot satisfy this check.
                    if case NetworkFault.http(let code) = error, (500...599).contains(code),
                        let report = searchFailure, toolLog.onlySearchExcerpts,
                        evidence.memories.isEmpty, evidence.documents.isEmpty,
                        let timing = pendingTiming, timing.attempts.count == 1,
                        timing.attempts.first?.resumed != nil, timing.attempts.first?.headers != nil
                    {
                        await report(code)
                    }
                    throw error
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
