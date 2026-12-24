// SPDX-License-Identifier: MIT
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}
private func check(_ condition: Bool, line: Int = #line) throws {
    if !condition { throw Failure(description: "Inbox check failed at line \(line)") }
}
private func rejects(_ operation: () async throws -> Void, line: Int = #line) async throws {
    do { try await operation() } catch { return }
    throw Failure(description: "Expected an error at line \(line)")
}
private func route(_ provider: String, account: String = "main") -> ServiceRoute {
    ServiceRoute(
        id: account, provider: provider, model: provider == "slack" ? "C123" : "",
        baseURL: "https://channel.example",
        apiKey: provider == "telegram" ? "123:test_telegram" : "fixture-key",
        voice: "SELF", timeout: 1800)
}
private func delivered(_ result: Delivery) throws -> BridgeItem {
    guard case .updated(let item) = result else { throw Failure(description: "No updated record") }
    return item
}

private final class Clock: @unchecked Sendable {
    private let mutex = NSLock()
    private var time = 1_700_000_000_000
    func current() -> Int {
        mutex.lock()
        defer { mutex.unlock() }
        return time
    }
    func advance(_ milliseconds: Int) {
        mutex.lock()
        time += milliseconds
        mutex.unlock()
    }
}

private actor StubTransport: InboxTransport {
    enum Step: Sendable {
        case reply(String, status: Int = 200, retry: Int? = nil)
        case offline
        case timeout
        case badOrigin
    }
    private var script: [Step]
    private(set) var sent = [URLRequest]()

    init(_ script: [Step]) { self.script = script }

    func transfer(_ request: URLRequest, route: ServiceRoute, limit: Int) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, route.accepts(url), url.host == "channel.example" else {
            throw Failure(description: "Unexpected service URL")
        }
        sent.append(request)
        guard !script.isEmpty else { throw Failure(description: "Unexpected extra request") }
        switch script.removeFirst() {
        case .offline: throw URLError(.cannotConnectToHost)
        case .timeout: throw URLError(.timedOut)
        case .badOrigin:
            let r = HTTPURLResponse(
                url: URL(string: "https://other.example")!, statusCode: 200,
                httpVersion: nil, headerFields: nil)!
            return (Data("{}".utf8), r)
        case .reply(let content, let status, let retry):
            let headers = retry.map { ["Retry-After": String($0)] } ?? [:]
            let r = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
            return (Data(content.utf8), r)
        }
    }
}

@main
private struct Checks {
    static func make(_ file: URL, _ host: StubTransport, _ time: Clock) -> MessageBridge {
        MessageBridge(databaseFile: { file }, transport: host, clock: { time.current() })
    }

