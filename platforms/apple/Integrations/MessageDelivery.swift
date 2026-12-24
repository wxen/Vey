// SPDX-License-Identifier: MIT
import Darwin
import Foundation

struct InboxAccount: Equatable, Sendable {
    let id: String
    let provider: String

    init(id: String, provider: String) {
        self.id = id
        self.provider = provider
    }

    init(_ route: ServiceRoute) {
        self.init(id: route.id, provider: route.provider)
    }
}

struct BridgeItem: Decodable, Identifiable, Equatable, Sendable {
    enum CodingKeys: String, CodingKey {
        case row, provider, account, direction, sender, room, text, state, thread, createdAt, dueAt, remoteID
        case attempts, error
        case messageID = "id"
    }
    let row: Int
    let messageID: String
    let provider: String
    let account: String
    let direction: String
    let sender: String
    let room: String
    let text: String
    let state: String
    let thread: String
    let createdAt: Int
    let dueAt: Int
    let remoteID: String
    let attempts: Int
    let error: String
    var id: String { direction + "-" + String(row) }
    var owner: InboxAccount { InboxAccount(id: account, provider: provider) }
    var incoming: Bool { direction == "in" }
    var date: Date { Date(timeIntervalSince1970: Double(createdAt) / 1000) }
    var dueDate: Date { Date(timeIntervalSince1970: Double(dueAt) / 1000) }
}

struct InboxPage: Sendable {
    let items: [BridgeItem]
    let more: Bool
}

struct InboxReceipt: Sendable {
    let inserted: Int
    let more: Bool
    let hasGaps: Bool
}

enum Delivery: Sendable {
    case waiting
    case updated(BridgeItem)
}

enum InboxAction: Sendable {
    case read
    case cancel
    case closeUncertain
    case recordReceipt(String)
}

protocol InboxTransport: Sendable {
    func transfer(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (
        Data, HTTPURLResponse
    )
}

struct InboxWire: InboxTransport {
    func transfer(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (
        Data, HTTPURLResponse
    ) {
        try await Wire.data(request, route: route, limit: limit)
    }
}

/// The actor isolates the database handle. It never stores keys or network plans.
private final class InboxDatabase {
    private let handle: OpaquePointer

    init(file: URL) throws {
        guard file.isFileURL else { throw VeyFault.database }
        // Foundation normalizes /private/var back to /var on Apple platforms.
        // Resolve the parent through POSIX and preserve SQLite's no-follow check on the final file.
        guard let parent = realpath(file.deletingLastPathComponent().path, nil) else { throw VeyFault.database }
        defer { free(parent) }
        let path = String(cString: parent) + "/" + file.lastPathComponent
        guard let ptr = vey_im_open(path) else { throw VeyFault.database }
        handle = ptr
    }

    deinit { vey_im_close(handle) }

    func run(_ fields: Object) throws -> Object {
        try Native.unpack(vey_im_call(handle, Native.json(fields)), vey_im_free)
    }
}

actor MessageBridge {
    private let databaseFile: @Sendable () throws -> URL
    private let transport: any InboxTransport
    private let clock: @Sendable () -> Int
    private var database: InboxDatabase?
    private var active = Set<String>()

    init(
        databaseFile: @escaping @Sendable () throws -> URL,
        transport: any InboxTransport = InboxWire(),
        clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 * 1_000) }
    ) {
        self.databaseFile = databaseFile
        self.transport = transport
        self.clock = clock
    }

    private func call(_ account: InboxAccount, _ arguments: Object) throws -> Object {
        if database == nil { database = try InboxDatabase(file: databaseFile()) }
        guard let database else { throw VeyFault.database }
        var fields = arguments
        fields["provider"] = account.provider
        fields["account"] = account.id
        fields["nowMs"] = clock()
        return try database.run(fields)
    }

    private func acquire(_ route: ServiceRoute) throws {
        try Task.checkCancellation()
        guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
        guard active.insert(route.id).inserted else { throw NetworkFault.overloaded }
    }

    func list(_ account: InboxAccount, before: Int? = nil, outgoingOnly: Bool = false) throws -> InboxPage {
        var args: Object = ["op": "list", "limit": 60]
        if let before { args["before"] = before }
        if outgoingOnly { args["direction"] = "out" }
        let result = try call(account, args)
        return try InboxPage(
            items: result.objects("items").map { try Encode.read(BridgeItem.self, $0) },
            more: result.flag("more"))
    }

    func update(_ item: BridgeItem, action: InboxAction) throws -> BridgeItem {
        guard !active.contains(item.account) else { throw NetworkFault.overloaded }
        var fields: Object = ["id": item.messageID]
        switch action {
        case .read:
            guard item.incoming else { throw VeyFault.config }
            fields["op"] = "ack"
        case .cancel:
            guard !item.incoming else { throw VeyFault.config }
            fields["op"] = "cancel"
        case .closeUncertain:
            guard !item.incoming else { throw VeyFault.config }
            fields["op"] = "resolve"
            fields["delivered"] = false
        case .recordReceipt(let id):
            guard !item.incoming else { throw VeyFault.config }
            fields["op"] = "resolve"
            fields["delivered"] = true
            fields["remoteID"] = id
        }
        return try Encode.read(BridgeItem.self, call(item.owner, fields).object("item"))
    }

    private func checked(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        guard let url = request.url, route.accepts(url) else { throw NetworkFault.originMismatch }
        let (data, response) = try await transport.transfer(request, route: route, limit: limit)
        guard response.url == url else { throw NetworkFault.originMismatch }
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        guard data.count <= limit else { throw NetworkFault.tooLarge }
        return data
    }

