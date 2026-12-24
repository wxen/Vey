// SPDX-License-Identifier: MIT
// Compile alongside the app's actual Agent, Research, ChatTransport and store.
// No app preferences, real accounts, Keychain entries or networking are loaded here.
import Foundation

func L(_ english: String) -> String { english }
func describe(_ error: Error) -> String { "Unavailable" }
enum Vault {
    static func read(_ key: String) throws -> String { throw VeyFault.permission }
}
enum MediaEngine {
    static func image(_ prompt: String, input: Data?, route: ServiceRoute) async throws -> Data {
        throw VeyFault.unavailable
    }
    static func video(_ prompt: String, route: ServiceRoute) async throws -> Data {
        throw VeyFault.unavailable
    }
    static func speak(_ prompt: String, route: ServiceRoute) async throws -> Data {
        throw VeyFault.unavailable
    }
}

enum NetworkFault: Error, Equatable {
    case badEndpoint, invalidProxy, missingKey, originMismatch, redirect, response, overloaded, tooLarge
    case http(Int)
}
struct ServiceRoute: Sendable {
    let id: String
    let provider: String
    let model: String
    let baseURL: String
    let apiKey: String
    var voice = ""
    var proxyID: String?
    var proxyURL: String?
    var directOnProxyAuth = false
    var concurrency = 8
    var proxyConcurrency = 8
    var requestsPerMinute = 0
    var timeout: Double = 120
    func accepts(_ url: URL) -> Bool {
        url.absoluteString == baseURL + (provider == "deepseek" ? "/chat/completions" : "/responses")
    }
}

private func emit(_ object: Object) throws {
    let data = Data((try Native.json(object) + "\n").utf8)
    try FileHandle.standardOutput.write(contentsOf: data)
}

/// Receive just the sanitized API response in memory. The test runner supplies
/// the delivery schedule. This actor never observes provider or proxy credentials.
private actor Delivery {
    static let shared = Delivery()
    private var pending = [Int: CheckedContinuation<Data, Error>]()
    private var index = 0
    func submit(_ body: Data) async throws -> Data {
        guard index < 4 else { throw VeyFault.unavailable }
        let parsed = try Native.object(body)
        index += 1
        let key = index
        return try await withCheckedThrowingContinuation { handle in
            pending[key] = handle
            do { try emit(["kind": "request", "id": key, "body": parsed]) } catch {
                pending.removeValue(forKey: key)
                handle.resume(throwing: error)
            }
        }
    }
    func respond(_ line: String) {
        guard let record = try? Native.object(Data(line.utf8)),
            let handle = pending.removeValue(forKey: record.integer("id"))
        else { return }
        guard record.flag("ok"), let serialized = try? Native.json(record.object("response")) else {
            handle.resume(throwing: NetworkFault.response)
            return
        }
        handle.resume(returning: Data(serialized.utf8))
    }
}

enum Wire {
    static func accepts(_ url: URL) -> Bool {
        ["https://api.deepseek.com", "https://api.openai.com/v1"].contains(url.absoluteString)
    }
    static func stream(
        _ request: URLRequest, route: ServiceRoute,
        onBytes: (Data) async throws -> Void
    ) async throws -> HTTPURLResponse {
        throw NetworkFault.response
    }
    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (
        Data, HTTPURLResponse
    ) {
        guard let url = request.url, route.accepts(url), route.apiKey.isEmpty,
            request.value(forHTTPHeaderField: "Authorization") == nil,
            let body = request.httpBody, body.count <= 180_000,
            let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { throw NetworkFault.badEndpoint }
        let data = try await Delivery.shared.submit(body)
        guard data.count <= limit else { throw NetworkFault.tooLarge }
        return (data, reply)
    }
}

@main struct Study {
    static func main() async {
        do {
            guard let setup = readLine(), CommandLine.arguments.count == 2 else { throw VeyFault.malformed }
            let input = try Native.object(Data(setup.utf8))
            DispatchQueue.global().async {
                while let line = readLine() {
                    Task { await Delivery.shared.respond(line) }
                }
            }
            let root = URL(fileURLWithPath: CommandLine.arguments[1])
            guard root.lastPathComponent.hasPrefix("vey-research-") else { throw VeyFault.malformed }
            let store = LocalStore(at: root.appendingPathComponent("fixture.sqlite"), origin: "synthetic")
            let provider = input.string("provider")
            guard ["deepseek", "openai-responses"].contains(provider) else { throw VeyFault.malformed }
            var model = Service.preset(.chat, provider)
            model.useTools = false
            model.stream = false
            let research = input.flag("research")
            var prefs = Preferences()
            prefs.services = [model]
            prefs.enabledTools = false
            prefs.useMemory = false
            prefs.useDocuments = research
            prefs.builtInSearch = false
            prefs.depth = input.string("depth") == "medium" ? 2 : 3
            prefs.contextBudget = input.integer("budget")
            let docs = input.objects("docs")
            let evidence = docs.map { "[" + $0.string("id") + "]\n" + $0.string("text") }.joined(
                separator: "\n\n")
            for (position, doc) in docs.enumerated() {
                let entry = Recall(
                    title: doc.string("id"), text: doc.string("text"), updated: 2_000_000 - position)
                try await store.save(entry, document: true)
            }
            let chat = Conversation(title: "Synthetic review")
            let message = Message(
                role: "user", text: input.string("question"),
                attachmentExcerpt: research ? nil : evidence)
            try await store.persist(chat, messages: [message])
            let agent = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
            let turn = UserTurn(
                conversation: chat, history: [message], research: research, image: nil, mime: nil)
            try emit(["kind": "start"])
            let (plan, history, bench) = try await agent.prepare(turn, routes: [model])
            guard history.count == 1, bench.selected.isEmpty, plan.integer("omitted_messages") == 0 else {
                throw VeyFault.malformed
            }
            try emit(["kind": "parent", "estimate": plan.integer("estimated_tokens")])
            let reply = try await ChatTransport.receive(
                Exchange(), route: prefs.route(model), service: model,
                system: plan.string("system"), messages: history, tools: [], effort: plan.string("depth"),
                stream: false, budget: input.integer("outputCap"), onDelta: { _ in }, onCall: { _ in })
            try emit([
                "kind": "final", "text": reply.text,
                "complete": reply.done && !reply.incomplete && !reply.refused,
            ])
        } catch {
            try? emit(["kind": "failure"])
        }
    }
}

enum Language { static let code = "en" }
