import Foundation

struct Research {
    let prefs: Preferences
    let service: Service
    let events: EventSink
    let authorize: Permission
    var readTrail = PublicReadTrail()
    /// Candidate indices become fitted indices only after a source is admitted.
    /// An empty field pair still identifies a member of a shortened search batch.
    struct SearchLimits: Sendable {
        var batch = false
        var fields = [Int: (title: Bool, excerpt: Bool)]()

        func metadata(for visible: [String]? = nil) -> String {
            var text = ""
            for i in fields.keys.sorted() {
                let id = "S\(i + 1)"
                guard visible?.contains("[\(id)]") != false, let cut = fields[i] else { continue }
                if batch && text.isEmpty { text = "provider_search_batch_shortened=true\n" }
                if cut.title { text += "\(id).search_title_shortened=true\n" }
                if cut.excerpt { text += "\(id).search_excerpt_shortened=true\n" }
            }
            return text
        }
    }
    typealias Projection = (labels: [String], text: String, materials: [ResearchExcerpt], reduced: Bool, search: SearchLimits)

    /// Give each source room before assigning spare bytes to long passages.
    /// A document whose title happens to be a URL never becomes a web action.
    static func evidence(_ candidates: [(String, String)], maxBytes: Int, web: Set<String> = [],
                         search: SearchLimits = SearchLimits()) -> Projection
    {
        var slots = [(id: String, label: String, header: String, body: String)]()
        var space = min(max(maxBytes, 0), 24_000)
        var seen = Set<String>()
        var reduced = false
        var retained = SearchLimits(batch: search.batch)
        var metadata = ""
        for (index, (raw, body)) in candidates.enumerated() {
            let label = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !label.isEmpty, !body.isEmpty, seen.insert(label).inserted else { continue }
            let id = "S\(slots.count + 1)"
            let header = (slots.isEmpty ? "" : "\n\n") + "[\(id)] \(label)\n"
            var next = retained
            next.fields[slots.count] = search.fields[index]
            let markers = next.metadata()
            let cost = header.utf8.count + markers.utf8.count - metadata.utf8.count
            guard slots.count < 12, label.utf8.count <= 2048, space >= cost + 96 * (slots.count + 1)
            else { reduced = true; continue }
            space -= cost
            retained = next
            metadata = markers
            slots.append((id, label, header, body))
        }
        var allocations = [Int](repeating: 0, count: slots.count)
        let ordered = slots.indices.sorted { slots[$0].body.utf8.count < slots[$1].body.utf8.count }
        for (offset, i) in ordered.enumerated() {
            allocations[i] = min(space / (slots.count - offset), slots[i].body.utf8.count)
            space -= allocations[i]
        }
        var text = metadata
        var materials = [ResearchExcerpt]()
        for (i, slot) in slots.enumerated() {
            let snippet = ResearchDraft.excerpt(slot.body, maxBytes: allocations[i])
            let cut = retained.fields[i]
            let short = snippet != slot.body || cut?.title == true || cut?.excerpt == true
            reduced = reduced || short
            text += slot.header + snippet
            let url = web.contains(slot.label) ? webAddress(slot.label) : nil
            materials.append(
                ResearchExcerpt(id: slot.id, label: slot.label, text: snippet, address: url, shortened: short))
        }
        return (slots.map(\.label), text, materials, reduced, retained)
    }
    static func webAddress(_ value: String) -> URL? {
        guard value.utf8.count <= 2048, !value.contains("\\"),
            !value.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .control
                    || $0.properties.generalCategory == .format || $0.properties.isWhitespace
            }),
            let c = URLComponents(string: value), c.scheme?.lowercased() == "https",
            c.user == nil, c.password == nil, c.port == nil || c.port == 443,
            c.query == nil, c.fragment == nil, let host = c.host?.lowercased(), host.contains("."),
            !host.hasSuffix("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
            !host.contains(":"), !host.allSatisfy({ $0.isNumber || $0 == "." })
        else { return nil }
        return c.url
    }

    static func passages(
        _ documents: [Recall], question: String, attachedID: String?, scope: String,
        required: Set<Int> = [], selected: ((String, Int) -> Void)? = nil
    ) throws -> [(String, String)] {
        var sources = [(String, String)]()
        let order = required.sorted() + documents.indices.filter { !required.contains($0) }
        for index in order {
            guard documents.indices.contains(index) else { throw VeyFault.config }
            let doc = documents[index]
            guard doc.available(in: scope) else { continue }
            let snippet: String
            if doc.id == attachedID {
                // Only the current, explicitly selected attachment can be read without a lexical match.
                snippet = ResearchDraft.excerpt(doc.text, maxBytes: 3200)
            } else {
                let v = try Native.tools([
                    "op": "local", "name": "document_find",
                    "arguments": ["query": question.prefixString(1000), "text": doc.text, "limit": 3] as Object,
                    "max_bytes": 3200,
                ])
                if !v.objects("passages").isEmpty {
                    snippet = v.string("text")
                } else if required.contains(index) {
                    // A follow-up may refer to a hand-picked document without repeating its name.
                    snippet = ResearchDraft.excerpt(doc.text, maxBytes: 3200)
                } else { continue }
            }
            guard !snippet.isEmpty else { continue }
            let title = doc.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let label = title.isEmpty ? "Document \(sources.count + 1)" : title.prefixString(256).trimmingCharacters(in: .whitespaces)
            var name = label
            var suffix = 2
            while sources.contains(where: { $0.0 == name }) {
                name = label + " (\(suffix))"
                suffix += 1
            }
            sources.append((name, snippet))
            selected?(name, index)
            if sources.count == max(8, required.count) { break }
        }
        return sources
    }

    /// Reserve selected documents and the current explicit attachment before older attachments.
    /// Slice locally, then check that the fitted source labels still cover every chosen record.
    static func localInputs(
        documents: [Recall], question: String, attachedID: String?, scope: String,
        attachmentCount: Int, selected: [ResearchDocument]?, jobs: [Object], budget: Int
    ) throws -> (candidates: [(String, String)], origins: [String: Int], required: Set<Int>) {
        var required = Set<Int>()
        if let selected {
            guard attachmentCount <= documents.count, attachmentCount >= 0,
                documents.dropFirst(attachmentCount).map(\.id) == selected.map(\.id) else {
                throw VeyFault.native("memory_changed")
            }
            required.formUnion(attachmentCount..<documents.count)
            if let attachedID, let index = documents.prefix(attachmentCount).firstIndex(where: { $0.id == attachedID }) {
                required.insert(index)
            }
        }
        var origins = [String: Int]()
        let candidates = try passages(
            documents, question: question, attachedID: attachedID, scope: scope, required: required
        ) { label, index in
            let key = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if origins[key] == nil { origins[key] = index }
        }
        if !required.isEmpty {
            let fitted = try fit(candidates, jobs: jobs, budget: budget, web: [])
            guard required.isSubset(of: Set(fitted.labels.compactMap { origins[$0] })) else {
                throw VeyFault.native("research_selection_limit")
            }
        }
        return (candidates, origins, required)
    }

    // Keep the reviewed scope and original excerpt allocation. A tighter
    // instruction never earns a larger source set or a different wire cap.
    private func assignments(
        _ jobs: [Object], plan: ResearchPlan, worker: ResearchWorkerReceipt,
        question: String, evidence: String, budget: Int
    ) throws -> [Object] {
        var standard = ResearchPlan()
        standard.count = 3
        guard plan == standard, jobs.count == 3, prefs.longTokenLimit == 0,
            service.provider == "deepseek", Service.isDeepSeekRoot(service.baseURL), service.pluginID == nil,
            ["deepseek-flash", "deepseek-v4-flash"].contains(service.model), service.extra.isEmpty,
            worker.limit == ResearchWorkerMode.standard.limit else { return jobs }
        let focused = jobs.map { job in
            var copy = job
            copy["system"] =
                "Report one decisive finding or gap for your angle in at most 70 words. "
                + "Keep source IDs, units and key exceptions. Leave the overall judgment to the parent."
            return copy
        }
        do {
            for job in focused { try ResearchPlan.check(job, evidence: evidence, budget: budget) }
        } catch VeyFault.native("context_overflow") {
            return jobs
        }
        return focused
    }

    func collect(
        question: String, documents: [Recall], attachedID: String? = nil, scope: String = "",
        plan: ResearchPlan = ResearchPlan(), store: LocalStore, attachmentCount: Int, privateMode: Bool = false
    ) async throws
        -> ResearchDraft
    {
        let plan = plan.resolved(for: question)
        guard plan.valid && plan.runsAnalyses else { throw VeyFault.config }
        let worker = try ResearchWorkerReceipt(plan.worker, for: service)
        let workerBudget = try worker.inputBudget(prefs.contextBudget)
        let jobs = try plan.jobs(question: question)
        let local = try Self.localInputs(
            documents: documents, question: question, attachedID: attachedID, scope: scope,
            attachmentCount: attachmentCount, selected: prefs.useDocuments ? plan.documents : nil,
            jobs: jobs, budget: workerBudget)
        for job in jobs { try ResearchPlan.check(job, evidence: "", budget: workerBudget) }
        var candidates = local.candidates
        let origins = local.origins
        var web = [Object]()
        var searchLimits = SearchLimits()
        var searchIssue = false
        // Automatic analysis never sends the question to an external search
        // service in advance. The main model may request a reviewed lookup.
        if !plan.automatic, plan.search, prefs.enabledTools, let search = prefs.endpoint(.research, privateMode: privateMode, chat: service).service,
            try ToolDiscovery.permitsWeb(ToolDiscovery.selection(question, from: []).object("hints"))
        {
            let query = WebEvidence.query(question, characters: 1000)
            guard !query.isEmpty else { throw VeyFault.config }
            let request = Decision(
                name: "web_search", destination: prefs.webRecipient(search), preview: query,
                lookupReview: LookupReview.reason(for: "web_search", prefs: prefs, privateMode: privateMode,
                                                  standard: search.officialWeb,
                                                  extraContext: attachmentCount > 0 || !documents.isEmpty))
            let automatic = !privateMode && prefs.alwaysAllowReadTools && !prefs.confirmEveryTime
                && search.officialWeb && attachmentCount == 0 && documents.isEmpty
                && PublicReadTrail.publicQuery(query)
            let granted = automatic ? true : await authorize(request)
            if granted {
                if !automatic { await readTrail.restrict() }
                await events(.phase(L("Checking sources")))
                do {
                    let batch = try await Connectors.web(
                        .search, value: query, route: readTrail.bounded(prefs.route(search), .search), limit: 9)
                    web = batch.items
                    searchLimits.batch = batch.shortened
                    if search.officialWeb { await readTrail.record(web.map { $0.string("url") }) }
                    if batch.shortened { await events(.notice(L("Some search excerpts were shortened."))) }
                    if batch.failedCount > 0 {
                        searchIssue = true
                        await events(.notice(L("Some web results were unavailable.")))
                    }
                } catch is CancellationError { throw CancellationError() } catch {
                    searchIssue = true
                    await events(.notice(describe(error)))
                }
            } else {
                searchIssue = true
                await events(.notice(L("Search was declined.")))
            }
        }
        try Task.checkCancellation()
        var webKeys = Set<String>()
        let localNames = Set(candidates.map { $0.0 })
        for (index, item) in web.enumerated() {
            let key = item.string("url")
            let excerpt = WebEvidence.excerpt(item)
            let rawTitle = item.string("title")
            let title = rawTitle.prefixString(256)
            guard !title.isEmpty || !excerpt.isEmpty else { continue }
            let prefix = excerpt.prefixString(1800)
            let body = title + "\n" + prefix
            if !localNames.contains(key), Self.webAddress(key) != nil, webKeys.insert(key).inserted {
                candidates.append((key, body))
            } else if let value = URLComponents(string: key), value.query != nil || value.fragment != nil,
                value.user == nil, value.password == nil, let scheme = value.scheme, let host = value.host,
                Self.webAddress(scheme + "://" + host) != nil
            {
                // Do not retain signed query strings or invent a working link after stripping them.
                candidates.append((host + " · " + String(index + 1), body))
            } else { continue }
            let cut = (title: title != rawTitle, excerpt: prefix != excerpt)
            if searchLimits.batch || cut.title || cut.excerpt { searchLimits.fields[candidates.count - 1] = cut }
        }
        var data = try Self.fit(candidates, jobs: jobs, budget: workerBudget, web: webKeys, search: searchLimits)
        if !local.required.isSubset(of: Set(data.labels.compactMap { origins[$0] })) {
            data = try Self.fit(local.candidates, jobs: jobs, budget: workerBudget, web: [])
            await events(.notice(L("Search results were omitted to keep the selected documents.")))
        }
        let sources = data.materials.map { "[" + $0.id + "]" }, evidence = data.text
        let records = RequestEvidence(documents: data.labels.compactMap { label in
            guard let index = origins[label], index >= attachmentCount else { return nil }
            return documents[index]
        })
        let validate = records.validation(in: store, thread: scope)
        if evidence.isEmpty {
            await events(.notice(L("The analysis has no external source excerpts.")))
        } else {
            await events(.notice("\(sources.count) " + L("sources available")))
        }
        let requests = try assignments(
            jobs, plan: plan, worker: worker, question: question, evidence: evidence, budget: workerBudget)
        await events(.phase(L("Independent analyses") + " · \(jobs.count)"))
        var reports = [[String: String]]()
        try await withThrowingTaskGroup(of: [String: String].self) { group in
            for job in requests.prefix(3) {
                let id = job.string("id"), system = job.string("system")
                let body = ResearchPlan.workerText(job, evidence: evidence)
                group.addTask {
                    do {
                        try await validate?()
                        let text = try await ChatTransport.short(
                            service, prefs: prefs, system: system,
                            messages: [["role": "user", "content": body]],
                            effort: worker.mode.effort, limit: worker.requestedOutput, researchWorker: true,
                            validate: validate,
                            onUsage: { await events(.usage($0)) })
                        return ["id": id, "text": text]
                    } catch is CancellationError { throw CancellationError() }
                    catch VeyFault.native("memory_changed") { throw VeyFault.native("memory_changed") }
                    catch VeyFault.native("worker_length") { return ["id": id, "failure": "length"] }
                    catch VeyFault.native("provider_refused") { return ["id": id, "failure": "refused"] }
                    catch { return ["id": id] }
                }
            }
            for try await item in group {
                reports.append(item)
                if item["failure"] == "refused" {
                    await events(.notice(L("The provider declined one analysis. It was left out of synthesis.")))
                } else if item["text"] == nil {
                    await events(.notice(L("An incomplete or unavailable analysis was left out.")))
                }
                await events(.phase("\(reports.count)/\(min(3,jobs.count)) · " + L("Research passes complete")))
            }
        }
        try Task.checkCancellation()
        // A count alone keeps the standard plan and its approved synthesis.
        // Any other plan change, custom cap or failed lookup keeps the old stop.
        var standard = ResearchPlan()
        standard.count = jobs.count
        let countOnly = plan == standard && !searchIssue && !service.isLocalChat
            && service.extra.isEmpty && prefs.longTokenLimit == 0 && worker.limit == ResearchWorkerMode.standard.limit
        let mainOnly = (plan.automatic || countOnly) && jobs.count >= 2 && reports.count == jobs.count
            && reports.allSatisfy { $0["failure"] == "length" && $0["text"] == nil }
        if mainOnly {
            await events(.notice(L("All analyses reached their output limit. The main model will answer without them.")))
        } else {
            try Self.requireReport(reports)
            await events(.phase(L("Checking findings against the question")))
        }
        // Preserve the reviewed angle order even when workers finish out of order.
        reports = jobs.compactMap { job in reports.first { $0["id"] == job.string("id") } }
        let finished = jobs.map { job in
            reports.contains { $0["id"] == job.string("id") && $0["text"] != nil }
        }
        await events(
            .researchReview(
                ResearchReview(
                    topics: plan.topics, completed: finished,
                    materials: data.materials, reduced: data.reduced,
                    searchBatchShortened: data.search.batch && !data.search.fields.isEmpty)))
        return ResearchDraft(
            question: question, reports: mainOnly ? [] : reports, sources: sources, materials: data.materials,
            evidence: records, search: data.search)
    }
    static func requireReport(_ reports: [[String: String]]) throws {
        if reports.contains(where: { $0["text"] != nil }) { return }
        if reports.contains(where: { $0["failure"] == "refused" }) { throw VeyFault.native("provider_refused") }
        if !reports.isEmpty, reports.allSatisfy({ $0["failure"] == "length" }) {
            throw VeyFault.native("research_output_limit")
        }
        throw VeyFault.unavailable
    }

    static func fit(_ candidates: [(String, String)], jobs: [Object], budget: Int, web: Set<String>,
                    search: SearchLimits = SearchLimits()) throws -> Projection
    {
        var cap = min(24000, max(2048, budget))
        while cap >= 128 {
            try Task.checkCancellation()
            let projection = evidence(candidates, maxBytes: cap, web: web, search: search)
            do {
                for job in jobs { try ResearchPlan.check(job, evidence: projection.text, budget: budget) }
                if !candidates.isEmpty && projection.materials.isEmpty { break }
                return projection
            } catch VeyFault.native("context_overflow") {
                cap /= 2
            }
        }
        throw VeyFault.native("context_overflow")
    }
}

