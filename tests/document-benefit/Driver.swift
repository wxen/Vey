// SPDX-License-Identifier: MIT
// The test process runs with networking denied. The transport accepts responses
// over stdin, after the real SDK and evidence checks have prepared the request.
import Foundation

enum Vault {
    static func read(_ id: String) throws -> String { fatalError("No account belongs in this fixture") }
}
extension ChatTransport {
    typealias Wire = Channel
    typealias Connectors = Channel
}

private func report(_ row: Object) throws {
    let text = try Native.json(row)
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

private actor State {
    static let current = State()
    var step = 0
    var stopped = false
    var declined = 0
    func next() throws -> Int {
        step += 1
        guard step <= 4 else { throw VeyFault.native("limit") }
        return step
    }
    func event(_ item: TurnEvent) {
        switch item {
        case .incomplete, .refused: stopped = true
        default: break
        }
    }
    func refuse() -> Bool {
        declined += 1
        return false
    }
}

enum Channel {
    static func stream(_ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void)
        async throws -> HTTPURLResponse { fatalError("Streaming is disabled") }
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await route.beforeResume?()
        guard let payload = request.httpBody, payload.count < 32768, route.provider == "deepseek",
            route.apiKey.isEmpty, route.proxyURL == nil, route.id == "study",
            request.url?.absoluteString == "https://api.deepseek.com/chat/completions"
        else { throw VeyFault.config }
        let step = try await State.current.next()
        let body = try Native.object(payload)
        try report(["event": "request", "step": step, "body": body])
        guard let reply = readLine(), reply.utf8.count < 32768 else { throw VeyFault.malformed }
        let bytes = Data(reply.utf8)
        guard !((try Native.object(bytes))["stop"] is Bool) else { throw CancellationError() }
        return bytes
    }
}

@main struct DocumentRound {
    static func main() async throws {
        guard CommandLine.arguments.count == 4 else { throw VeyFault.config }
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let uid = CommandLine.arguments[2]
        let dir = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        let rows = try Native.object(Data(contentsOf: path)).objects("cases")
        guard let item = rows.first(where: { $0.string("id") == uid }) else { throw VeyFault.config }
        let scope = "synthetic-" + uid
        let url = dir.appendingPathComponent("chat.sqlite")
        guard !FileManager.default.fileExists(atPath: url.path) else { throw VeyFault.config }
        let db = LocalStore(at: url, origin: "study")
        for (i, note) in item.objects("notes").enumerated() {
            try await db.save(Recall(id: note.string("id"), title: note.string("title"),
                                     text: note.string("body"), updated: 2_000_000 - i), document: true)
        }
        let chat = Conversation(id: scope, title: "Synthetic documents")
        let question = Message(id: "msg-" + uid, role: "user", text: item.string("question"), time: 10000)
        try await db.persist(chat, messages: [question])
        var service = Service.preset(.chat, "deepseek")
        service.id = "study"
        service.model = "deepseek-flash"
        service.useTools = true
        service.stream = false
        service.extra = #"{"max_tokens":1024}"#
        var prefs = Preferences()
        prefs.services = [service]
        prefs.selectedChat = service.id
        prefs.depth = 1
        prefs.autoFallback = false
        prefs.builtInSearch = false
        for use in WebUse.allCases { prefs.choose(.disabled, for: use) }
        prefs.enabledTools = true
        prefs.useMemory = false
        prefs.useDocuments = true
        prefs.retrieveEarlier = false
        prefs.contextBudget = 8192
        prefs.maxRounds = 3
        let agent = Agent(prefs: prefs, store: db, events: { await State.current.event($0) },
                          allow: { _ in await State.current.refuse() })
        let turn = UserTurn(conversation: chat, history: [question], research: false, image: nil, mime: nil)
        var status = "complete"
        do {
            try await agent.run(turn)
        } catch is CancellationError {
            status = "cancelled"
        } catch {
            status = "failure"
        }
        if await State.current.stopped { status = "incomplete" }
        try report(["event": "end", "state": status, "steps": await State.current.step,
                    "denied": await State.current.declined])
    }
}
