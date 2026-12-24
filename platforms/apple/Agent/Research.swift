import Foundation

struct Research {
    let prefs: Preferences
    let service: Service
    let events: EventSink
    let authorize: Permission
    func collect(question: String, documents: [Recall]) async throws -> String {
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
        var candidates = [(String, String)]()
        for item in web {
            let key = item.string("url")
            let excerpt = (item["highlights"] as? [String] ?? []).joined(separator: "\n")
            if !key.isEmpty { candidates.append((key, item.string("title") + "\n" + excerpt.prefixString(1800))) }
        }
        for doc in documents.filter(\.enabled).prefix(8) {
            let v = try Native.tools([
                "op": "local", "name": "document_find",
                "arguments": [
                    "query": question.prefixString(1000),
                    "text": doc.text, "limit": 3,
                ] as Object, "max_bytes": 3200,
            ])
            let text = v.objects("passages").isEmpty ? doc.text.prefixString(2400) : v.string("text")
            candidates.append((doc.title.isEmpty ? doc.id : doc.title, text))
        }
        let sources = candidates.map { $0.0 }
        let evidence = candidates.map { "[\($0.0)]\n\($0.1)" }.joined(separator: "\n\n").prefixString(18000)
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
                            messages: [["role": "user", "content": body]], effort: "medium", limit: 2048)
                        return ["id": id, "text": text]
                    } catch is CancellationError { throw CancellationError() } catch { return ["id": id] }
                }
            }
            for try await item in group {
                reports.append(item)
                await events(.phase("\(reports.count)/\(min(3,jobs.count)) · " + L("Research passes complete")))
            }
        }
        try Task.checkCancellation()
        guard reports.contains(where: { $0["text"] != nil }) else { throw VeyFault.unavailable }
        let entries: [Object] = reports.sorted { ($0["id"] ?? "") < ($1["id"] ?? "") }.map { r in
            let text = r["text"] ?? ""
            return [
                "id": r["id"] ?? "", "text": text, "failed": text.isEmpty,
                "sources": Array(sources.filter { text.contains($0) }.prefix(12)),
            ]
        }
        let merge = try Native.agent(["op": "merge", "query": question, "reports": entries])
        await events(.phase(L("Checking findings against the question")))
        let sourceList = sources.prefix(12).joined(separator: "\n")
        return merge.string("system") + "\n"
            + merge.objects("messages").map { $0.string("content") }.joined(separator: "\n")
            + (sources.isEmpty ? "" : "\nOriginal source list\n" + sourceList)
    }
}