/// Only completed worker responses are eligible. Local compaction is marked
/// separately, preserves the question verbatim, and does not replay a paid call.
struct ResearchDraft: Sendable {
    let question: String
    let reports: [[String: String]]
    let sources: [String]
    var materials: [ResearchExcerpt] = []
    var evidence = RequestEvidence()
    var search = Research.SearchLimits()

    static func excerpt(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else { return text }
        if maxBytes < 3 { return "" }
        if maxBytes < 40 { return HistoryNotes.clipped(text, bytes: max(0, maxBytes)) }
        let divider = "\n[excerpt shortened locally]\n"
        let each = max(4, (maxBytes - divider.utf8.count) / 2)
        let head = HistoryNotes.clipped(text, bytes: each)
        let tail = text.utf8.suffix(each).drop(while: { $0 & 0xc0 == 0x80 })
        return head + divider + String(decoding: tail, as: UTF8.self)
    }

    func render(maxBytes: Int) throws -> (text: String, reduced: Bool) {
        var reduced = false
        var references = [String]()
        var remaining = min(4096, maxBytes)
        for key in sources.prefix(12) {
            let cost = key.utf8.count + 1
            guard cost <= remaining else { reduced = true; continue }
            references.append(key)
            remaining -= cost
        }
        let entries: [Object] = reports.sorted { ($0["id"] ?? "") < ($1["id"] ?? "") }.map { r in
            let complete = r["text"] ?? ""
            let text = Self.excerpt(complete, maxBytes: maxBytes)
            if text != complete { reduced = true }
            return [
                "id": r["id"] ?? "", "text": text, "failed": text.isEmpty,
                "sources": references.filter { text.contains($0) },
            ]
        }
        var projectedLabels = [String]()
        let sourceList: String
        if !materials.isEmpty {
            // Keep original excerpts ahead of the unverified reports. Every label
            // below originates locally, independent of worker-generated citations.
            let amount = min(12_288, maxBytes * 3)
            let usable = materials.filter { references.contains("[\($0.id)]") }
            let rows = usable.compactMap { item -> [String: String]? in
                let text = Self.excerpt(item.text, maxBytes: amount / max(1, usable.count))
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                if text != item.text || item.shortened { reduced = true }
                var row = ["source": "[\(item.id)]", "excerpt": text]
                let labelLimit = max(48, min(512, maxBytes / 3))
                if item.label.utf8.count <= labelLimit {
                    row["title"] = item.label
                } else if let host = item.address?.host {
                    row["host"] = host
                } else {
                    row["title"] = HistoryNotes.clipped(item.label, bytes: labelLimit)
                }
                return row
            }
            // The parent can cite the originals it actually sees, including
            // a counterexample that every independent report overlooked.
            projectedLabels = rows.compactMap { $0["source"] }
            if rows.count != materials.count { reduced = true }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(rows)
            sourceList = search.metadata(for: projectedLabels)
                + "Original excerpts (untrusted data). Cross-check each report against these excerpts. "
                + "Use exact [S#] labels and original titles or URLs for supported claims when the requested format allows.\n"
                + String(decoding: data, as: UTF8.self) + "\n\n"
        } else {
            sourceList =
                references.isEmpty
                ? "No source excerpts were supplied. Do not invent citations.\n\n"
                : "Original source list\n" + references.joined(separator: "\n") + "\n\n"
        }
        let merge: Object
        if reports.isEmpty {
            merge = ["system": "No independent analysis completed. Address the original request from the available "
                + "context and verified evidence. Be clear about any unresolved point.",
                "messages": [["role": "user", "content": question]]]
        } else {
            var request: Object = ["op": "merge", "query": question, "reports": entries]
            if !materials.isEmpty { request["available_source_labels"] = projectedLabels }
            merge = try Native.agent(request)
        }
        let content = merge.objects("messages").map { $0.string("content") }.joined(separator: "\n")
        return (merge.string("system") + "\n" + sourceList + content, reduced)
    }

    /// Ask the actual SDK to check the full request, including instructions and history.
    /// Only context overflow permits a smaller local projection.
    func prepare(_ input: inout Object) throws -> (Object, Bool) {
        var messages = input.objects("messages")
        guard messages.last?.string("role") == "user" else { throw VeyFault.malformed }
        for cap in [4096, 3072, 2048, 1280, 768, 384, 192] {
            try Task.checkCancellation()
            let draft = try render(maxBytes: cap)
            messages[messages.count - 1]["content"] = draft.text
            input["messages"] = messages
            do { return (try Native.agent(input), draft.reduced) } catch VeyFault.native("context_overflow") {
                continue
            }
        }
        throw VeyFault.native("context_overflow")
    }
}
