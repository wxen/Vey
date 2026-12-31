import Foundation

struct ModelListing: Sendable {
    var models: [String]
    var counters = [String: Double]()
}

/// The model list and a single reply are distinct diagnostics. Neither one
/// participates in chat routing, tool execution or the saved transcript.
enum ServiceCheck: Sendable {
    case listing, reply

    func perform(
        _ input: Service, prefs: Preferences, transientKey: String? = nil, transientProxy: String? = nil,
        validate: (@Sendable () async throws -> Void)? = nil
    ) async throws -> (summary: String, models: [String]) {
        try Task.checkCancellation()
        var service = input
        service.enabled = true
        if self == .listing && service.model.isEmpty && service.requiresModel { service.model = "discovery" }
        if transientKey != nil { service.keyID = nil }
        if transientProxy != nil { service.proxyID = nil }
        service = try service.validated()
        let saved = prefs.services.first(where: { $0.id == service.id })
        if service.keyID != nil {
            guard let saved, service.sharesCredentialScope(with: saved), service.keyID == saved.keyID else {
                throw NetworkFault.originMismatch
            }
        }
        switch self {
        case .listing:
            let listing = try await Connectors.models(
                service, prefs: prefs, transientKey: transientKey, transientProxy: transientProxy)
            try Task.checkCancellation()
            let counters = listing.counters.keys.sorted().map { "\($0)  \(listing.counters[$0] ?? 0)" }
                .joined(separator: " · ")
            let label = service.kind == .chat && !service.isLocalChat
                ? L("Model list received. Reply generation not tested.") : L("Connected")
            let unit = listing.models.count == 1 ? L("entry") : L("entries")
            return (label + " · \(listing.models.count) " + unit + (counters.isEmpty ? "" : "  " + counters), listing.models)
        case .reply:
            guard service.kind == .chat, !service.isLocalChat, saved?.isLocalChat != true else {
                throw VeyFault.config
            }
            // Never forward custom generation fields, activate a backup
            // credential or retry a refused proxy connection directly.
            service.extra = ""
            service.alternateKeyID = nil
            service.directOnProxyAuth = false
            let route = try prefs.route(service, transientKey: transientKey, transientProxy: transientProxy)
            let answer = try await ChatTransport.receive(
                Exchange(), route: route, service: service, system: "",
                messages: [["role": "user", "content": "Reply with OK."]],
                tools: [], effort: "none", stream: service.stream, budget: 128, validate: validate)
            try Task.checkCancellation()
            if answer.refused { throw VeyFault.native("provider_refused") }
            if answer.outputLimitReached { throw VeyFault.native("model_output_limit") }
            guard answer.done, !answer.incomplete, !answer.resumable else {
                throw VeyFault.native("truncated_stream")
            }
            let invisible = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
            guard answer.calls.isEmpty, answer.text.rangeOfCharacter(from: invisible.inverted) != nil else {
                throw VeyFault.native("no_text")
            }
            return (L("Test reply received."), [])
        }
    }
}

