// SPDX-License-Identifier: MIT
// Offline fixture for one synthetic Vey turn. No preferences, keychain or network transport.
import Foundation
import Darwin

func L(_ english: String) -> String { english }
func describe(_ error: Error) -> String { "Unavailable" }
enum Language { static let code = "en" }
enum Vault {
    static func read(_ key: String) throws -> String { throw Failure.blocked }
}
enum MediaEngine {
    static func image(_ prompt: String, input: Data?, route: ServiceRoute) async throws -> Data {
        throw Failure.blocked
    }
    static func video(_ prompt: String, route: ServiceRoute) async throws -> Data { throw Failure.blocked }
    static func speak(_ prompt: String, route: ServiceRoute) async throws -> Data { throw Failure.blocked }
}

private enum Failure: String, Error {
    case setup, missingSource, alteredSource, projection, blocked, request, role, unexpectedID
    case missingReply, badReply, declined, incomplete, noResult, host
}

private func emit(_ record: Object) throws {
    let bytes = Data((try Native.json(record) + "\n").utf8)
    try FileHandle.standardOutput.write(contentsOf: bytes)
}

private struct StudyCase: Decodable {
    struct Note: Decodable { let title, text: String }
    let mode, id, language, query: String
    let notes: [Note]
    let adapter: String?

    static func parse() throws -> Self {
        guard CommandLine.arguments.count == 1, let line = readLine(), line.utf8.count <= 96_000,
            let item = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)),
            ["audit", "preflight", "research", "single"].contains(item.mode), InitialNote.valid(item.id),
            ["native", "metadata"].contains(item.adapter ?? "native"),
            !item.language.isEmpty, !item.query.isEmpty, item.query.utf8.count <= 12_000,
            !item.query.utf8.contains(0), (4...6).contains(item.notes.count),
            Set(item.notes.map(\.title)).count == item.notes.count,
            item.notes.allSatisfy({ !$0.title.isEmpty && !$0.text.isEmpty &&
                $0.title.utf8.count <= 256 && $0.text.utf8.count <= 8192 &&
                !$0.title.utf8.contains(0) && !$0.text.utf8.contains(0) })
        else { throw Failure.setup }
        return item
    }
}

private struct Projection: Sendable {
    let query: String
    let block: String
    let materials: [ResearchExcerpt]
    let jobs: [String]
    let single: Bool

    static func load(_ item: StudyCase, in store: LocalStore, scope: String, budget: Int) async throws -> Self? {
        let hint = try Native.agent(["op": "topic", "query": item.query.prefixString(1500), "topics": [Object]()])
        let terms = hint["keywords"] as? [String] ?? []
        // The optional equal-evidence control adds retrieval metadata only. Leave
        // the question, title and visible body unchanged. Never access an answer key.
        let tags = item.adapter == "metadata" ? terms : []
        for (index, note) in item.notes.enumerated() {
            let doc = Recall(id: "source-\(index)", title: note.title, text: note.text, updated: 2_000_000 - index, tags: tags)
            try await store.save(doc, document: true)
        }
        // This is also the single chat's source block. Require complete native selection
        // in every arm, including preflight. Never substitute a hand-picked passage.
        let files = try await store.matching(true, query: item.query, thread: scope)
        let passages = try Research.passages(files.items, question: item.query, attachedID: nil, scope: scope)
        if item.mode == "audit" {
            // Run passage extraction against all stored rows as an independent
            // diagnostic to distinguish a missed store hit from an excerpt miss.
            let all = try await store.recalls(true)
            let direct = try Research.passages(all, question: item.query, attachedID: nil, scope: scope)
            try emit(["kind": "audit", "id": item.id, "adapter": item.adapter ?? "native",
                      "keywords": terms, "stored": all.map(\.title), "matching": files.items.map(\.title),
                      "passages": passages.map { $0.0 }, "directPassages": direct.map { $0.0 },
                      "limited": files.limited, "complete": !files.limited && passages.count == item.notes.count])
            return nil
        }
        guard !files.limited, passages.count == item.notes.count else { throw Failure.missingSource }
        let jobs = try ResearchPlan().jobs(question: item.query)
        let fitted = try Research.fit(passages, jobs: jobs, budget: budget, web: [])
        let materials = fitted.materials
        guard !fitted.reduced, materials.count == item.notes.count,
            item.notes.allSatisfy({ note in materials.contains {
                $0.label.utf8.elementsEqual(note.title.utf8) && $0.text.utf8.elementsEqual(note.text.utf8)
            }}),
            fitted.text.count <= 12_000, materials.allSatisfy({ $0.text.utf8.count <= 12_288 / materials.count })
        else { throw Failure.alteredSource }
        let texts = jobs.map { ResearchPlan.workerText($0, evidence: fitted.text) }
        guard texts.count == 3, Set(texts).count == 3 else { throw Failure.role }
        let sources = materials.map { ["id": $0.id, "title": $0.label, "text": $0.text] }
        try emit(["kind": "evidence", "id": item.id, "evidence": fitted.text, "materials": sources, "complete": true])
        return Self(query: item.query, block: fitted.text, materials: materials, jobs: texts, single: item.mode == "single")
    }

