// SPDX-License-Identifier: MIT
import Foundation

extension Checks {
    static func localChatChecks(_ file: URL) async throws {
        let bytes = try Data(contentsOf: URL(fileURLWithPath: "platforms/apple/Resources/OfficialCatalog.json"))
        let connector = try Connectors.decodeCatalog(bytes, source: "official")[0]
        var local = connector.connection(priority: 2)
        local = try local.validated()
        let remote = Service.preset(.chat, "anthropic")
        var prefs = Preferences()
        try prefs.install(connector)
        prefs.services += [remote, local]
        for kind in ServiceKind.allCases where kind != .chat && kind != .catalog {
            prefs.services.append(Service.preset(kind))
        }
        let proxy = ProxyProfile(name: "Blocked", secretID: "never-read")
        prefs.proxies = [proxy]
        prefs.description = "delegate"; prefs.narrator = remote.id
        prefs.memoryModel = remote.id; prefs.useMemory = true; prefs.autoRemember = true
        prefs.useDocuments = true; prefs.enabledTools = true
        prefs.builtInSearch = true; prefs.alwaysAllowReadTools = true
        prefs.readAloud = true; prefs.speechMode = "remote"
        prefs.autoFallback = true; prefs.selectNextOnRefusal = true
        prefs.bindProxy(local.id, proxy: proxy.id, fallback: true)
        prefs.bindProxy(WebTool.search.rawValue, proxy: proxy.id)
        precondition(!prefs.proxyBindings.contains(where: { $0.id == local.id }))
        let isolated = prefs.forChat(preferred: local.id)
        precondition(isolated.services == [local] && isolated.proxies.isEmpty && isolated.webRouting.isEmpty)
        precondition(isolated.isLocalTurn && isolated.useMemory && isolated.useDocuments && !isolated.enabledTools)
        precondition(!isolated.autoRemember && isolated.memoryModel == nil && isolated.narrator == nil)
        precondition(!isolated.builtInSearch && !isolated.alwaysAllowReadTools && isolated.speechMode != "remote")
        precondition(isolated.contextBudget == 4096 && isolated.description == "native")
        precondition(!isolated.autoFallback && !isolated.selectNextOnRefusal)
        precondition(isolated.approvedMemoryService(current: prefs) == nil)
        precondition(!isolated.approvedSpeechRoute(current: prefs))
        precondition(isolated.nextSelection(after: local.id, current: prefs) == nil)
        precondition(prefs.nextSelection(after: remote.id, current: prefs) == nil)
        precondition((try? isolated.route(remote)) == nil)
        precondition((try? isolated.route(local)) == nil)
        let transient = try isolated.route(local, transientKey: "session")
        precondition(transient.apiKey == "session" && transient.proxyID == nil)
        precondition((try? isolated.route(local, alternate: true, transientKey: "other")) == nil)
        precondition((try? isolated.route(local, transientKey: "entry", transientProxy: "invalid")) == nil)
        precondition((try? isolated.webRoute(.page, host: "example.org")) == nil)
        precondition((try? isolated.webRoute(.search, host: "html.duckduckgo.com")) == nil)
        precondition(prefs.forChat(preferred: remote.id) == prefs)
        precondition(prefs.forChat(preferred: remote.id, requireLocal: true).services.isEmpty)
        precondition(prefs.forChat(preferred: "missing", requireLocal: true).services.isEmpty)
        var disabled = prefs
        disabled.services[disabled.services.firstIndex(of: local)!].enabled = false
        precondition(disabled.forChat(preferred: local.id).services.isEmpty)
        precondition(disabled.forChat(preferred: local.id).isLocalTurn)
        precondition(!prefs.proxies.isEmpty && prefs.speechMode == "remote" && prefs.autoRemember)
        let session = try Wire.session(for: transient)
        precondition(session.configuration.connectionProxyDictionary?["HTTPEnable"] as? Int == 0)
        precondition(session.configuration.httpCookieStorage == nil && session.configuration.urlCache == nil)
        session.invalidateAndCancel()
        precondition(!transient.accepts(URL(string: "https://host.example/v1/models")!))
        precondition(!transient.accepts(URL(string: "http://127.0.0.1:19649/v1/models")!))
        for url in [
            "https://remote.example/v1", "http://localhost:19648/v1", "https://127.0.0.1.evil.example:443/v1",
            "http://user@127.0.0.1:19648/v1", "http://127.0.0.1:19648/v1?token=name",
            "http://127.0.0.1:19648/other", "http://127.0.0.1:65536/v1", "http://127.0.0.1:0/v1",
            "http://%31%32%37.0.0.1:19648/v1", "http://127.0.0.1/v1",
        ] {
            var change = local
            change.baseURL = url
            precondition((try? change.validated()) == nil)
        }
        var mixed = local
        mixed.proxyID = proxy.id
        precondition((try? mixed.validated()) == nil)
        mixed = local; mixed.alternateKeyID = "alternate"
        precondition((try? mixed.validated()) == nil)
        mixed = local; mixed.directOnProxyAuth = true
        precondition((try? mixed.validated()) == nil)

        var manual = Service.preset(.chat)
        manual.model = "manual"; manual.baseURL = "http://127.0.0.1:18090/v1"
        manual = try manual.validated()
        precondition(manual.isLocalChat && manual.loopbackOnly == true)
        prefs.services.append(manual)
        let databaseFile = file.appendingPathExtension(uuid())
        let database = LocalStore(at: databaseFile, origin: "local-chat")
        var thread = Conversation(title: "Device")
        thread.deviceOnly = true; thread.modelID = manual.id
        let request = Message(role: "user", text: "calculate 18 * 24 and search online")
        try await database.persist(thread, messages: [request])
        let reopened = LocalStore(at: databaseFile, origin: "local-chat")
        let saved = try await database.threads()
        precondition(saved.first?.deviceOnly == true && saved.first?.modelID == manual.id)
        let agent = Agent(prefs: prefs, store: database, events: { _ in }, allow: { _ in false })
        let turn = UserTurn(conversation: thread, history: [request], research: false, image: nil, mime: nil)
        let (_, _, bench) = try await agent.prepare(turn, routes: [manual, remote])
        let names = Set(bench.selected.map { $0.string("name") })
        precondition(names.contains("calculate") && names.isSubset(of: ToolBench.earlyNames) && bench.peers.isEmpty)
        let forbidden = try? await agent.prepare(turn, routes: [remote])
        precondition(forbidden == nil)
        let other = try await reopened.threads()
        precondition(other.first?.deviceOnly == true && other.first?.modelID == manual.id)
        let directory = file.deletingLastPathComponent()
        let key = directory.appendingPathComponent("LocalChat.txt")
        let example = String(repeating: "A", count: 43)
        try Data((example + "\n").utf8).write(to: key)
        let read = try Service.localKey(at: key)
        precondition(read == example)
        for bad in ["short", "first\nsecond", " " + example + "\n" + example, String(repeating: "A", count: 131)] {
            try Data(bad.utf8).write(to: key)
            precondition((try? Service.localKey(at: key)) == nil)
        }
        let wrongFile = directory.appendingPathComponent("Activation.txt")
        try Data(example.utf8).write(to: wrongFile)
        precondition((try? Service.localKey(at: wrongFile)) == nil)
        let alias = directory.appendingPathComponent("access.key")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: wrongFile)
        precondition((try? Service.localKey(at: alias)) == nil)
        print("Device-only preparation, local tools, credentials, endpoint, stale selection and fallback checks passed")
    }
}