enum Connectors {
    static func auth(_ url: URL, route: ServiceRoute) throws -> URLRequest {
        guard route.accepts(url) else { throw NetworkFault.originMismatch }
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if !route.apiKey.isEmpty { r.setValue("Bearer " + route.apiKey, forHTTPHeaderField: "Authorization") }
        return r
    }
    static func fetch(_ r: URLRequest, route: ServiceRoute, limit: Int = 2 * 1024 * 1024) async throws -> Data {
        try await fetchResponse(r, route: route, limit: limit).0
    }
    static func fetchResponse(_ r: URLRequest, route: ServiceRoute, limit: Int, webOperation: WebOperation? = nil)
        async throws -> (Data, HTTPURLResponse)
    {
        let (data, response) = try await Wire.data(r, route: route, limit: limit)
        // The status describes the Fetch service's ability to extract text.
        // It cannot attest to an HTTP status at the requested page.
        if response.statusCode == 404, webOperation == .read, route.provider == "deepseek",
           Service.isDeepSeekRoot(route.baseURL), r.httpMethod == "POST",
           r.url?.absoluteString == Service.deepSeekOrigin + "/v1/tools/fetch", response.url == r.url {
            throw VeyFault.native("deepseek_fetch_404")
        }
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        return (data, response)
    }
    static func models(
        _ s: Service, prefs: Preferences, transientKey: String? = nil, transientProxy: String? = nil
    ) async throws -> ModelListing {
        var route = try prefs.route(s, transientKey: transientKey, transientProxy: transientProxy)
        if s.kind == .chat { route = Native.modelRoute(route) }
        guard let url = URL(string: route.baseURL) else { throw NetworkFault.badEndpoint }
        if s.kind == .mcp {
            let client = MCPPeer(route)
            return ModelListing(models: try await client.list().map { $0.string("name") })
        }
        if s.kind == .catalog {
            return ModelListing(models: try await catalog(s, route: route).map(\.name))
        }
        if s.kind == .search {
            let hits = try await search("Model Context Protocol", route: route, limit: 1)
            return ModelListing(models: hits.map { $0.string("title") })
        }
        if prefs.connector(for: s)?.adapter == "sub2api" {
            let r = try auth(url.appendingPathComponent("models"), route: route)
            let data = try await fetch(r, route: route)
            let listing = try Native.object(data)
            guard listing["error"] == nil || listing["error"] is NSNull else { throw VeyFault.native("provider_error") }
            let names = listing.objects("data").compactMap { $0["id"] as? String }
            var counters = [String: Double]()
            let usage = try auth(url.appendingPathComponent("usage"), route: route)
            if let raw = try? await fetch(usage, route: route), let values = try? Native.object(raw) {
                for k in ["quota", "balance", "used", "quota_used", "remaining", "total_cost", "remaining_balance"]
                {
                    if let n = values[k] as? Double { counters[k] = n }
                }
            }
            return ModelListing(models: Array(names.prefix(1000)), counters: counters)
        }
        var opts: Object = [
            "op": "models", "allowLocalHTTP": true, "provider": s.provider, "baseURL": route.baseURL,
            "apiKey": route.apiKey, "model": s.model,
        ]
        var names = [String](), visited = Set<String>()
        for _ in 0..<8 {
            let request = try Native.request(Native.provider(opts), for: route)
            let data = try await fetch(request, route: route, limit: 4 * 1024 * 1024)
            guard let raw = String(data: data, encoding: .utf8) else { throw NetworkFault.response }
            let decoded = try Native.provider([
                "op": "parseModels", "provider": s.provider, "data": raw,
            ])
            names += decoded["models"] as? [String] ?? []
            let field = decoded.string("nextPageToken").isEmpty ? "after" : "nextPageToken"
            let token = decoded.string(field)
            if token.isEmpty || !visited.insert(token).inserted || names.count > 1500 { break }
            opts[field] = token
        }
        return ModelListing(models: Array(Set(names)).sorted())
    }
    /// The legacy Exa route remains available for custom gateways that implement only search.
    static func search(_ query: String, route: ServiceRoute, limit: Int = 5) async throws -> [Object] {
        try await web(.search, value: query, route: route, limit: limit).items
    }

    static func web(_ operation: WebOperation, value: String, route: ServiceRoute, limit: Int = 5)
        async throws -> ProviderPages
    {
        let call = try WebRequest(operation: operation, value: value, route: route, limit: limit)
        let data: Data
        do {
            data = try await fetchResponse(call.request, route: route, limit: call.byteLimit, webOperation: operation).0
        } catch NetworkFault.http(429) {
            throw VeyFault.native(route.webTrial ? "trial_limited" : "web_limited")
        }
        try Task.checkCancellation()
        return try call.decode(data)
    }
    static func catalog(_ s: Service, prefs: Preferences) async throws -> [Plugin] {
        try await catalog(s, route: prefs.route(s))
    }
    private static func catalog(_ s: Service, route: ServiceRoute) async throws -> [Plugin] {
        guard let url = URL(string: route.baseURL), s.kind == .catalog, url.scheme == "https" else {
            throw VeyFault.config
        }
        let request = try auth(url, route: route)
        let data = try await fetch(request, route: route, limit: 512 * 1024)
        return try decodeCatalog(data, source: s.id)
    }
    static func decodeCatalog(_ data: Data, source: String) throws -> [Plugin] {
        struct Index: Decodable { let plugins: [Plugin] }
        // Validate the raw bytes before the platform decoder can collapse duplicate keys.
        let valid = data.withUnsafeBytes { bytes in
            vey_catalog_valid(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count) == 1
        }
        guard valid, let decoded = try? JSONDecoder().decode(Index.self, from: data) else {
            throw VeyFault.malformed
        }
        return decoded.plugins.map { entry in
            var plugin = entry
            plugin.source = source
            return plugin
        }
    }
}

