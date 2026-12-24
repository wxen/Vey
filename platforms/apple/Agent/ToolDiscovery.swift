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

/// Discover at most three servers simultaneously. Slow optional connections
/// cannot indefinitely hold the main request. Results stay in preference order.
struct ToolDiscovery: Sendable {
    let id: String
    let peer: MCPPeer
    let data: Data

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
