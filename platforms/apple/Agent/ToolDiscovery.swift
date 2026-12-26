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

    // A request to edit the next supplied text may exclude earlier notes.
    // Accept only an adjacent, complete user/assistant exchange. Never use
    // the assistant's text, an attachment or a tool result as an instruction.
    static func previous(in rows: ArraySlice<Message>) -> String? {
        guard let reply = rows.last, reply.role == "assistant", reply.complete,
              !reply.text.isEmpty, reply.contentType == nil, reply.filename == nil, reply.reference == nil,
              reply.attachmentExcerpt == nil, reply.imageLocal == nil, reply.importedHistory != true,
              let prior = rows.dropLast().last, prior.role == "user", prior.complete,
              prior.attachmentExcerpt == nil, prior.filename == nil, prior.contentType == nil,
              prior.imageLocal == nil, prior.reference == nil, prior.importedHistory != true,
              !prior.text.isEmpty, prior.text.utf8.count <= 4096 else { return nil }
        return prior.text
    }

    init(_ typed: String, previous: String? = nil) {
        question = typed
        let hints = (try? ToolDiscovery.selection(typed, from: [], previous: previous).object("hints")) ?? [:]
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
        // A feature switch narrows the turn without changing saved library preferences.
        let blockedNotes = original.disabledChatTools?.contains("memory_search") == true
        if noRecord || blockedNotes { settings.autoRemember = false }
        if noMemory || blockedNotes {
            settings.useMemory = false
            settings.retrieveEarlier = false
        }
        if original.disabledChatTools?.contains("document_find") == true { settings.useDocuments = false }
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

    // Parse restrictions before discovery and again on the complete catalog.
    // Positive intent is left to the model. No configured tool is silently deferred.
    static func selection(_ query: String, from entries: [Object], previous: String? = nil) throws -> Object {
        var input: Object = [
            "op": "select", "query": query, "tools": entries, "limit": 128,
            "configured": true, "dynamic": true,
        ]
        if let previous { input["prior_user"] = previous }
        return try Native.tools(input)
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
        guard servers.count <= 128 else { throw VeyFault.native("configured_limit") }
        enum Step: Sendable { case listed(ToolDiscovery?), timeout }
        return try await withThrowingTaskGroup(of: Step.self) { group in
            group.addTask {
                try await Task.sleep(for: deadline)
                return .timeout
            }
            defer { group.cancelAll() }
            var incoming = servers.makeIterator()
            // Keep the former eight full catalogs' total payload bound, while
            // allowing small services to share the same aggregate budget.
            var remainingBytes = 8 * 384 * 1024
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
                    if let result {
                        guard result.data.count <= remainingBytes else { throw VeyFault.native("configured_limit") }
                        remainingBytes -= result.data.count
                        results[result.id] = result
                    }
                }
            }
        }
    }
}