actor MCPPeer {
    let route: ServiceRoute
    private var version = "2026-07-28"
    private var session: String?
    private var serial = 0
    private var tools = [Object]()
    typealias Fetch = @Sendable (URLRequest, ServiceRoute) async throws -> (Data, HTTPURLResponse)
    private let transport: Fetch
    private let cache: ToolCatalogCache
    private var reusable = true
    private var expires: ContinuousClock.Instant?
    init(
        _ route: ServiceRoute, cache: ToolCatalogCache = .shared,
        transport: @escaping Fetch = {
            try await Wire.data($0, route: $1, limit: 2 * 1024 * 1024)
        }
    ) {
        self.route = route
        self.cache = cache
        self.transport = transport
    }
    private func post(_ method: String, params: Object = [:], schema: Object? = nil) async throws -> Object {
        guard let url = URL(string: route.baseURL) else { throw NetworkFault.badEndpoint }
        serial += 1
        let id = serial
        var payload: Object = ["op": "rpc", "method": method, "id": id, "version": version, "params": params]
        if let schema { payload["inputSchema"] = schema }
        let packet = try Native.tools(payload)
        var req = try Connectors.auth(url, route: route)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: packet.object("body"))
        for (header, v) in packet.object("headers") {
            let key = header.lowercased()
            guard
                ["content-type", "accept", "mcp-protocol-version", "mcp-method", "mcp-name"].contains(key)
                    || key.hasPrefix("mcp-param-"), let value = v as? String,
                !value.contains("\n"), !value.contains("\r")
            else { throw VeyFault.malformed }
            req.setValue(value, forHTTPHeaderField: header)
        }
        if let session { req.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        let (data, response) = try await transport(req, route)
        if data.range(of: Data("notifications/tools/list_changed".utf8)) != nil {
            reusable = false
            await cache.invalidate(route.id)
        }
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        if method == "initialize", let sid = response.value(forHTTPHeaderField: "Mcp-Session-Id") {
            guard sid.count < 512, sid.utf8.allSatisfy({ (33...126).contains($0) }) else {
                throw VeyFault.malformed
            }
            session = sid
        }
        if method == "notifications/initialized" { return [:] }
        return try Native.tools([
            "op": "reply", "method": method, "id": id, "data": String(decoding: data, as: UTF8.self),
        ])
    }
    func definitions(key: ToolCatalogCache.Key?) async throws -> Data {
        if let key, let reuse = await cache.load(key) {
            let packet = try Native.object(reuse)
            tools = packet.objects("tools")
            return reuse
        }
        let definitions = try await list()
        try Task.checkCancellation()
        let data = try JSONSerialization.data(
            withJSONObject: ["tools": definitions], options: .withoutEscapingSlashes)
        guard data.count <= 384 * 1024 else { throw NetworkFault.tooLarge }
        if let key, let expires, reusable, version == "2026-07-28", session == nil {
            await cache.store(data, for: key, until: expires)
        }
        return data
    }

    func list() async throws -> [Object] {
        if !tools.isEmpty { return tools }
        do {
            let meta = try await post("server/discover").object("result")
            // The host uses one-shot HTTP and has no change-notification subscription.
            if meta.object("capabilities").object("tools").flag("listChanged") { reusable = false }
        } catch {
            try Task.checkCancellation()
            if let e = error as? NetworkFault {
                guard case .http(let code) = e, [400, 404, 405, 406, 415, 422].contains(code) else { throw e }
            } else if !(error is VeyFault) {
                throw error
            }
            reusable = false
            version = "2025-11-25"
            let result = try await post("initialize").object("result")
            let actual = result.string("protocolVersion")
            guard ["2025-03-26", "2025-06-18", "2025-11-25"].contains(actual),
                result.object("capabilities")["tools"] != nil
            else { throw VeyFault.malformed }
            version = actual
            _ = try await post("notifications/initialized")
        }
        var cursor = "", visited = Set<String>(), found = [Object](), bytes = 0
        var complete = false
        var seen = Set<String>()
        for _ in 0..<10 {
            try Task.checkCancellation()
            let sent = ContinuousClock.now
            let part = try await post("tools/list", params: cursor.isEmpty ? [:] : ["cursor": cursor])
            let life = part.integer("ttlMs")
            if life <= 0 || !["private", "public"].contains(part.string("cacheScope")) {
                reusable = false
            } else {
                let useBy = sent.advanced(by: .milliseconds(min(life, 300_000)))
                expires = min(expires ?? useBy, useBy)
            }
            let incoming = part.objects("tools")
            for var item in incoming {
                item["source"] = route.id
                let size = try JSONSerialization.data(withJSONObject: item, options: .withoutEscapingSlashes).count
                // An incomplete catalog cannot authorize dispatch. Only a full,
                // unambiguous traversal can replace the in-memory method set.
                guard found.count < 256, bytes + size + 1 <= 384 * 1024 - 64 else {
                    throw NetworkFault.tooLarge
                }
                guard seen.insert(item.string("name")).inserted else { throw VeyFault.malformed }
                bytes += size + 1
                found.append(item)
            }
            cursor = part.string("nextCursor")
            if cursor.isEmpty { complete = true; break }
            guard cursor.utf8.count <= 4096, visited.insert(cursor).inserted else { throw VeyFault.malformed }
            guard found.count < 256 else { throw NetworkFault.tooLarge }
        }
        guard complete else { throw NetworkFault.tooLarge }
        tools = found
        return tools
    }
    func call(name: String, args: Object) async throws -> (text: String, failed: Bool) {
        guard let tool = tools.first(where: { $0.string("name") == name }) else { throw VeyFault.toolDenied }
        do {
            let result = try await post(
                "tools/call", params: ["name": name, "arguments": args], schema: tool.object("inputSchema"))
            return try Self.delivery(result)
        } catch {
            // Let the next user turn rediscover. Never replay a failed action here.
            await cache.invalidate(route.id)
            throw error
        }
    }

    static func delivery(_ result: Object) throws -> (text: String, failed: Bool) {
        var text = result.string("text")
        if text.isEmpty, let structured = result["structuredContent"] as? Object {
            text = try Native.json(structured)
        }
        let failed = result.flag("isError")
        return ((failed ? "Tool error. " : "") + String(text.prefix(12000)), failed)
    }
}