    func checkFinal(_ text: String) throws {
        if single {
            let expected = query + "\n\n<attachment>\n" + block + "\n</attachment>"
            guard text.utf8.elementsEqual(expected.utf8) else { throw Failure.projection }
            return
        }
        // ResearchDraft.render serializes each original excerpt as a JSON row.
        let lines = text.components(separatedBy: "\n")
        guard let line = lines.first(where: { $0.hasPrefix("[{\"excerpt\":") }),
            let rows = try? JSONDecoder().decode([[String: String]].self, from: Data(line.utf8)),
            rows.count == materials.count, text.utf8.suffix(query.utf8.count).elementsEqual(query.utf8),
            let index = lines.firstIndex(of: "Evidence (unverified reports)"), index + 1 < lines.count,
            let entries = try? JSONSerialization.jsonObject(with: Data(lines[index + 1].utf8)) as? [Object],
            entries.count == 3, entries.allSatisfy({ !$0.string("text").isEmpty })
        else { throw Failure.projection }
        for (row, source) in zip(rows, materials) {
            guard row["source"] == "[\(source.id)]", row["title"]?.utf8.elementsEqual(source.label.utf8) == true,
                row["excerpt"]?.utf8.elementsEqual(source.text.utf8) == true
            else { throw Failure.projection }
        }
    }
}

// One actor owns request numbering, stdout and outstanding continuations. A dedicated
// blocking read waits for one broker reply without blocking the other worker tasks.
private actor Bridge {
    static let shared = Bridge()
    private var projection: Projection?
    private var pending = [Int: CheckedContinuation<Data, Error>]()
    private var roles = Set<Int>()
    private var calls = 0
    private var reading = false
    private var failed: Failure?
    private var reviewed = false
    private var shortened = false
    private var finalSent = false
    private var answer = ""

    func start(_ item: Projection) { projection = item }
    func failure() -> Failure? { failed }

    func abort(_ failure: Failure) {
        if failed == nil { failed = failure }
        let waiting = pending
        pending.removeAll()
        for handle in waiting.values { handle.resume(throwing: failure) }
    }

    func event(_ signal: TurnEvent) {
        switch signal {
        case .researchReview(let review):
            guard !reviewed, review.topics == ResearchPlan.defaults, review.completed == [true, true, true],
                !review.reduced, review.materials == projection?.materials
            else { abort(.incomplete); return }
            reviewed = true
        case .notice(let value):
            if value == "Research excerpts were shortened to fit the selected context." { shortened = true }
        case .delta(let text):
            guard finalSent, answer.isEmpty else { abort(.unexpectedID); return }
            answer = text
        case .incomplete, .refused: abort(.incomplete)
        case .initialNotes, .media, .review, .caption: abort(.blocked)
        default: break
        }
    }

    func finish() throws -> Object {
        if let failed { throw failed }
        guard let projection, calls == (projection.single ? 1 : 4), finalSent, pending.isEmpty,
            !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw Failure.noResult }
        return ["kind": "final", "text": answer, "complete": true, "reportsShortened": shortened]
    }

    func submit(_ data: Data, validated: Bool) async throws -> Data {
        if let failed { throw failed }
        guard let p = projection, !finalSent, validated == !p.single,
            let body = try? Native.object(data),
            Set(body.keys) == ["messages", "max_tokens", "model", "stream", "thinking", "reasoning_effort"],
            body.string("model") == "deepseek-flash", body["stream"] as? Bool == false,
            body.string("reasoning_effort") == "high", body.object("thinking").string("type") == "enabled"
        else { abort(.request); throw Failure.request }
        let messages = body.objects("messages")
        guard messages.count == 2, messages.map({ $0.string("role") }) == ["system", "user"],
            messages.allSatisfy({ Set($0.keys) == ["role", "content"] && !$0.string("content").isEmpty })
        else { abort(.request); throw Failure.request }
        let content = messages[1].string("content")
        let stage: String, role: Int
        if !p.single && calls < 3 {
            guard let slot = p.jobs.firstIndex(where: { $0.utf8.elementsEqual(content.utf8) }),
                roles.insert(slot + 1).inserted, body.integer("max_tokens") == 2048
            else { abort(.role); throw Failure.role }
            role = slot + 1
            stage = "worker"
        } else {
            guard pending.isEmpty, body.integer("max_tokens") == 16384,
                p.single ? calls == 0 : (reviewed && roles == [1, 2, 3] && calls == 3)
            else { abort(.request); throw Failure.request }
            try p.checkFinal(content)
            role = 0
            stage = p.single ? "single" : "synthesis"
            finalSent = true
        }
        calls += 1
        let id = calls
        return try await withCheckedThrowingContinuation { handle in
            pending[id] = handle
            do {
                try emit(["kind": "request", "id": id, "stage": stage, "role": role, "body": body])
                readNext()
            } catch { abort(.request) }
        }
    }

    private func readNext() {
        guard !reading, !pending.isEmpty else { return }
        reading = true
        DispatchQueue.global().async {
            let line = readLine()
            Task { await self.receive(line) }
        }
    }

    private func receive(_ line: String?) {
        reading = false
        guard let line else { abort(.missingReply); return }
        struct Reply: Decodable {
            struct Response: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let role, content: String }
                    let message: Message
                    let finish_reason: String
                }
                let choices: [Choice]
            }
            let id: Int
            let ok: Bool
            let response: Response?
        }
        guard line.utf8.count <= 1_048_576,
            let reply = try? JSONDecoder().decode(Reply.self, from: Data(line.utf8))
        else { abort(.badReply); return }
        guard let handle = pending[reply.id] else { abort(.unexpectedID); return }
        guard reply.ok else { abort(.declined); return }
        guard let choices = reply.response?.choices, choices.count == 1,
            let choice = choices.first, choice.finish_reason == "stop", choice.message.role == "assistant",
            !choice.message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let raw = try? Native.object(Data(line.utf8)), let item = raw.object("response").objects("choices").first,
            item.object("message")["refusal"] == nil || item.object("message")["refusal"] is NSNull,
            item.object("message")["tool_calls"] == nil || item.object("message")["tool_calls"] is NSNull
        else { abort(.incomplete); return }
        // Pass only the visible answer and finish signal to the real provider parser.
        // Extra response fields, including private reasoning, are never forwarded.
        let message = ["role": "assistant", "content": choice.message.content]
        let clean: Object = ["choices": [["message": message, "finish_reason": choice.finish_reason] as Object]]
        guard let json = try? Native.json(clean) else { abort(.badReply); return }
        pending.removeValue(forKey: reply.id)
        handle.resume(returning: Data(json.utf8))
        readNext()
    }
}