    func receive(_ route: ServiceRoute) async throws -> InboxReceipt {
        try acquire(route)
        defer { active.remove(route.id) }
        let account = InboxAccount(route)
        var args: Object = ["op": "poll", "apiKey": route.apiKey, "baseURL": route.baseURL, "timeout": 0]
        if route.provider == "slack" { args["room"] = route.model }
        let plan = try call(account, args)
        let request = try Native.request(plan, for: route)
        let data = try await checked(request, route: route, limit: 4 * 1_048_576)
        try Task.checkCancellation()
        var input: Object = [
            "op": "ingest", "data": try Native.object(data), "revision": plan.integer("revision"),
        ]
        if route.provider == "slack" { input["room"] = route.model }
        if !route.voice.isEmpty { input["selfID"] = route.voice }
        let result = try call(account, input)
        return InboxReceipt(
            inserted: result.integer("inserted"), more: result.flag("more"),
            hasGaps: !result.objects("gaps").isEmpty)
    }

    /// Check the complete room state instead of treating an arbitrary HTTP 404 as proof of plaintext.
    private func requireUnencrypted(_ room: String, route: ServiceRoute) async throws {
        let account = InboxAccount(route)
        let plan = try call(
            account,
            [
                "op": "roomCheck", "room": room,
                "apiKey": route.apiKey, "baseURL": route.baseURL,
            ])
        var request = try Native.request(plan, for: route)
        let suffix = "/m.room.encryption"
        guard var url = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }),
            url.percentEncodedPath.hasSuffix(suffix)
        else { throw VeyFault.config }
        url.percentEncodedPath.removeLast(suffix.count)
        request.url = url.url
        let data = try await checked(request, route: route, limit: 2 * 1_048_576)
        guard let states = try JSONSerialization.jsonObject(with: data) as? [Object],
            states.contains(where: { $0.string("type") == "m.room.create" })
        else {
            throw VeyFault.native("room_unverified")
        }
        if states.contains(where: { $0.string("type") == "m.room.encryption" }) {
            _ = try call(account, ["op": "ingest", "room": room, "data": ["type": "m.room.encryption"]])
            throw VeyFault.native("encrypted_room")
        }
    }

    /// The caller creates one ID when opening the review sheet. Retries reuse the existing row.
    func enqueue(_ account: InboxAccount, id: String, room: String, thread: String, text: String) throws
        -> BridgeItem
    {
        guard !active.contains(account.id) else { throw NetworkFault.overloaded }
        let result = try call(
            account, ["op": "enqueue", "id": id, "room": room, "thread": thread, "text": text])
        return try Encode.read(BridgeItem.self, result.object("item"))
    }

    func deliver(_ item: BridgeItem, route: ServiceRoute, confirmDuplicateRisk: Bool = false) async throws
        -> Delivery
    {
        guard !item.incoming, item.owner == InboxAccount(route) else { throw VeyFault.config }
        guard item.state != "uncertain" || confirmDuplicateRisk else {
            throw VeyFault.native("confirmation_required")
        }
        try acquire(route)
        defer { active.remove(route.id) }
        let account = item.owner
        let id = item.messageID
        if route.provider == "matrix" { try await requireUnencrypted(item.room, route: route) }
        try Task.checkCancellation()
        if item.state == "failed" || item.state == "uncertain" {
            _ = try call(account, ["op": "retry", "id": id, "confirmDuplicateRisk": confirmDuplicateRisk])
        } else if item.state != "pending" && item.state != "retry" {
            throw VeyFault.native("invalid_state")
        }
        guard route.timeout.isFinite, (5...1800).contains(route.timeout) else { throw VeyFault.config }
        let duration = min(max(Int(route.timeout) * 2000 + 30_000, 300_000), 3_900_000)
        let claim = try call(account, ["op": "claim", "id": id, "leaseMs": duration])
        let lease = claim.string("lease")
        guard !lease.isEmpty else { return .waiting }
        let plan: Object
        do {
            try Task.checkCancellation()
            let actual = try Encode.read(BridgeItem.self, claim.object("item"))
            guard actual.row == item.row, actual.owner == item.owner, actual.messageID == item.messageID,
                actual.room == item.room, actual.text == item.text, actual.thread == item.thread
            else { throw VeyFault.native("invalid_state") }
            plan = try call(
                account,
                [
                    "op": "request", "id": id, "lease": lease,
                    "apiKey": route.apiKey, "baseURL": route.baseURL,
                ])
        } catch {
            _ = try? call(account, ["op": "release", "id": id, "lease": lease])
            throw error
        }
        var settlement: Object = ["op": "settle", "id": id, "lease": lease]
        var dispatched = false
        do {
            let request = try Native.request(plan, for: route)
            try Task.checkCancellation()
            dispatched = true
            let (data, response) = try await transport.transfer(request, route: route, limit: 2 * 1_048_576)
            guard request.url == response.url else { throw NetworkFault.originMismatch }
            settlement["status"] = response.statusCode
            if let body = try? Native.object(data) { settlement["data"] = body }
            if let raw = response.value(forHTTPHeaderField: "Retry-After"),
                let seconds = Int(raw), (0...86_400).contains(seconds)
            {
                settlement["retryAfterMs"] = seconds * 1000
            }
        } catch {
            let urlCode = (error as? URLError)?.code
            let offline =
                urlCode == .cannotFindHost || urlCode == .dnsLookupFailed || urlCode == .cannotConnectToHost
            let beforeSend = !dispatched || offline || (error as? NetworkFault) == .invalidProxy
            settlement["failure"] = beforeSend ? "not_sent" : "unknown"
        }
        let result = try call(account, settlement)
        return .updated(try Encode.read(BridgeItem.self, result.object("item")))
    }
}