    static func slack(_ file: URL) async throws {
        let events =
            #"{"ok":true,"messages":[{"type":"message","channel":"C123","user":"U1","text":"Hello","ts":"1710000000.111111"},{"type":"message","channel":"C123","user":"SELF","text":"Mine","ts":"1709999999.888800"}]}"#
        let accepted = #"{"ok":true,"channel":"C123","ts":"1710000001.333333"}"#
        let transport = StubTransport([
            .reply(events), .reply(events), .reply(accepted),
            .reply("", status: 429, retry: 30), .reply(accepted), .timeout,
            .reply(accepted), .timeout, .timeout, .offline,
        ])
        let time = Clock()
        let service = route("slack")
        let account = InboxAccount(service)
        let bridge = make(file, transport, time)
        let firstPoll = try await bridge.receive(service)
        try check(firstPoll.inserted == 1)
        try check(try await bridge.receive(service).inserted == 0)
        let incoming = try await bridge.list(account).items[0]
        try check(incoming.messageID == "C123/1710000000.111111" && incoming.state == "unread")
        try check(try await bridge.update(incoming, action: .read).state == "read")
        try await rejects { _ = try await bridge.update(incoming, action: .cancel) }
        try check(try await bridge.list(account, outgoingOnly: true).items.isEmpty)
        let first = try await bridge.enqueue(
            account, id: "first", room: "C123", thread: incoming.remoteID, text: "Reply")
        let duplicate = try await bridge.enqueue(
            account, id: "first", room: "C123", thread: incoming.remoteID, text: "Reply")
        try check(first.id == duplicate.id)
        try await rejects {
            _ = try await bridge.enqueue(account, id: "first", room: "C123", thread: "", text: "Changed")
        }
        try await rejects { _ = try await bridge.deliver(first, route: route("slack", account: "other")) }
        try check(try delivered(await bridge.deliver(first, route: service)).state == "sent")
        let submitted = await transport.sent[2]
        try check(submitted.url?.path == "/api/chat.postMessage")
        try check(try Native.object(submitted.httpBody!).string("thread_ts") == incoming.remoteID)
        let second = try await bridge.enqueue(account, id: "second", room: "C123", thread: "", text: "Second")
        if case .waiting = try await bridge.deliver(second, route: service) {
        } else {
            throw Failure(description: "Slack cooldown was skipped")
        }
        try check(await transport.sent.count == 3)
        let resumed = make(file, transport, time)
        let same = try await resumed.list(account).items[0]
        try check(same == second)
        time.advance(1_100)
        let queued = try delivered(await resumed.deliver(same, route: service))
        try check(queued.state == "retry" && queued.dueAt == time.current() + 30_000)
        if case .waiting = try await resumed.deliver(queued, route: service) {
        } else {
            throw Failure(description: "Retry-After was ignored")
        }
        time.advance(31_000)
        let sent = try delivered(await resumed.deliver(queued, route: service))
        try check(sent.messageID == second.messageID && sent.state == "sent" && sent.attempts == 2)
        time.advance(2_000)
        let third = try await resumed.enqueue(account, id: "third", room: "C123", thread: "", text: "Third")
        let unknown = try delivered(await resumed.deliver(third, route: service))
        try check(unknown.state == "uncertain")
        try await rejects { _ = try await resumed.deliver(unknown, route: service) }
        let fourth = try await resumed.enqueue(account, id: "fourth", room: "C123", thread: "", text: "Fourth")
        if case .waiting = try await resumed.deliver(fourth, route: service) {
        } else {
            throw Failure(description: "Unresolved predecessor was bypassed")
        }
        try check(await transport.sent.count == 6)
        let repeated = try delivered(await resumed.deliver(unknown, route: service, confirmDuplicateRisk: true))
        try check(repeated.messageID == unknown.messageID && repeated.state == "sent")
        time.advance(2_000)
        let unconfirmed = try delivered(await resumed.deliver(fourth, route: service))
        let marked = try await resumed.update(unconfirmed, action: .recordReceipt("1710000002.000011"))
        try check(marked.state == "sent" && marked.remoteID == "1710000002.000011")
        let fifth = try await resumed.enqueue(account, id: "fifth", room: "C123", thread: "", text: "Fifth")
        let uncertain = try delivered(await resumed.deliver(fifth, route: service))
        try check(try await resumed.update(uncertain, action: .closeUncertain).state == "cancelled")
        let sixth = try await resumed.enqueue(account, id: "sixth", room: "C123", thread: "", text: "Sixth")
        let offline = try delivered(await resumed.deliver(sixth, route: service))
        try check(offline.state == "retry")
        try check(try await resumed.update(offline, action: .cancel).state == "cancelled")
        try check(await transport.sent.count == 10)
        let rows = try await resumed.list(account)
        try check(rows.items.count == 7)
        try check(try await resumed.list(account, outgoingOnly: true).items.count == 6)
        try check(try await resumed.list(InboxAccount(route("slack", account: "other"))).items.isEmpty)
    }