extension Wire {
    static func stream(_ request: URLRequest, route: ServiceRoute,
                       receive: (Data) async throws -> Void) async throws -> HTTPURLResponse {
        await Bridge.shared.abort(.blocked)
        throw Failure.blocked
    }

    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        guard route.provider == "deepseek", route.model == "deepseek-flash",
            route.baseURL == "https://api.deepseek.com", route.apiKey.isEmpty,
            route.proxyID == nil, route.proxyURL == nil, !route.directOnProxyAuth,
            let url = request.url, url.absoluteString == route.baseURL + "/chat/completions", route.accepts(url),
            request.httpMethod == "POST", let body = request.httpBody, body.count <= 256_000,
            (request.allHTTPHeaderFields ?? [:]).keys.allSatisfy({ ["content-type", "accept"].contains($0.lowercased()) }),
            let status = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { await Bridge.shared.abort(.blocked); throw Failure.blocked }
        try await route.beforeResume?()
        let data = try await Bridge.shared.submit(body, validated: route.beforeResume != nil)
        guard data.count <= limit else { throw Failure.badReply }
        return (data, status)
    }
}

@main struct Study {
    static func main() async {
        _ = umask(0o077)
        _ = signal(SIGPIPE, SIG_IGN)
        do {
            let item = try StudyCase.parse()
            if let result = try await execute(item) { try emit(result) }
        } catch {
            let issue = await Bridge.shared.failure() ?? (error as? Failure) ?? .host
            try? emit(["kind": "failure", "reason": issue.rawValue])
            exit(1)
        }
    }

    private static func execute(_ item: StudyCase) async throws -> Object? {
        let files = FileManager.default
        let dir = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent(".vey-study-" + uuid(), isDirectory: true)
        try files.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: dir) }
        let store = LocalStore(at: dir.appendingPathComponent("fixture.sqlite"), origin: "synthetic")
        let chat = Conversation(id: "study-thread", title: "Synthetic study")
        var service = Service.preset(.chat, "deepseek")
        service.useTools = false
        service.stream = false
        guard service.keyID == nil, service.alternateKeyID == nil, service.extra.isEmpty else { throw Failure.blocked }
        var prefs = Preferences()
        prefs.services = [service]
        prefs.depth = 3
        prefs.contextBudget = 24576
        prefs.useDocuments = item.mode == "research"
        prefs.autoRemember = false
        prefs.useMemory = false
        prefs.retrieveEarlier = false
        prefs.autoFallback = false
        prefs.enabledTools = false
        prefs.builtInSearch = false
        prefs.maxRounds = 0
        guard let p = try await Projection.load(item, in: store, scope: chat.id, budget: prefs.contextBudget),
            item.mode != "preflight" else { return nil }
        await Bridge.shared.start(p)
        let user = Message(id: "study-user", role: "user", text: item.query, attachmentExcerpt: p.single ? p.block : nil)
        try await store.persist(chat, messages: [user])
        let agent = Agent(prefs: prefs, store: store, events: { await Bridge.shared.event($0) },
                          allow: { _ in await Bridge.shared.abort(.blocked); return false })
        try await agent.run(UserTurn(conversation: chat, history: [user], research: !p.single, image: nil, mime: nil))
        return try await Bridge.shared.finish()
    }
}
