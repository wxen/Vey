import Foundation

struct ModelListing: Sendable {
    var models: [String]
    var counters = [String: Double]()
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
        let (data, response) = try await Wire.data(r, route: route, limit: limit)
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        return data
    }
    static func models(_ s: Service, prefs: Preferences) async throws -> ModelListing {
        let route = try prefs.route(s)
        guard let url = URL(string: route.baseURL) else { throw NetworkFault.badEndpoint }
        if s.kind == .mcp {
            let client = MCPPeer(route)
            return ModelListing(models: try await client.list().map { $0.string("name") })
        }
        if s.kind == .catalog {
            return ModelListing(models: try await catalog(s, prefs: prefs).map(\.name))
        }
        if s.kind == .search {
            let hits = try await search("Model Context Protocol", route: route, limit: 1)
            return ModelListing(models: hits.map { $0.string("title") })
        }
        if s.pluginID?.hasSuffix(":sub2api") == true {
            let r = try auth(url.appendingPathComponent("models"), route: route)
            let data = try await fetch(r, route: route)
            let names = try Native.object(data).objects("data").compactMap { $0["id"] as? String }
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
            let decoded = try Native.provider([
                "op": "parseModels", "provider": s.provider, "data": JSONSerialization.jsonObject(with: data),
            ])
            names += decoded["models"] as? [String] ?? []
            let field = decoded.string("nextPageToken").isEmpty ? "after" : "nextPageToken"
            let token = decoded.string(field)
            if token.isEmpty || !visited.insert(token).inserted || names.count > 1500 { break }
            opts[field] = token
        }
        return ModelListing(models: Array(Set(names)).sorted())
    }
    static func search(_ query: String, route: ServiceRoute, limit: Int = 5) async throws -> [Object] {
        let req = try Native.request(
            Native.provider([
                "op": "request", "provider": route.provider,
                "model": route.model, "query": query, "limit": limit, "highlights": true,
                "baseURL": route.baseURL, "apiKey": route.apiKey,
            ]), for: route)
        let data = try await fetch(req, route: route, limit: 3 * 1024 * 1024)
        return try Native.provider(["op": "parse", "provider": route.provider, "data": Native.object(data)])
            .objects("results")
    }
    static func catalog(_ s: Service, prefs: Preferences) async throws -> [Plugin] {
        let route = try prefs.route(s)
        guard let url = URL(string: route.baseURL), url.scheme == "https" || route.apiKey.isEmpty else {
            throw VeyFault.config
        }
        let request = try auth(url, route: route)
        let data = try await fetch(request, route: route, limit: 512 * 1024)
        return try decodeCatalog(data, source: s.id)
    }
    static func decodeCatalog(_ data: Data, source: String) throws -> [Plugin] {
        func label(_ value: String, _ limit: Int) -> Bool {
            !value.isEmpty && value.unicodeScalars.count <= limit
                && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
                && !value.unicodeScalars.contains {
                    $0.properties.generalCategory == .format || $0.properties.generalCategory == .control
                }
        }
        let o = try Native.object(data)
        guard data.count <= 512 * 1024, Set(o.keys) == ["schema", "plugins"], o.integer("schema") == 1,
            let list = o["plugins"] as? [Object], (1...128).contains(list.count)
        else { throw VeyFault.malformed }
        var seen = Set<String>()
        return try list.map { record in
            guard Set(record.keys) == ["id", "name", "version", "kind", "adapter", "description"] else {
                throw VeyFault.malformed
            }
            var plugin = try Encode.read(Plugin.self, record)
            guard seen.insert(plugin.id).inserted,
                plugin.id.range(of: "^[a-z0-9][a-z0-9.-]{0,63}$", options: .regularExpression) != nil,
                !plugin.id.contains(".."), !plugin.id.contains("--"), !plugin.id.hasSuffix("-"),
                !plugin.id.hasSuffix("."),
                label(plugin.name, 80), Set(plugin.description.keys) == ["en", "zh", "ja"],
                plugin.description.values.allSatisfy({ label($0, 240) }),
                plugin.kind == "model-provider", (ServiceKind.chat.adapters + ["sub2api"]).contains(plugin.adapter),
                plugin.version.range(
                    of: #"^(0|[1-9][0-9]{0,8})(\.(0|[1-9][0-9]{0,8})){2}$"#, options: .regularExpression) != nil
            else { throw VeyFault.malformed }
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
    init(_ route: ServiceRoute) { self.route = route }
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
        let (data, response) = try await Wire.data(req, route: route, limit: 2 * 1024 * 1024)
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
    func list() async throws -> [Object] {
        if !tools.isEmpty { return tools }
        do {
            _ = try await post("server/discover")
        } catch {
            if let e = error as? NetworkFault {
                guard case .http(let code) = e, [400, 404, 405, 406, 415, 422].contains(code) else { throw e }
            } else if !(error is VeyFault) {
                throw error
            }
            version = "2025-11-25"
            let result = try await post("initialize").object("result")
            let actual = result.string("protocolVersion")
            guard ["2025-03-26", "2025-06-18", "2025-11-25"].contains(actual),
                result.object("capabilities")["tools"] != nil
            else { throw VeyFault.malformed }
            version = actual
            _ = try await post("notifications/initialized")
        }
        var cursor = "", visited = Set<String>(), found = [Object]()
        for _ in 0..<10 {
            let part = try await post("tools/list", params: cursor.isEmpty ? [:] : ["cursor": cursor])
            for var item in part.objects("tools") {
                item["source"] = route.id
                found.append(item)
                if found.count >= 256 { break }
            }
            cursor = part.string("nextCursor")
            if cursor.isEmpty || !visited.insert(cursor).inserted || found.count >= 256 { break }
        }
        tools = found
        return tools
    }
    func call(name: String, args: Object) async throws -> String {
        guard let tool = tools.first(where: { $0.string("name") == name }) else { throw VeyFault.toolDenied }
        let result = try await post(
            "tools/call", params: ["name": name, "arguments": args], schema: tool.object("inputSchema"))
        let text = result.string("text")
        if text.isEmpty, let structured = result["structuredContent"] as? Object {
            return String(try Native.json(structured).prefix(12000))
        }
        return (result.flag("isError") ? "Tool error. " : "") + String(text.prefix(12000))
    }
}