    static func matrix(_ file: URL) async throws {
        let encrypted = #"[{"type":"m.room.create"},{"type":"m.room.encryption"}]"#
        let room = #"[{"type":"m.room.create"}]"#
        let transport = StubTransport([
            .reply(encrypted), .reply(room), .timeout, .reply(room),
            .reply(#"{"event_id":"$remote"}"#), .reply("[]"),
        ])
        let time = Clock()
        let service = route("matrix")
        let account = InboxAccount(service)
        let bridge = make(file, transport, time)
        let blocked = try await bridge.enqueue(
            account, id: "blocked", room: "!e:server", thread: "", text: "Test")
        try await rejects { _ = try await bridge.deliver(blocked, route: service) }
        let rows = try await bridge.list(account)
        try check(rows.items[0].error == "encrypted_room" && rows.items[0].state == "failed")
        try check(await transport.sent.count == 1)
        try await rejects {
            _ = try await bridge.enqueue(account, id: "new", room: "!e:server", thread: "", text: "Test")
        }
        let outgoing = try await bridge.enqueue(
            account, id: "matrix-1", room: "!safe:server", thread: "$parent", text: "Test")
        let retry = try delivered(await bridge.deliver(outgoing, route: service))
        try check(retry.state == "retry")
        time.advance(60_000)
        let sent = try delivered(await bridge.deliver(retry, route: service))
        try check(sent.state == "sent" && sent.remoteID == "$remote")
        let plans = await transport.sent
        try check(plans[1].httpMethod == "GET" && plans[1].url?.path.hasSuffix("/state") == true)
        try check(plans[2].httpMethod == "PUT" && plans[2].url == plans[4].url)
        try check(plans[2].url?.path.hasSuffix("/send/m.room.message/matrix-1") == true)
        let unverified = try await bridge.enqueue(
            account, id: "unknown", room: "!no:server", thread: "", text: "Test")
        try await rejects { _ = try await bridge.deliver(unverified, route: service) }
        try check(await transport.sent.count == 6)
    }

    static func telegram(_ file: URL) async throws {
        let updates =
            #"{"ok":true,"result":[{"update_id":7,"message":{"message_id":1,"chat":{"id":-1004},"from":{"id":19},"text":"One"}}]}"#
        let transport = StubTransport([.reply(updates), .reply(#"{"ok":true,"result":[]}"#), .badOrigin])
        let time = Clock()
        let service = route("telegram")
        let account = InboxAccount(service)
        let bridge = make(file, transport, time)
        try check(try await bridge.receive(service).inserted == 1)
        try check(try await bridge.receive(service).inserted == 0)
        let second = await transport.sent[1]
        try check(try Native.object(second.httpBody!).integer("offset") == 8)
        let item = try await bridge.enqueue(account, id: "demo", room: "-1004", thread: "5", text: "Test")
        let bad = ServiceRoute(
            id: service.id, provider: "telegram", model: "", baseURL: service.baseURL,
            apiKey: "bad-token")
        try await rejects { _ = try await bridge.deliver(item, route: bad) }
        let pending = try await bridge.list(account).items[0]
        try check(pending.state == "pending" && pending.attempts == 0)
        let result = try delivered(await bridge.deliver(item, route: service))
        try check(result.state == "uncertain")
        let send = await transport.sent[2]
        try check(try Native.object(send.httpBody!).integer("message_thread_id") == 5)
        for n in 0..<63 {
            _ = try await bridge.enqueue(account, id: "page-\(n)", room: "10", thread: "", text: "Sample")
        }
        let firstPage = try await bridge.list(account)
        let lastPage = try await bridge.list(account, before: firstPage.items.last?.row)
        try check(firstPage.more && firstPage.items.count == 60)
        try check(!lastPage.more && lastPage.items.count == 5)
        try check(Set((firstPage.items + lastPage.items).map(\.row)).count == 65)
    }

    static func main() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let path = folder.appendingPathComponent("inbox.sqlite")
        try await slack(path)
        try await matrix(path)
        try await telegram(path)
        for name in ["inbox.sqlite", "inbox.sqlite-wal", "inbox.sqlite-shm"] {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                for marker in ["fixture-key", "test_telegram"] {
                    try check(data.range(of: Data(marker.utf8)) == nil)
                }
            }
        }
        print("Apple messaging: offline queue, replay, privacy, routing and reconciliation checks passed.")
    }
}
