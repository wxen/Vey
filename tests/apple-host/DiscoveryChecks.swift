// SPDX-License-Identifier: MIT
import Foundation

private actor CatalogFixture {
    let changed: Bool
    let secondTTL: Int
    private(set) var calls = [String]()
    private(set) var concurrent = 0
    private(set) var peak = 0
    private(set) var timedOut = false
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
        if route.id == "slow" {
            do { try await Task.sleep(for: .seconds(60)) }
            catch is CancellationError {
                timedOut = true
                throw CancellationError()
            }
        }
        if route.id.hasPrefix("concurrent-") {
            // Hold the first arrivals until all slots are occupied. Do not
            // turn each of 27 replies into a test of the host timer quantum.
            while peak < 3 { try await Task.sleep(for: .milliseconds(5)) }
        }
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
            switch route.id {
            case "repeat-cursor":
                page["nextCursor"] = "more"
            case "unfinished":
                let index = calls.count
                page["nextCursor"] = String(index)
                page["tools"] = [["name": "method-\(index)", "inputSchema": ["type":"object"]]]
            case "ambiguous":
                page["tools"] = [["name":"same", "inputSchema":["type":"object"]]]
            case "too-many":
                page["tools"] = (0...256).map { ["name":"item-\($0)", "inputSchema":["type":"object"]] as Object }
                page["nextCursor"] = nil
            case "byte-overflow":
                if second {
                    page["tools"] = [["name":"huge", "description": String(repeating:"b", count:390*1024),
                                     "inputSchema":["type":"object"]] as Object]
                }
            default: break
            }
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
        try await argumentChecks()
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
        var muted = settings
        muted.setChatTool("mcp", enabled: false)
        precondition(muted.toolServers(for: "Check the calendar").isEmpty)
        muted.setChatTool("mcp", enabled: true)
        muted.enabledTools = false
        precondition(muted.toolServers(for: "Check the calendar").isEmpty)
        muted.enabledTools = true
        muted.services[0].enabled = false
        precondition(muted.toolServers(for: "Check the calendar").isEmpty)
        muted.services[0].enabled = true
        muted.services[0].discoveryTerms = nil
        precondition(muted.toolServers(for: "Unrelated").count == 1)
        var scoped = service
        scoped.excludedMethods = " first\n second \r\nfirst\n"
        precondition(scoped.excludedMethodNames == ["first", "second"])
        precondition((try? scoped.validated()) != nil)
        let decoded = try JSONDecoder().decode(Service.self, from: JSONEncoder().encode(scoped))
        precondition(decoded == scoped)
        var invalid = service
        invalid.excludedMethods = String(repeating: "x", count: 513)
        precondition((try? invalid.validated()) == nil)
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
        let discovered = initial.objects("tools")
        precondition(ToolBench.additionalTools(discovered, from: scoped).isEmpty)
        scoped.excludedMethods = "First\nsecond"
        let permitted = ToolBench.additionalTools(discovered, from: scoped)
        precondition(permitted.map { $0.string("name") } == ["first"])
        let menu = try ToolDiscovery.selection("A short greeting", from: permitted)
        let bound = menu.object("bindings").values.compactMap { $0 as? Object }
        precondition(bound.count == 1 && bound[0].string("name") == "first"
                     && bound[0].string("source") == scoped.id)
        var another = scoped
        another.id = "another-server"
        precondition(ToolBench.additionalTools(discovered, from: another).isEmpty)
        scoped.enabled = false
        precondition(ToolBench.additionalTools(discovered, from: scoped).isEmpty)
        let reuse = MCPPeer(route, cache: cache, transport: { try await transport.reply($0, $1) })
        let other = try await reuse.definitions(key: active)
        let hits = await transport.count()
        precondition(other == first && hits == 3)
        // A stale catalog still needs an enabled service, an exact method and
        // a fresh per-call grant, even if a remote method sounds like a local tool.
        let db = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".discovery"), origin: "test")
        let remoteName = menu.objects("tools")[0].string("name")
        let proposal: Object = ["name": remoteName, "id": uuid(), "arguments": Object()]
        for choice in ["server", "method", "connectors", "global", "declined"] {
            var current = settings
            switch choice {
            case "server": current.services[0].enabled = false
            case "method": current.services[0].excludedMethods = "first"
            case "connectors": current.setChatTool("mcp", enabled: false)
            case "global": current.enabledTools = false
            default: break
            }
            var bench = ToolBench(prefs: current, store: db, memories: [], documents: [],
                events: { _ in }, allow: { decision in
                    precondition(choice == "declined" && decision.name == "first")
                    return false
                }, exchangeID: uuid())
            bench.peers[service.id] = reuse
            bench.selected = menu.objects("tools")
            bench.bindings = menu.object("bindings")
            precondition(bench.availableTools.isEmpty && !bench.canBegin(proposal))
            let denial = try await bench.run(proposal)
            precondition(denial.outcome == .declined)
        }
        let afterDenials = await transport.count()
        precondition(afterDenials == hits)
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
        for label in ["repeat-cursor","unfinished","ambiguous","too-many","byte-overflow"] {
            var invalid = service
            invalid.id = label
            let fixture = CatalogFixture()
            let key = ToolCatalogCache.Key(invalid, prefs: settings, thread: scope, privateMode: false)!
            let client = MCPPeer(try settings.route(invalid), cache: cache,
                                 transport: { try await fixture.reply($0,$1) })
            let rejected = try? await client.definitions(key: key)
            let cached = await cache.load(key)
            let forbidden = try? await client.call(name:"first", args:[:])
            precondition(rejected == nil && cached == nil && forbidden == nil, label)
        }
        var pool = settings
        pool.services = (0..<9).map { n in
            var s = service
            s.discoveryTerms = nil
            s.priority = n
            s.id = "server-" + String(n)
            return s
        }
        let matched = pool.toolServers(for:"Hi")
        precondition(matched.count == 9 && matched.last?.id == "server-8")
        let many = Array(repeating:service,count:129)
        do {
            _ = try await ToolDiscovery.discover(many,prefs:pool,thread:scope,privateMode:true) { _ in
                preconditionFailure("Oversized discovery performed I/O")
            }
            preconditionFailure("Unexpected partial discovery")
        } catch VeyFault.native("configured_limit") {}
        let batch = CatalogFixture()
        var endpoints = (0..<9).map { n in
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
            open: { endpoint in
                MCPPeer(try snapshot.route(endpoint), cache: cache, transport: { try await batch.reply($0, $1) })
            })
        let peak = await batch.peak
        let remaining = await batch.concurrent
        let cancelled = await batch.timedOut
        let total = await batch.count()
        let expected = Set((0..<9).map { "concurrent-" + String($0) })
        precondition(peak == 3 && remaining == 0 && cancelled)
        precondition(Set(results.keys) == expected && total == 28,
                     "Completed \(results.count) catalogs after \(total) fixture calls")
        for id in expected {
            let tools = try Native.object(results[id]!.data).objects("tools")
            precondition(tools.map { $0.string("name") } == ["first", "second"])
            precondition(tools.allSatisfy { $0.string("source") == id })
        }
        print("MCP keyword matching, scoped cache, freshness, invalidation, bounded fanout and timeout passed")
    }
}