/// A refresh accumulates a new shelf in memory. The UI applies it only if the
/// repository list, credentials and proxy profiles still match the snapshot.
struct CatalogShelf: Sendable {
    var items = [Plugin]()
    var messages = [String]()
    var received = [(Service, [Plugin])]()

    static func offline(_ prefs: Preferences, bundled: [Plugin]) -> Self {
        var shelf = Self()
        for repo in prefs.repositories {
            if let copy = prefs.catalogCopies?.first(where: { $0.matches(repo) }) {
                shelf.append(copy.entries)
                shelf.messages.append(repo.title + " · " + L("Saved catalog"))
            }
        }
        shelf.complete(prefs, bundled: bundled)
        return shelf
    }

    private mutating func append(_ entries: [Plugin]) {
        var sources = Set(items.compactMap(\.source))
        for source in Set(entries.compactMap(\.source)) where sources.insert(source).inserted {
            items.append(contentsOf: entries.filter { $0.source == source })
        }
    }

    private mutating func complete(_ prefs: Preferences, bundled: [Plugin]) {
        guard prefs.repositories.contains(where: \.isOfficialCatalog),
            !items.contains(where: { $0.source == "official" }), !bundled.isEmpty else { return }
        append(bundled)
        messages.append(L("Bundled catalog · offline"))
    }

    typealias Load = @Sendable (Service, Preferences) async throws -> [Plugin]

    static func refresh(
        _ prefs: Preferences, bundled: [Plugin],
        load: Load = { service, prefs in try await Connectors.catalog(service, prefs: prefs) }
    ) async throws -> Self {
        var shelf = Self()
        var fallback = [Service]()
        for service in prefs.repositories {
            try Task.checkCancellation()
            if service.isOfficialCatalog && shelf.items.contains(where: { $0.source == "official" }) { continue }
            do {
                let entries = try await load(service, prefs)
                try Task.checkCancellation()
                let origin = service.isOfficialCatalog ? "official" : service.id
                let rows = entries.map { entry in
                    var value = entry
                    value.source = origin
                    return value
                }
                guard !rows.isEmpty else { throw VeyFault.malformed }
                shelf.append(rows)
                shelf.received.append((service, rows))
                shelf.messages.append(service.title + " · " + L("Updated"))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                shelf.messages.append(service.title + " · " + describe(error))
                fallback.append(service)
            }
        }
        for repo in fallback {
            guard let copy = prefs.catalogCopies?.first(where: { $0.matches(repo) }),
                let source = copy.entries.first?.source, !shelf.items.contains(where: { $0.source == source })
            else { continue }
            shelf.append(copy.entries)
            shelf.messages.append(repo.title + " · " + L("Saved catalog"))
        }
        shelf.complete(prefs, bundled: bundled)
        return shelf
    }

    func canApply(snapshot: Preferences, current: Preferences) -> Bool {
        snapshot.repositories == current.repositories && snapshot.proxies == current.proxies
    }
}

