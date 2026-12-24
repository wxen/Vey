// SPDX-License-Identifier: MIT
import Foundation

private actor CatalogFixture {
    let changed: Bool
    let secondTTL: Int
    private(set) var calls = [String]()
    private(set) var concurrent = 0
    private(set) var peak = 0
    init(changed: Bool = false, secondTTL: Int = 120_000) {
        self.changed = changed
        self.secondTTL = secondTTL
    }
    func reply(_ request: URLRequest, _ route: ServiceRoute) async throws -> (Data, HTTPURLResponse) {
        guard let body = request.httpBody, let target = request.url else { throw VeyFault.malformed }
        let rpc = try Native.object(body)
        let method = rpc.string("method")
        calls.append(method)
        concurrent += 1
        peak = max(peak, concurrent)
        defer { concurrent -= 1 }
        if route.id == "slow" { try await Task.sleep(for: .seconds(60)) }
        if route.id.hasPrefix("concurrent-") { try await Task.sleep(for: .milliseconds(12)) }
        let result: Object
        switch method {
        case "server/discover":
            result = ["capabilities": ["tools": ["listChanged": changed]]]
        case "tools/list":
            let second = rpc.object("params").string("cursor") == "more"
            let tool: Object = ["name": second ? "second" : "first", "inputSchema": ["type": "object"]]
            var page: Object = [
                "tools": [tool], "resultType": "complete", "cacheScope": "private",
                "ttlMs": second ? secondTTL : 240_000,
            ]
            if !second { page["nextCursor"] = "more" }
            result = page
        case "tools/call":
            if rpc.object("params").string("name") == "second" { throw NetworkFault.http(404) }
            result = ["content": [["type": "text", "text": "usable"]]]
        default: throw VeyFault.malformed
        }
        let packet: Object = ["jsonrpc": "2.0", "id": rpc.integer("id"), "result": result]
        let response = HTTPURLResponse(url: target, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (try JSONSerialization.data(withJSONObject: packet), response)
    }
    func count() -> Int { calls.count }
}

extension Checks {
    static func discoveryChecks() async throws {
        var service = Service(
            id: "mcp-ex", name: "Local fixture", kind: .mcp, provider: "mcp",
            baseURL: "https://tools.example/mcp")
        service.discoveryTerms = "calendar, 日程、旅行"
        var settings = Preferences()
        settings.services = [service]
        precondition(settings.toolServers(for: "Check the CALENDAR").count == 1)
        precondition(settings.toolServers(for: "添加日程").count == 1)
        precondition(settings.toolServers(for: "旅行先を選ぶ").count == 1)
        precondition(settings.toolServers(for: "Write a short letter").isEmpty)
        let scope = "conversation-a"
        let active = ToolCatalogCache.Key(service, prefs: settings, thread: scope, privateMode: false)!
        precondition(ToolCatalogCache.Key(service, prefs: settings, thread: scope, privateMode: true) == nil)
        precondition(ToolCatalogCache.Key(service, prefs: settings, thread: "b", privateMode: false) != active)
        var rotated = service
        rotated.keyID = "replacement"
        precondition(ToolCatalogCache.Key(rotated, prefs: settings, thread: scope, privateMode: false) != active)
        var proxied = service
        proxied.proxyID = "p"
        settings.proxies = [ProxyProfile(id: "p", name: "Test", secretID: "v1")]
        let before = ToolCatalogCache.Key(proxied, prefs: settings, thread: scope, privateMode: false)
        settings.proxies[0].secretID = "v2"
        precondition(ToolCatalogCache.Key(proxied, prefs: settings, thread: scope, privateMode: false) != before)
        let cache = ToolCatalogCache()
        let now = ContinuousClock.now
        await cache.store(Data([0]), for: active, until: now.advanced(by: .seconds(600)), now: now)
        let fresh = await cache.load(active, now: now.advanced(by: .seconds(299)))
        let expired = await cache.load(active, now: now.advanced(by: .seconds(300)))
        precondition(fresh == Data([0]) && expired == nil)
        await cache.store(
            Data(repeating: 0, count: 384 * 1024 + 1), for: active, until: now.advanced(by: .seconds(5)), now: now)
        let oversize = await cache.load(active, now: now)
        precondition(oversize == nil)

        let route = try settings.route(service)
        let transport = CatalogFixture()
        let peer = MCPPeer(route, cache: cache, transport: { try await transport.reply($0, $1) })
        let first = try await peer.definitions(key: active)
        let initial = try Native.object(first)
        precondition(initial.objects("tools").map { $0.string("name") } == ["first", "second"])
        precondition(!String(decoding: first, as: UTF8.self).contains("ttlMs"))
        let reuse = MCPPeer(route, cache: cache, transport: { try await transport.reply($0, $1) })
        let other = try await reuse.definitions(key: active)
        let hits = await transport.count()
        precondition(other == first && hits == 3)
        let done = try await reuse.call(name: "first", args: [:])
        precondition(done.text == "usable" && !done.failed)
        let failure = try? await reuse.call(name: "second", args: [:])
        let invalidated = await cache.load(active)
        let after = await transport.count()
        precondition(failure == nil && invalidated == nil && after == 5)

        for source in [CatalogFixture(changed: true), CatalogFixture(secondTTL: 0)] {
            let uncached = MCPPeer(route, cache: cache, transport: { try await source.reply($0, $1) })
            _ = try await uncached.definitions(key: active)
            let stored = await cache.load(active)
            precondition(stored == nil)
        }
        let batch = CatalogFixture()
        var endpoints = (0..<6).map { n in
            var endpoint = service
            endpoint.id = "concurrent-\(n)"
            return endpoint
        }
        var slow = service
        slow.id = "slow"
        endpoints.insert(slow, at: 0)
        let snapshot = settings
        let results = try await ToolDiscovery.discover(
            endpoints, prefs: snapshot, thread: scope, privateMode: true,
            deadline: .milliseconds(700),
            open: { endpoint in
                MCPPeer(try snapshot.route(endpoint), cache: cache, transport: { try await batch.reply($0, $1) })
            })
        let peak = await batch.peak
        let remaining = await batch.concurrent
        precondition(peak == 3 && remaining == 0)
        precondition(results.count == 6 && results["slow"] == nil)
        print("MCP keyword matching, scoped cache, freshness, invalidation, bounded fanout and timeout passed")
    }
}
