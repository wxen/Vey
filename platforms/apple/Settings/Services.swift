import Foundation

enum ServiceKind: String, CaseIterable, Codable, Sendable {
    case chat, image, video, duplex, transcription, speech, search, mcp, catalog, im
    var title: String {
        switch self {
        case .chat: "Chat"
        case .image: "Image generation"
        case .video: "Video generation"
        case .duplex: "Live voice"
        case .transcription: "Transcription"
        case .speech: "Text to speech"
        case .search: "Web search"
        case .mcp: "MCP servers"
        case .catalog: "Plugin repositories"
        case .im: "Messaging"
        }
    }
    var symbol: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .image: "photo"
        case .video: "video"
        case .duplex: "waveform"
        case .transcription: "mic"
        case .speech: "speaker.wave.2"
        case .search: "globe"
        case .mcp: "point.3.connected.trianglepath.dotted"
        case .catalog: "shippingbox"
        case .im: "paperplane"
        }
    }
    var adapters: [String] {
        switch self {
        case .chat: ["openai", "openai-responses", "anthropic", "google", "deepseek"]
        case .image: ["openai-image"]
        case .video: ["google-video"]
        case .duplex: ["google-live", "openai-live"]
        case .transcription: ["deepgram"]
        case .speech: ["elevenlabs"]
        case .search: ["exa"]
        case .mcp: ["mcp"]
        case .catalog: ["catalog"]
        case .im: ["telegram", "slack", "matrix"]
        }
    }
}
struct Service: Identifiable, Codable, Equatable, Sendable {
    var id = uuid()
    var name = ""
    var kind = ServiceKind.chat
    var provider = "openai"
    var baseURL = ""
    var model = ""
    var voice = ""
    var proxyID: String?
    var directOnProxyAuth = false
    var enabled = true
    var priority = 0
    var concurrency = 8
    var timeout = 120
    var stream = true
    var keyID: String?
    var alternateKeyID: String?
    var pluginID: String?
    /// Stays set when the operator edits a previously saved local connection.
    var loopbackOnly: Bool?
    var extra = ""
    var useTools = true
    var discoveryTerms: String?
    var title: String { name.isEmpty ? (model.isEmpty ? provider : model) : name }
    static let localRoot = "http://127.0.0.1:19648/v1"
    var isOfficialCatalog: Bool {
        kind == .catalog && Self.official.contains { $0.id == id && $0.baseURL == baseURL }
    }
    var isLocalConnector: Bool { kind == .chat && pluginID == "official:local-text" }
    var targetsLoopback: Bool {
        guard let host = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host else {
            return false
        }
        return ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host.lowercased())
    }
    var isLocalChat: Bool { kind == .chat && (targetsLoopback || loopbackOnly == true || isLocalConnector) }
    /// A stored secret belongs to a single endpoint, adapter and connector.
    func sharesCredentialScope(with old: Self) -> Bool {
        id == old.id && kind == old.kind && baseURL == old.baseURL && provider == old.provider
            && pluginID == old.pluginID
    }
    var requiresModel: Bool { ![.catalog, .im, .mcp, .search].contains(kind) }
    static func preset(_ kind: ServiceKind, _ provider: String? = nil) -> Service {
        let p = provider ?? kind.adapters[0]
        var s = Service(kind: kind, provider: p)
        switch p {
        case "openai-responses":
            s.name = "OpenAI"; s.baseURL = "https://api.openai.com/v1"; s.model = "gpt-6.3-astra"
        case "openai": s.name = ""; s.baseURL = "https://api.openai.com/v1"; s.model = ""
        case "anthropic":
            s.name = "Anthropic"; s.baseURL = "https://api.anthropic.com/v1"; s.model = "claude-opus-5-6"
        case "google": s.name = "Gemini"; s.baseURL = "https://generativelanguage.googleapis.com/v1beta"
        case "deepseek": s.name = "DeepSeek"; s.baseURL = "https://api.deepseek.com"; s.model = "deepseek-flash"
        case "openai-image":
            s.name = "GPT Image"; s.model = "gpt-image-2.6-sunburst"; s.baseURL = "https://api.openai.com/v1"
        case "google-video":
            s.name = "Gemini Omni"; s.model = "gemini-omni-1.2-flash";
            s.baseURL = "https://generativelanguage.googleapis.com/v1beta"
        case "google-live":
            s.name = "Gemini Live"; s.model = "gemini-live-duplex-1";
            s.baseURL = "https://generativelanguage.googleapis.com/v1beta"
        case "openai-live": s.name = "GPT Live"; s.model = "gpt-live-1.2"; s.baseURL = "https://api.openai.com/v1"
        case "deepgram": s.name = "Deepgram"; s.model = "nova-3"; s.baseURL = "https://api.deepgram.com"
        case "elevenlabs": s.name = "ElevenLabs"; s.model = "eleven_v4"; s.baseURL = "https://api.elevenlabs.io/v1"
        case "exa": s.name = "Exa"; s.model = "auto"; s.baseURL = "https://api.exa.ai"
        case "telegram": s.name = "Telegram"; s.baseURL = "https://api.telegram.org"
        case "slack": s.name = "Slack"; s.baseURL = "https://slack.com/api"
        case "matrix": s.name = "Matrix"
        default: break
        }
        return s
    }
    func validated() throws -> Self {
        var s = self
        for path in [\Self.name, \Self.baseURL, \Self.model, \Self.voice] {
            s[keyPath: path] = s[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while s.baseURL.last == "/" { s.baseURL.removeLast() }
        guard kind.adapters.contains(provider), let url = URL(string: s.baseURL), Wire.accepts(url),
            url.query == nil, !s.baseURL.contains("\\"), s.baseURL.utf8.count <= 2048,
            s.title.count <= 120, !s.requiresModel || !s.model.isEmpty,
            s.model.utf8.count <= 256, s.extra.utf8.count <= 4096,
            (1...64).contains(concurrency), (5...1800).contains(timeout)
        else { throw VeyFault.config }
        guard (1...65535).contains(url.port ?? 443) else { throw VeyFault.config }
        if s.kind == .catalog {
            guard url.scheme == "https", !s.targetsLoopback, s.id != "official" else { throw VeyFault.config }
        }
        if s.isLocalChat {
            guard s.targetsLoopback, s.proxyID == nil, !s.directOnProxyAuth, s.alternateKeyID == nil,
                let components = URLComponents(string: s.baseURL), let host = components.percentEncodedHost,
                ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host.lowercased())
            else { throw VeyFault.config }
            if s.isLocalConnector {
                guard s.provider == "openai", components.host == "127.0.0.1",
                    let port = components.port, components.percentEncodedPath == "/v1",
                    s.baseURL == "\(components.scheme ?? "")://127.0.0.1:\(port)/v1"
                else { throw VeyFault.config }
            }
            s.loopbackOnly = true
        }
        if s.kind == .mcp {
            guard (s.discoveryTerms?.utf8.count ?? 0) <= 1024, s.triggers.count <= 32 else {
                throw VeyFault.config
            }
        } else {
            s.discoveryTerms = nil
        }
        if !s.extra.isEmpty {
            let fields = try Native.object(Data(s.extra.utf8))
            guard
                Set(fields.keys).isSubset(of: [
                    "temperature", "top_p", "max_completion_tokens", "max_tokens", "frequency_penalty",
                    "presence_penalty", "seed", "top_k", "parallel_tool_calls",
                ]) && fields.values.allSatisfy({ $0 is NSNumber })
            else { throw VeyFault.config }
        }
        return s
    }
    static let official = [
        Service(
            id: "catalog-github", name: "Vey · GitHub", kind: .catalog, provider: "catalog",
            baseURL: "https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json"),
        Service(
            id: "catalog-gitee", name: "Vey · Gitee", kind: .catalog, provider: "catalog",
            baseURL: "https://gitee.com/wxever/vey-plugins/raw/main/index.json", priority: 1),
    ]
}
struct ProxyProfile: Identifiable, Codable, Equatable, Sendable {
    var id = uuid()
    var name: String
    var secretID: String
    var concurrency = 12
    var rpm = 0
}
struct Plugin: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var version: String
    var kind: String
    var adapter: String
    var description: [String: String]
    var source: String?
    var localID: String { (source ?? "") + ":" + id }
}
struct CustomInstruction: Identifiable, Codable, Equatable, Sendable {
    var id = uuid()
    var name: String
    var text: String
    var enabled = true
}
struct Preferences: Codable, Equatable, Sendable {
    var services = Service.official
    var proxies = [ProxyProfile]()
    var webRouting = [String: WebRouting]()
    var selectedChat: String?
    var memoryModel: String?
    var narrator: String?
    var theme = ChatTheme()
    var language = "system"
    var depth = 0
    var description = "native"
    var incremental = false
    var autoFallback = false
    var selectNextOnRefusal = false
    var useMemory = false
    var useDocuments = false
    var autoRemember = false
    var singleTimeline = false
    var retrieveEarlier = true
    var longID: String?
    var enterToSend = true
    var speechMode = "quality"
    var voiceGesture = "tap"
    var voiceLanguage = "auto"
    var readAloud = false
    var customPrompt = ""
    var skills = [CustomInstruction]()
    var enabledTools = true
    var alwaysAllowReadTools = false
    var builtInSearch = true
    var installed = [Plugin]()
    var catalogCopies: [CatalogCopy]?
    /// Set only in a derived request snapshot, including when the pinned route is unavailable.
    private(set) var localTurnScope: Bool?
    var contextBudget = 24576
    var maxRounds = 8
    var effortNames: [String] { ["auto", "low", "medium", "high", "max"] }
    var effort: String { effortNames[max(0, min(depth, effortNames.count - 1))] }
    var diagnostics = false
    var showSuggestions = true
    var liveProgress = true
    var confirmEveryTime = false
    var approvals = [String]()
    var wallpaper: String?
    var wallpaperOpacity = 0.15
    var lastSessionID: String?
    var release = 1
    func ordered(_ kind: ServiceKind, preferred: String? = nil) -> [Service] {
        services.filter { $0.kind == kind && $0.enabled }.sorted {
            if $0.id == preferred { return $1.id != preferred }
            if $1.id == preferred { return false }
            return ($0.priority, $0.name, $0.id) < ($1.priority, $1.name, $1.id)
        }
    }
    /// A turn must never adopt a new background recipient after the user has reviewed it.
    private func unchangedRoute(_ service: Service, current: Self) -> Bool {
        guard current.services.contains(service), service.enabled else { return false }
        guard let proxy = service.proxyID else { return true }
        guard let original = proxies.first(where: { $0.id == proxy }) else { return false }
        return current.proxies.first(where: { $0.id == proxy }) == original
    }
    func approvedMemoryService(current: Self) -> Service? {
        guard useMemory, autoRemember, current.useMemory, current.autoRemember,
            let id = memoryModel, id == current.memoryModel,
            let service = ordered(.chat).first(where: { $0.id == id }), unchangedRoute(service, current: current)
        else { return nil }
        return service
    }
    func approvedSpeechRoute(current: Self) -> Bool {
        guard readAloud, current.readAloud, let service = ordered(.speech).first,
            current.ordered(.speech).first == service
        else { return false }
        return unchangedRoute(service, current: current)
    }
    /// Change only the selection for a future user-initiated message. Request
    /// replay remains stopped. Never wrap from the last model to the first.
    func nextSelection(after id: String, current: Self) -> Service? {
        guard !isLocalTurn, selectNextOnRefusal && current.selectNextOnRefusal else { return nil }
        let configured = ordered(.chat)
        guard configured == current.ordered(.chat),
            let position = configured.firstIndex(where: { $0.id == id }),
            position + 1 < configured.count
        else { return nil }
        guard !configured[position].isLocalChat,
            let next = configured.dropFirst(position + 1).first(where: { !$0.isLocalChat })
        else { return nil }
        return unchangedRoute(next, current: current) ? next : nil
    }
    func route(
        _ s: Service, alternate: Bool = false, transientKey: String? = nil, transientProxy: String? = nil
    ) throws -> ServiceRoute {
        guard s.enabled else { throw VeyFault.disabled }
        if isLocalTurn {
            guard s.isLocalChat, let pinned = services.first, s.sharesCredentialScope(with: pinned),
                s.keyID == pinned.keyID else { throw NetworkFault.originMismatch }
        }
        let s = try s.validated()
        try checkBinding(s)
        guard !(s.isLocalChat && alternate) else { throw VeyFault.config }
        let key = alternate ? s.alternateKeyID : s.keyID
        let token = try transientKey ?? key.map { try Vault.read($0) } ?? ""
        if s.isLocalConnector && token.isEmpty { throw NetworkFault.missingKey }
        let proxy = proxies.first(where: { $0.id == s.proxyID })
        if s.proxyID != nil && proxy == nil { throw NetworkFault.invalidProxy }
        if let transientProxy {
            guard !s.isLocalChat else { throw NetworkFault.invalidProxy }
            _ = try Wire.validateProxy(transientProxy)
        }
        let raw = try transientProxy ?? proxy.map { try Vault.read($0.secretID) }
        return ServiceRoute(
            id: s.id, provider: s.provider, model: s.model, baseURL: s.baseURL, apiKey: token, voice: s.voice,
            proxyID: transientProxy == nil ? s.proxyID : "unsaved-proxy",
            proxyURL: raw, directOnProxyAuth: s.directOnProxyAuth,
            concurrency: s.concurrency, proxyConcurrency: proxy?.concurrency ?? 8,
            requestsPerMinute: proxy?.rpm ?? 0, timeout: Double(s.timeout))
    }
    var instructions: String {
        ([customPrompt] + skills.filter(\.enabled).map(\.text)).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
    static func load() throws -> Self {
        let path = try Home.directory().appendingPathComponent("settings.json")
        guard FileManager.default.fileExists(atPath: path.path) else { return Preferences() }
        let saved = try Native.object(Data(contentsOf: path))
        var defaults = try Encode.object(Preferences())
        for (k, v) in saved { defaults[k] = v }
        return try Encode.read(Preferences.self, defaults)
    }
    func save() throws {
        let url = try Home.directory().appendingPathComponent("settings.json")
        try JSONEncoder().encode(self).write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Built-in HTTP operations have no provider key. They use separate transport
/// profiles so a page URL never inherits search, model or plugin credentials.
enum WebTool: String, CaseIterable, Sendable {
    case search = "built-in-search"
    case page = "public-pages"
    var label: String { self == .search ? "Built-in web search" : "Web page reader" }
}

struct WebRouting: Codable, Equatable, Sendable {
    var proxyID: String?
    var directOnProxyAuth = false
}

struct ProxyBinding: Identifiable, Sendable {
    let id: String
    let title: String
    let proxyID: String?
    let directOnProxyAuth: Bool
}

extension Preferences {
    var proxyBindings: [ProxyBinding] {
        let configured = services.filter { !$0.isLocalChat || $0.proxyID != nil }.map {
            ProxyBinding(id: $0.id, title: $0.title, proxyID: $0.proxyID, directOnProxyAuth: $0.directOnProxyAuth)
        }
        return configured
            + WebTool.allCases.map { tool in
                let route = webRouting[tool.rawValue] ?? WebRouting()
                return ProxyBinding(
                    id: tool.rawValue, title: tool.label, proxyID: route.proxyID,
                    directOnProxyAuth: route.directOnProxyAuth)
            }
    }

    mutating func bindProxy(_ id: String, proxy: String?, fallback: Bool = false) {
        guard proxy == nil || proxies.contains(where: { $0.id == proxy }) else { return }
        if WebTool(rawValue: id) != nil {
            webRouting[id] = WebRouting(proxyID: proxy, directOnProxyAuth: proxy != nil && fallback)
        } else if let index = services.firstIndex(where: { $0.id == id }) {
            guard proxy == nil || !services[index].isLocalChat else { return }
            services[index].proxyID = proxy
            services[index].directOnProxyAuth = proxy != nil && fallback
        }
    }

    func webRoute(_ tool: WebTool, host: String) throws -> ServiceRoute {
        guard !isLocalTurn, tool != .search || host == "html.duckduckgo.com" else { throw VeyFault.config }
        let binding = webRouting[tool.rawValue] ?? WebRouting()
        let profile = proxies.first { $0.id == binding.proxyID }
        if binding.proxyID != nil && profile == nil { throw NetworkFault.invalidProxy }
        let proxy = try profile.map { try Vault.read($0.secretID) }
        return ServiceRoute(
            id: tool.rawValue, provider: "page", model: "", baseURL: "https://" + host, apiKey: "", voice: "",
            proxyID: binding.proxyID, proxyURL: proxy,
            directOnProxyAuth: profile != nil && binding.directOnProxyAuth,
            concurrency: 2, proxyConcurrency: profile?.concurrency ?? 2,
            requestsPerMinute: profile?.rpm ?? 0, timeout: 20)
    }
}

extension Service {
    var triggers: [String] {
        (discoveryTerms ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

extension Preferences {
    func toolServers(for query: String) -> [Service] {
        let text = String(query.prefix(6000))
        return Array(
            ordered(.mcp).lazy.filter { server in
                let triggers = server.triggers
                return triggers.isEmpty || triggers.contains { text.localizedCaseInsensitiveContains($0) }
            }.prefix(8))
    }
}

/// A local turn gets a value copy with no network helpers. The original settings
/// and Keychain identifiers stay intact when the operator chooses another model.
extension Preferences {
    var isLocalTurn: Bool { localTurnScope == true }

    func forChat(preferred: String?, requireLocal: Bool = false) -> Self {
        let id = preferred ?? selectedChat
        let pinned = services.first { $0.kind == .chat && $0.id == id }
        let selected = pinned?.isLocalChat == true ? pinned : ordered(.chat, preferred: id).first
        guard requireLocal || selected?.isLocalChat == true else { return self }
        var copy = self
        copy.localTurnScope = true
        copy.services = []
        if let model = selected, model.enabled, model.isLocalChat, !requireLocal || id == nil || id == model.id {
            copy.services = [model]
        }
        copy.proxies = []
        copy.webRouting = [:]
        copy.selectedChat = copy.services.first?.id
        copy.autoFallback = false
        copy.selectNextOnRefusal = false
        copy.narrator = nil
        if copy.description == "delegate" { copy.description = "native" }
        copy.autoRemember = false
        copy.memoryModel = nil
        copy.builtInSearch = false
        copy.alwaysAllowReadTools = false
        copy.enabledTools = enabledTools && copy.services.first?.useTools == true
        if copy.speechMode == "remote" { copy.speechMode = "quality" }
        if copy.services.first?.isLocalConnector == true { copy.contextBudget = min(contextBudget, 4096) }
        return copy
    }

    func connector(for service: Service) -> Plugin? {
        guard let id = service.pluginID else { return nil }
        return installed.first { $0.localID == id }
    }

    func checkBinding(_ service: Service) throws {
        guard service.pluginID != nil else { return }
        guard service.kind == .chat, let plugin = connector(for: service),
            plugin.allowedProviders.contains(service.provider) else { throw VeyFault.disabled }
    }
}

struct CatalogCopy: Codable, Equatable, Sendable {
    let serviceID: String
    let endpoint: String
    let tokenID: String?
    let entries: [Plugin]

    func matches(_ repo: Service) -> Bool {
        repo.kind == .catalog && serviceID == repo.id && endpoint == repo.baseURL && tokenID == repo.keyID
    }
}

extension Plugin {
    enum Change: Equatable { case install, same, upgrade, downgrade, changed, incompatible }
    var isLocalConnector: Bool {
        source == "official" && id == "local-text" && adapter == "openai"
    }
    var allowedProviders: [String] {
        if adapter == "sub2api" { return ["openai", "openai-responses", "anthropic"] }
        return ServiceKind.chat.adapters.contains(adapter) ? [adapter] : []
    }
    func change(from previous: Self?) -> Change {
        guard let previous else { return .install }
        guard localID == previous.localID, adapter == previous.adapter, kind == previous.kind else {
            return .incompatible
        }
        if previous.version == version { return previous == self ? .same : .changed }
        let old = previous.version.split(separator: ".").compactMap { Int($0) }
        let new = version.split(separator: ".").compactMap { Int($0) }
        guard old.count == 3, new.count == 3 else { return .incompatible }
        return new.lexicographicallyPrecedes(old) ? .downgrade : .upgrade
    }
    func connection(priority: Int) -> Service {
        var s = Service.preset(.chat, allowedProviders.first ?? "")
        s.name = name
        s.pluginID = localID
        s.model = ""
        s.baseURL = ""
        s.priority = min(priority, 100)
        if isLocalConnector {
            s.loopbackOnly = true
            s.baseURL = Service.localRoot
            s.model = "vey-local"
            s.useTools = false
            s.concurrency = 1
        }
        return s
    }
}

extension Preferences {
    var repositories: [Service] {
        let order = ["catalog-github": 0, "catalog-gitee": 1]
        return ordered(.catalog).sorted { (order[$0.id] ?? 2) < (order[$1.id] ?? 2) }
    }
    func includesSource(of plugin: Plugin) -> Bool {
        repositories.contains { ($0.isOfficialCatalog ? "official" : $0.id) == plugin.source }
    }
    func change(for plugin: Plugin) -> Plugin.Change {
        plugin.change(from: installed.first { $0.localID == plugin.localID })
    }
    mutating func install(_ plugin: Plugin) throws {
        guard includesSource(of: plugin), plugin.kind == "model-provider", !plugin.allowedProviders.isEmpty,
            [.install, .upgrade].contains(change(for: plugin)),
            plugin.localID != "official:local-text" || plugin.isLocalConnector
        else { throw VeyFault.config }
        if let pos = installed.firstIndex(where: { $0.localID == plugin.localID }) {
            installed[pos] = plugin
        } else {
            installed.append(plugin)
        }
    }
    mutating func uninstall(_ plugin: Plugin) {
        installed.removeAll { $0.localID == plugin.localID }
        for i in services.indices where services[i].pluginID == plugin.localID {
            if services[i].isLocalChat { services[i].loopbackOnly = true }
            services[i].enabled = false
            services[i].pluginID = nil
            let id = services[i].id
            if memoryModel == id { memoryModel = nil; autoRemember = false }
            if narrator == id { narrator = nil; description = "native" }
        }
    }
    mutating func clearStaleCatalogs() {
        let active = repositories
        catalogCopies = catalogCopies?.filter { cache in active.contains(where: cache.matches) }
    }
    mutating func cache(_ items: [Plugin], from source: Service) {
        // Cache only data. A fresh key or URL never inherits a private index.
        guard repositories.contains(source), !items.isEmpty, items.count <= 128,
            items.allSatisfy({ $0.source == (source.isOfficialCatalog ? "official" : source.id) }) else { return }
        clearStaleCatalogs()
        let copy = CatalogCopy(serviceID: source.id, endpoint: source.baseURL, tokenID: source.keyID, entries: items)
        var history = (catalogCopies ?? []).filter {
            $0.serviceID != source.id && (!source.isOfficialCatalog || $0.entries.first?.source != "official")
        }
        history.insert(copy, at: 0)
        catalogCopies = Array(history.prefix(4))
    }
}

#if os(macOS)
    extension Service {
        /// Read only an explicitly selected, bounded local-service credential.
        static func localKey(at url: URL) throws -> String {
            guard url.isFileURL, ["LocalChat.txt", "access.key"].contains(url.lastPathComponent) else {
                throw VeyFault.invalidFile
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false, (values.fileSize ?? 131) <= 130
            else { throw VeyFault.invalidFile }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let bytes = try handle.read(upToCount: 131), bytes.count <= 130,
                let value = String(data: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines),
                (32...128).contains(value.utf8.count),
                value.utf8.allSatisfy({
                    (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
                })
            else { throw VeyFault.invalidFile }
            return value
        }
    }
#endif