/// Request and response projections share the original URL and the same hit budget.
/// Neither a route credential nor a search payload may enter a progress description.
enum WebOperation: String, Sendable { case search, read }

struct ProviderPages {
    let items: [Object]
    let shortened: Bool
    let failedCount: Int
}

struct WebRequest {
    let request: URLRequest
    let byteLimit: Int
    private let parse: Object
    private let operation: WebOperation
    private let credential: String

    // The selected provider sees the full URL. Keep credential-bearing links and
    // opaque download paths out of remote readers. The SDK separately checks hosts.
    static func shareable(_ value: String) -> Bool {
        guard value.utf8.count <= 512, let parts = URLComponents(string: value),
            parts.scheme == "https", parts.host != nil, parts.user == nil, parts.password == nil,
            parts.port == nil, parts.query == nil, parts.fragment == nil,
            !parts.percentEncodedPath.contains("%") else { return false }
        let path = parts.path.lowercased()
        guard !["token", "password", "secret", "api_key", "apikey", "signature", "credential", "session", "oauth"]
            .contains(where: { path.contains($0) }) else { return false }
        return path.range(of: "[a-z0-9]{32}", options: .regularExpression) == nil
    }

    init(operation: WebOperation, value: String, route: ServiceRoute, limit: Int = 5) throws {
        guard ["exa", "tavily", "brave", "deepseek"].contains(route.provider), (1...20).contains(limit) else {
            throw VeyFault.config
        }
        let deepSeek = route.provider == "deepseek"
        let root = deepSeek ? Service.deepSeekOrigin : Service.preset(.search, route.provider).baseURL
        let legacy = route.provider == "exa" && operation == .search && route.baseURL != root
        if deepSeek {
            guard Service.isDeepSeekRoot(route.baseURL) else { throw NetworkFault.originMismatch }
        } else if !legacy && root != route.baseURL { throw NetworkFault.originMismatch }
        if route.webTrial {
            guard route.provider == "tavily", route.apiKey.isEmpty else { throw VeyFault.config }
        } else if !legacy && route.apiKey.isEmpty { throw NetworkFault.missingKey }
        var post: Object = [
            "op": "request", "provider": route.provider, "baseURL": legacy ? route.baseURL : root, "apiKey": route.apiKey,
        ]
        var response: Object = ["op": "parse", "provider": route.provider]
        if !legacy {
            post["webAction"] = operation.rawValue
            response["webAction"] = operation.rawValue
            if route.webTrial { post["keyless"] = true }
        }
        switch operation {
        case .search:
            post["query"] = value
            post["limit"] = limit
            if route.provider == "exa", !route.model.isEmpty { post["model"] = route.model }
            if legacy { post["highlights"] = true }
            else { response["limit"] = limit }
        case .read:
            guard route.provider != "brave" else { throw VeyFault.config }
            guard Self.shareable(value) else { throw VeyFault.native("public_web_link") }
            post["url"] = value
            response["url"] = value
        }
        let packet = try Native.provider(post)
        request = try Native.request(packet, for: route)
        self.operation = operation
        credential = route.apiKey
        parse = response
        byteLimit = (legacy ? 3 : 2) * 1024 * 1024
    }

    func decode(_ data: Data) throws -> ProviderPages {
        guard data.count <= byteLimit else { throw NetworkFault.tooLarge }
        var input = parse
        if parse["webAction"] != nil {
            // Preserve duplicate keys for the strict SDK parser. Decoding via
            // JSONSerialization first would collapse them into a single value.
            guard let raw = String(data: data, encoding: .utf8) else { throw NetworkFault.response }
            input["data"] = raw
        } else {
            input["data"] = try Native.object(data)
        }
        let packet = try Native.provider(input)
        let rows = packet.objects("results")
        if !credential.isEmpty {
            for row in rows {
                let fields = ["title", "url", "text", "publishedDate"].map { row.string($0) }
                    + ((row["highlights"] as? [Any] ?? []).compactMap { $0 as? String })
                guard !fields.contains(where: {
                    $0 == credential || (credential.utf8.count >= 6 && $0.contains(credential))
                }) else { throw NetworkFault.response }
            }
        }
        let failures = packet.integer("failedCount")
        if operation == .read {
            guard failures == 0, rows.count == 1, !rows[0].string("text").isEmpty else { throw VeyFault.unavailable }
        } else if failures > 0 && rows.isEmpty { throw VeyFault.unavailable }
        return ProviderPages(items: rows, shortened: packet.flag("truncated"), failedCount: failures)
    }
}
