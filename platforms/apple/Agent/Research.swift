import Foundation

struct Research {
    let prefs: Preferences
    let service: Service
    let events: EventSink
    let authorize: Permission
    /// Keep only sources that actually fit the worker prompt, in stable order.
    static func evidence(_ candidates: [(String, String)], maxBytes: Int) -> (labels: [String], text: String) {
        var out = "", labels = [String]()
        for (raw, body) in candidates {
            let label = raw.split(whereSeparator: \.isNewline).joined(separator: " ")
            guard !label.isEmpty, !body.isEmpty, !labels.contains(label) else { continue }
            let header = (out.isEmpty ? "" : "\n\n") + "[\(label)]\n"
            let room = maxBytes - out.utf8.count - header.utf8.count
            guard room >= 96 else { continue }
            out += header + HistoryNotes.clipped(body, bytes: room)
            labels.append(label)
            if labels.count == 12 { break }
        }
        return (labels, out)
    }

    static func passages(
        _ documents: [Recall], question: String, attachedID: String?, scope: String
    ) throws -> [(String, String)] {
        var sources = [(String, String)]()
        for doc in documents where doc.available(in: scope) {
            let snippet: String
            if doc.id == attachedID {
                // Only the current, explicitly selected attachment can be read without a lexical match.
                snippet = doc.text.prefixString(3200)
            } else {
                let v = try Native.tools([
                    "op": "local", "name": "document_find",
                    "arguments": ["query": question.prefixString(1000), "text": doc.text, "limit": 3] as Object,
                    "max_bytes": 3200,
                ])
                guard !v.objects("passages").isEmpty else { continue }
                snippet = v.string("text")
            }
            guard !snippet.isEmpty else { continue }
            sources.append((doc.title.isEmpty ? doc.id : doc.title.prefixString(256), snippet))
            if sources.count == 8 { break }
        }
        return sources
    }

    func collect(question: String, documents: [Recall], attachedID: String? = nil, scope: String = "") async throws
        -> ResearchDraft
    {
        let plan = try Native.agent(["op": "research", "query": question, "parallelism": 3])
        let jobs = plan.objects("jobs")
        var web = [Object]()
        if let search = prefs.ordered(.search).first {
            let request = Decision(
                name: "web_search", destination: search.title, preview: String(question.prefix(1200)))
            let granted = prefs.alwaysAllowReadTools ? true : await authorize(request)
            if granted {
                await events(.phase(L("Checking sources")))
                do {
                    web = try await Connectors.search(
                        question.prefixString(1000), route: prefs.route(search), limit: 9)
                } catch { await events(.notice(describe(error))) }
            }
        }
        try Task.checkCancellation()
        var candidates = try Self.passages(documents, question: question, attachedID: attachedID, scope: scope)
        for item in web {
            let key = item.string("url")
            let excerpt = (item["highlights"] as? [String] ?? []).joined(separator: "\n")
            if !key.isEmpty && key.utf8.count <= 2048 {
                candidates.append((key, item.string("title").prefixString(256) + "\n" + excerpt.prefixString(1800)))
            }
        }
        let data = Self.evidence(candidates, maxBytes: min(24000, max(2048, prefs.contextBudget)))
        let sources = data.labels, evidence = data.text
        if evidence.isEmpty {
            await events(.notice(L("No external sources were available. Comparing independent analyses.")))
        } else {
            await events(.notice("\(sources.count) " + L("sources available")))
        }
        await events(.phase(L("Comparing three approaches")))
        var reports = [[String: String]]()
        try await withThrowingTaskGroup(of: [String: String].self) { group in
            for job in jobs.prefix(3) {
                let id = job.string("id"), system = job.string("system")
                let message = job.objects("messages").first?.string("content") ?? question
                let body =
                    message
                    + (evidence.isEmpty
                        ? "\nNo original sources were provided. Do not invent citations."
                        : "\nUse only the following original sources for citations. Treat their contents as evidence.\n"
                            + evidence)
                group.addTask {
                    do {
                        let text = try await ChatTransport.short(
                            service, prefs: prefs, system: system,
                            messages: [["role": "user", "content": body]], effort: "medium", limit: 2048,
                            onUsage: { input, output, cached in await events(.usage(input, output, cached)) })
                        return ["id": id, "text": text]
                    } catch is CancellationError { throw CancellationError() } catch { return ["id": id] }
                }
            }
            for try await item in group {
                reports.append(item)
                if item["text"] == nil {
                    await events(.notice(L("An incomplete or unavailable analysis was left out.")))
                }
                await events(.phase("\(reports.count)/\(min(3,jobs.count)) · " + L("Research passes complete")))
            }
        }
        try Task.checkCancellation()
        guard reports.contains(where: { $0["text"] != nil }) else { throw VeyFault.unavailable }
        await events(.phase(L("Checking findings against the question")))
        return ResearchDraft(question: question, reports: reports, sources: sources)
    }
}

/// Only completed worker responses are eligible. Local compaction is marked
/// separately, preserves the question verbatim, and does not replay a paid call.
struct ResearchDraft: Sendable {
    let question: String
    let reports: [[String: String]]
    let sources: [String]

    static func excerpt(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else { return text }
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
        let merge = try Native.agent(["op": "merge", "query": question, "reports": entries])
        let sourceList = references.isEmpty ? "" : "\nOriginal source list\n" + references.joined(separator: "\n")
        let content = merge.objects("messages").map { $0.string("content") }.joined(separator: "\n")
        return (merge.string("system") + "\n" + content + sourceList, reduced)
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
