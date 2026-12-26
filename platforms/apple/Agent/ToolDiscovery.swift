// SPDX-License-Identifier: MIT
import Foundation

/// Cache only validated definitions for one authorized, stateless tools/list traversal.
/// The endpoint, thread and credential revisions are opaque discriminators. No credential
/// values, server-session handles, prompts, arguments or tool responses are retained.
actor ToolCatalogCache {
    static let shared = ToolCatalogCache()
    struct Key: Hashable, Sendable {
        let thread: String
        let service: String
        let base: String
        let keyRevision: String?
        let proxy: String?
        let proxyRevision: String?
        let fallback: Bool
        init?(_ item: Service, prefs: Preferences, thread: String, privateMode: Bool) {
            guard !privateMode, !thread.isEmpty, item.kind == .mcp, item.enabled else { return nil }
            self.thread = thread
            service = item.id
            base = item.baseURL
            keyRevision = item.keyID
            proxy = item.proxyID
            proxyRevision = prefs.proxies.first { $0.id == item.proxyID }?.secretID
            fallback = item.directOnProxyAuth
        }
    }
    private struct Entry {
        let value: Data
        let expires: ContinuousClock.Instant
    }
    private var items: [Key: Entry] = [:]
    private let maxBytes: Int
    init(maxBytes: Int = 2 * 1024 * 1024) { self.maxBytes = maxBytes }
    func load(_ key: Key, now: ContinuousClock.Instant = .now) -> Data? {
        guard let entry = items[key] else { return nil }
        guard now < entry.expires else { items[key] = nil; return nil }
        return entry.value
    }
    func store(_ data: Data, for key: Key, until: ContinuousClock.Instant, now: ContinuousClock.Instant = .now) {
        items[key] = nil
        guard until > now, !data.isEmpty, data.count <= min(maxBytes, 384 * 1024) else { return }
        items = items.filter { $0.value.expires > now }
        var used = items.values.reduce(0) { $0 + $1.value.count }
        while items.count >= 24 || used + data.count > maxBytes {
            guard let next = items.min(by: { $0.value.expires < $1.value.expires }) else { break }
            used -= next.value.value.count
            items[next.key] = nil
        }
        items[key] = Entry(value: data, expires: min(until, now.advanced(by: .seconds(300))))
    }
    func invalidate(_ service: String) { items = items.filter { $0.key.service != service } }
    func reset() { items.removeAll() }
}

/// A narrowing value for one typed message. Never persist this copy of
/// Preferences. A write opt-out does not erase or suppress the visible thread.
struct TurnContextPolicy: Sendable {
    let question: String
    let valid: Bool
    let permitsTools: Bool
    let permitsNetwork: Bool
    let permitsWeb: Bool
    let noMemory: Bool
    let noRecord: Bool
    let currentOnly: Bool

    init(_ typed: String) {
        question = typed
        let hints = (try? ToolDiscovery.selection(typed, from: []).object("hints")) ?? [:]
        valid = ["current_only", "no_memory", "no_record", "no_tools", "offline", "no_web"]
            .allSatisfy { hints[$0] is Bool }
        permitsTools = valid && !hints.flag("no_tools")
        permitsNetwork = valid && ToolDiscovery.permitsNetwork(hints)
        permitsWeb = valid && ToolDiscovery.permitsWeb(hints)
        currentOnly = !valid || hints.flag("current_only")
        noMemory = currentOnly || hints.flag("no_memory")
        noRecord = noMemory || hints.flag("no_record")
    }

    func applying(to original: Preferences) -> Preferences {
        var settings = original
        if noRecord { settings.autoRemember = false }
        if noMemory {
            settings.useMemory = false
            settings.retrieveEarlier = false
        }
        if currentOnly {
            settings.useDocuments = false
            settings.customPrompt = ""
            settings.skills = []
            settings.builtInSearch = false
            settings.narrator = nil
            settings.readAloud = false
            settings.autoFallback = false
            settings.routeLonger = false
            settings.selectNextOnRefusal = false
            if settings.description == "delegate" { settings.description = "native" }
            for use in WebUse.allCases { settings.choose(.disabled, for: use) }
        }
        return settings
    }
}

/// Discover at most three servers simultaneously. Slow optional connections
/// cannot indefinitely hold the main request. Results stay in preference order.
struct ToolDiscovery: Sendable {
    let id: String
    let peer: MCPPeer
    let data: Data

    // The same local intent check is used before contacting MCP servers
    // and when selecting the final, bounded set of callable schemas.
    static func selection(_ query: String, from entries: [Object]) throws -> Object {
        try Native.tools([
            "op": "select", "query": query, "tools": entries, "limit": 10,
            "builtin_intents": true, "dynamic": true,
        ])
    }

    static func permitsNetwork(_ hints: Object) -> Bool {
        !hints.flag("no_tools") && !hints.flag("offline")
    }

    static func permitsWeb(_ hints: Object) -> Bool {
        permitsNetwork(hints) && !hints.flag("no_web")
    }

    static func discover(
        _ servers: [Service], prefs: Preferences, thread: String, privateMode: Bool,
        deadline: Duration = .seconds(8),
        open: @escaping @Sendable (Service) async throws -> MCPPeer
    ) async throws -> [String: ToolDiscovery] {
        guard !servers.isEmpty else { return [:] }
        enum Step: Sendable { case listed(ToolDiscovery?), timeout }
        return try await withThrowingTaskGroup(of: Step.self) { group in
            group.addTask {
                try await Task.sleep(for: deadline)
                return .timeout
            }
            defer { group.cancelAll() }
            var incoming = servers.makeIterator()
            var active = 0, results = [String: ToolDiscovery]()
            while true {
                while active < 3, let service = incoming.next() {
                    active += 1
                    group.addTask {
                        do {
                            try Task.checkCancellation()
                            let peer = try await open(service)
                            let key = ToolCatalogCache.Key(
                                service, prefs: prefs, thread: thread, privateMode: privateMode)
                            let data = try await peer.definitions(key: key)
                            return .listed(ToolDiscovery(id: service.id, peer: peer, data: data))
                        } catch {
                            return .listed(nil)
                        }
                    }
                }
                try Task.checkCancellation()
                if active == 0 { return results }
                guard let next = try await group.next() else { return results }
                switch next {
                case .timeout: return results
                case .listed(let result):
                    active -= 1
                    if let result { results[result.id] = result }
                }
            }
        }
    }
}
