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
        case .search: ["exa", "tavily", "brave"]
        case .mcp: ["mcp"]
        case .catalog: ["catalog"]
        case .im: ["telegram", "slack", "matrix"]
        }
    }
}
/// Nil in older profiles means automatic. Only an explicit choice includes chat history.
enum MessageCacheMode: String, Codable, Sendable {
    case off, prefix, conversation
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
    /// Original, case-sensitive MCP tool names. Service scope is independent of aliases.
    var excludedMethods: String?
    /// Explicit opt-in for Tavily's unauthenticated, rate-limited access mode.
    var webTrial: Bool?
    /// Total context in tokens. Nil uses the model hint on a verified direct API only.
    /// Zero explicitly leaves the window unknown. A gateway can impose its own limit.
    var contextWindow: Int?
    var longerCandidate: Bool?
    var messageCache: MessageCacheMode?

    private static let messagesRoots = ["https://api.anthropic.com/v1", "https://api.openai-proxy.org/anthropic/v1"]
    var chatRoot: String {
        if kind == .chat, provider == "deepseek", Self.isDeepSeekRoot(baseURL), baseURL.hasSuffix("/chat/completions") {
            return String(baseURL.dropLast("/chat/completions".count))
        }
        if kind == .chat, provider == "anthropic", baseURL.hasSuffix("/messages") {
            let root = String(baseURL.dropLast("/messages".count))
            if Self.messagesRoots.contains(root) { return root }
        }
        return baseURL
    }
    var supportsMessageCache: Bool {
        kind == .chat && provider == "anthropic" && !isLocalChat
    }
    var automaticMessageCache: Bool {
        supportsMessageCache && pluginID == nil && Self.messagesRoots.contains(chatRoot)
            && ["claude-opus-", "claude-sonnet-", "claude-haiku-"].contains { model.hasPrefix($0) }
    }
    /// Histories, recalled notes and attachments live after the system block.
    /// Automatic caching is limited to Vey's built-in prompt and schemas.
    func cachePolicy(privateMode: Bool, research: Bool, customInstructions: Bool,
                     externalTools: Bool, originalRecipient: Bool) -> MessageCacheMode? {
        guard supportsMessageCache, !privateMode, !research, originalRecipient else { return nil }
        switch messageCache {
        case .off: return nil
        case .prefix: return .prefix
        case .conversation: return .conversation
        case nil:
            return automaticMessageCache && !customInstructions && !externalTools ? .prefix : nil
        }
    }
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
    /// Describes the first recipient only. A user-configured local adapter can
    /// make its own downstream requests, independent of Vey.
    var directLocalTranscription: Bool {
        guard kind == .transcription, provider == "deepgram", targetsLoopback,
            proxyID == nil, !directOnProxyAuth,
            let parts = URLComponents(string: baseURL), let url = parts.url, Wire.accepts(url),
            let host = parts.percentEncodedHost?.lowercased(), parts.query == nil
        else { return false }
        return ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host)
    }
    var isLocalChat: Bool { kind == .chat && (targetsLoopback || loopbackOnly == true || isLocalConnector) }
    /// A stored secret belongs to a single endpoint, adapter and connector.
    func sharesCredentialScope(with old: Self) -> Bool {
        id == old.id && kind == old.kind && baseURL == old.baseURL && provider == old.provider
            && pluginID == old.pluginID && (webTrial == true) == (old.webTrial == true)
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
        case "tavily":
            s.name = "Tavily"
            s.baseURL = "https://api.tavily.com"
        case "brave":
            s.name = "Brave Search"
            s.baseURL = "https://api.search.brave.com"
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
        if let total = s.contextWindow {
            guard s.kind == .chat && (total == 0 || (1024...4_000_000).contains(total)) else {
                throw VeyFault.config
            }
        }
        if s.webTrial == true {
            guard s.kind == .search, s.provider == "tavily", s.keyID == nil, s.alternateKeyID == nil
            else { throw VeyFault.config }
        }
        if s.kind == .search, s.provider != "exa" {
            guard s.baseURL == Service.preset(.search, s.provider).baseURL, s.extra.isEmpty, s.model.isEmpty,
                s.alternateKeyID == nil, s.pluginID == nil else { throw VeyFault.config }
        }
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
            guard (s.discoveryTerms?.utf8.count ?? 0) <= 1024, s.triggers.count <= 32,
                (s.excludedMethods?.utf8.count ?? 0) <= 256 * 1024,
                s.excludedMethodNames.allSatisfy({ $0.utf8.count <= 512 && !$0.utf8.contains(0) })
            else {
                throw VeyFault.config
            }
        } else {
            s.discoveryTerms = nil
            s.excludedMethods = nil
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
extension ChatTheme {
    // This palette belongs to Vey. Other apps using the UI SDK keep their own defaults.
    static var veyDefault: Self { ChatTheme(accent: Ink(0), paper: Ink(0xffffff), night: Ink(0x151515)) }
    func resolvedAccent(dark: Bool) -> Ink {
        if accent.rgb == 0 { return Ink(dark ? 0xffffff : 0) }
        return accent
    }
}

struct Preferences: Codable, Equatable, Sendable {
    var services = Service.official
    #if VEY_INTERNAL
        /// Device-local IDs only. Never serialized into an exchange or a transfer profile.
        var presetServiceIDs: [String]?
    #endif
    var proxies = [ProxyProfile]()
    var webRouting = [String: WebRouting]()
    // Automatic routing respects explicit bindings, including the built-in proxy profile.
    var webChoices: [String: WebChoice]?
    var selectedChat: String?
    var memoryModel: String?
    var narrator: String?
    var theme = ChatTheme.veyDefault
    var paletteRevision: Int? = 1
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
    var dismissKeyboardOnBlank = true
    var lowerKeyboardOnHold = false
    // Zero retains all ordinary dictation until the user chooses to remove it.
    var dictationRetentionMinutes = 0
    // Live transmission requires a choice for this exact model, key and proxy revision.
    var liveDictationReceipt: String?

    // A reasoning-slider edit neither changes microphone permission nor
    // authorizes a new destination. Route or privacy changes still revoke.
    func changedOnlyDepth(from before: Self) -> Bool {
        guard before.depth != depth else { return false }
        var adjusted = before
        adjusted.depth = depth
        return self == adjusted
    }

    var voiceLanguage = "auto"
    var readAloud = false
    var customPrompt = ""
    var skills = [CustomInstruction]()
    var enabledTools = true
    /// Absent in older settings. A switch can narrow, but never grant, a capability.
    var disabledChatTools: [String]?
    /// The original Saved notes switch also controls initial recall and automatic saving.
    /// This narrower choice only removes the model's built-in lookup from replies.
    private var replyNoteSearch: Bool?
    var searchNotesDuringReply: Bool {
        get { replyNoteSearch ?? true }
        set { replyNoteSearch = newValue ? nil : false }
    }
    // The explicit, saved false value on an older installation stays strict.
    var alwaysAllowReadTools = true
    var builtInSearch = true
    var installed = [Plugin]()
    var catalogCopies: [CatalogCopy]?
    /// Set only in a derived request snapshot, including when the pinned route is unavailable.
    private(set) var localTurnScope: Bool?
    var contextBudget = 24576
    /// Independent from general network failover. A missing value keeps old profiles off.
    var routeLonger: Bool?
    var maxRounds = 8
    var sustainedTokens: Int?
    var sustainedMinutes: Int?
    var sustainedRounds: Int?
    static let sustainedTokenChoices = [32768, 65536, 131072, 262144]
    static let sustainedMinuteChoices = [15, 30, 60, 120]
    var longTokenLimit: Int {
        guard let sustainedTokens, Self.sustainedTokenChoices.contains(sustainedTokens) else { return 0 }
        return sustainedTokens
    }
    var longMinuteLimit: Int {
        guard let sustainedMinutes, Self.sustainedMinuteChoices.contains(sustainedMinutes) else { return 60 }
        return sustainedMinutes
    }
    var longRoundLimit: Int {
        guard maxRounds > 0 else { return 0 }
        return longTokenLimit == 0 ? maxRounds : min(64, max(1, sustainedRounds ?? 32))
    }
    func allowsChatTool(_ name: String) -> Bool {
        enabledTools && disabledChatTools?.contains(name) != true
            && (name != "memory_search" || searchNotesDuringReply)
    }
    mutating func setChatTool(_ name: String, enabled: Bool) {
        var disabled = Set(disabledChatTools ?? [])
        if enabled { disabled.remove(name) } else { disabled.insert(name) }
        disabledChatTools = disabled.isEmpty ? nil : disabled.sorted()
    }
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
    /// Only the selected service can make a capability available. Never skip a
    /// broken route and silently send media to the next account.
    func hasRoute(_ service: Service) -> Bool {
        guard service.enabled, (try? service.validated()) != nil else { return false }
        return service.proxyID == nil || proxies.contains { $0.id == service.proxyID }
    }

    func configured(_ service: Service) -> Bool {
        guard hasRoute(service) else { return false }
        guard [.image, .video, .speech, .duplex, .transcription, .chat].contains(service.kind) else { return true }
        if service.kind != .chat && service.pluginID != nil { return false }
        if service.kind == .duplex || service.isLocalConnector { return service.keyID?.isEmpty == false }
        let host = URL(string: service.baseURL)?.host?.lowercased() ?? ""
        let hosted = ["api.openai.com", "api.anthropic.com", "api.deepseek.com",
                      "generativelanguage.googleapis.com", "api.elevenlabs.io", "api.deepgram.com"]
        return !hosted.contains(host) || service.keyID?.isEmpty == false
    }

    func actionService(_ kind: ServiceKind) -> Service? {
        guard let service = ordered(kind).first, configured(service) else { return nil }
        return service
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
            disabledChatTools?.contains("memory_search") != true,
            current.disabledChatTools?.contains("memory_search") != true,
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
        if s.kind == .search && s.provider != "exa" {
            if s.webTrial == true {
                guard token.isEmpty && !alternate else { throw VeyFault.config }
            } else if token.isEmpty { throw NetworkFault.missingKey }
        }
        let proxy = proxies.first(where: { $0.id == s.proxyID })
        if s.proxyID != nil && proxy == nil { throw NetworkFault.invalidProxy }
        if let transientProxy {
            guard !s.isLocalChat else { throw NetworkFault.invalidProxy }
            _ = try Wire.validateProxy(transientProxy)
        }
        let raw = try transientProxy ?? proxy.map { try Vault.read($0.secretID) }
        // The chat codec appends the resource path. Accept pasted first-party
        // completion URLs without sending to a doubled path.
        let root = s.chatRoot
        return ServiceRoute(
            id: s.id, provider: s.provider, model: s.model, baseURL: root, apiKey: token, voice: s.voice,
            proxyID: transientProxy == nil ? s.proxyID : "unsaved-proxy",
            proxyURL: raw, directOnProxyAuth: s.directOnProxyAuth,
            concurrency: s.concurrency, proxyConcurrency: proxy?.concurrency ?? 8,
            requestsPerMinute: proxy?.rpm ?? 0, timeout: Double(s.timeout), webTrial: s.webTrial == true)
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
        var prefs = try Encode.read(Preferences.self, defaults)
        // Migrate only the complete, unchanged former factory theme. All
        // customized themes and later deliberate blue selections survive.
        if saved["paletteRevision"] == nil, prefs.theme == ChatTheme(), prefs.wallpaper == nil {
            prefs.theme = .veyDefault
        }
        return prefs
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
    var excludedMethodNames: Set<String> {
        Set((excludedMethods ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    var triggers: [String] {
        (discoveryTerms ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

extension Preferences {
    func toolServers(for query: String) -> [Service] {
        guard allowsChatTool("mcp"), maxRounds > 0, !isLocalTurn else { return [] }
        let text = String(query.prefix(6000))
        // Cap work in the discovery group. Never omit a configured recipient
        // just because eight earlier services matched the same user filter.
        return ordered(.mcp).filter { server in
            guard hasRoute(server) else { return false }
            let triggers = server.triggers
            return triggers.isEmpty || triggers.contains { text.localizedCaseInsensitiveContains($0) }
        }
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
        copy.webChoices = nil
        copy.selectedChat = copy.services.first?.id
        copy.autoFallback = false
        copy.routeLonger = false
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

    /// Only standard Sub2API deployments have a predictable key page. Build
    /// it from the operator-entered origin alone, with no key or proxy lookup.
    func gatewayKeyPage(for service: Service) -> URL? {
        guard service.kind == .chat, !service.isLocalChat,
            let plugin = connector(for: service), plugin.adapter == "sub2api",
            plugin.allowedProviders.contains(service.provider)
        else { return nil }
        let base = service.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard base.utf8.count <= 300, base.hasPrefix("https://"),
            base.utf8.allSatisfy({ $0 >= 33 && $0 < 127 }),
            !base.contains(where: { "@%\\?#".contains($0) }),
            var address = URLComponents(string: base),
            address.scheme == "https", address.user == nil, address.password == nil,
            address.query == nil, address.fragment == nil,
            ["", "/", "/v1", "/v1/"].contains(address.percentEncodedPath),
            let host = address.host, !host.isEmpty, !host.hasSuffix("."),
            host.utf8.count <= 253, (1...65535).contains(address.port ?? 443),
            host.utf8.allSatisfy({
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
                    || [45, 46, 58, 91, 93].contains($0)
            })
        else { return nil }
        let authority = host + (address.port.map { ":" + String($0) } ?? "")
        guard base == "https://" + authority + address.percentEncodedPath else { return nil }
        address.path = "/keys"
        guard let url = address.url, Wire.accepts(url) else { return nil }
        return url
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

/// One canonical operation resolves to exactly one route. The caller must never
/// reinterpret an unavailable service as permission for a different recipient.
enum WebUse: String, CaseIterable, Sendable {
    case search, read, research

    var label: String {
        switch self {
        case .search: "Chat search"
        case .read: "Read a link"
        case .research: "Research search"
        }
    }
}

enum WebChoice: Codable, Hashable, Sendable {
    case automatic, builtin, disabled
    case configured(id: String, provider: String, root: String, trial: Bool, account: String?)

    static func binding(_ service: Service) -> Self {
        .configured(id: service.id, provider: service.provider, root: service.baseURL, trial: service.webTrial == true, account: service.keyID)
    }
}

enum WebEndpoint: Equatable, Sendable {
    case disabled, unavailable, builtin
    case configured(Service)

    var offered: Bool {
        switch self {
        case .builtin, .configured: true
        case .disabled, .unavailable: false
        }
    }
    var service: Service? {
        if case .configured(let service) = self { return service }
        return nil
    }
}

extension Service {
    // Keep a single instruction set for the approved turn, including its capacity preview.
    var instructionProfile: String {
        provider == "anthropic" && model == "claude-sonnet-5-6" ? "attribution" : "decision"
    }
    static let deepSeekOrigin = "https://api.deepseek.com"
    static func isDeepSeekRoot(_ address: String) -> Bool {
        ["", "/v1", "/chat/completions", "/v1/chat/completions"].contains { address == deepSeekOrigin + $0 }
    }

    // Derive access only from an active first-party chat. A model name, compatible
    // gateway, plug-in or similar hostname cannot give access to its credential.
    var includesDeepSeekWeb: Bool {
        kind == .chat && provider == "deepseek" && enabled && useTools && pluginID == nil && !isLocalChat
            && keyID?.isEmpty == false && Self.isDeepSeekRoot(baseURL) && (try? validated()) != nil
    }

    var officialWeb: Bool {
        includesDeepSeekWeb || (kind == .search && kind.adapters.contains(provider)
            && baseURL == Service.preset(.search, provider).baseURL)
    }

    func supports(_ use: WebUse) -> Bool {
        guard kind == .search, enabled, (try? validated()) != nil else { return false }
        switch provider {
        case "exa":
            // Custom Exa-compatible roots already support legacy search, not arbitrary URL fetch.
            return officialWeb ? keyID != nil : use != .read
        case "tavily":
            return officialWeb && (webTrial == true || keyID != nil)
        case "brave":
            return officialWeb && use == .search && keyID != nil
        default: return false
        }
    }
}

extension Preferences {
    func choice(_ use: WebUse) -> WebChoice { webChoices?[use.rawValue] ?? .automatic }

    mutating func choose(_ target: WebChoice, for use: WebUse) {
        var updated = webChoices ?? [:]
        if target == .automatic { updated.removeValue(forKey: use.rawValue) }
        else { updated[use.rawValue] = target }
        webChoices = updated.isEmpty ? nil : updated
    }

    func endpoint(_ use: WebUse, privateMode: Bool, chat: Service? = nil) -> WebEndpoint {
        guard !isLocalTurn, allowsChatTool(use == .read ? "page_read" : "web_search") else {
            return .disabled
        }
        let operation = choice(use)
        switch operation {
        case .disabled: return .disabled
        case .builtin:
            if use == .read { return .builtin }
            return use == .search && builtInSearch ? .builtin : .unavailable
        case .automatic:
            let profile = use == .read ? WebTool.page : WebTool.search
            if builtInSearch, enabledTools, (maxRounds > 0 || use == .research), webRouting[profile.rawValue] == nil,
                !services.contains(where: { $0.kind == .search }),
                let model = chat ?? ordered(.chat, preferred: selectedChat).first,
                services.contains(model), model.includesDeepSeekWeb {
                return hasRoute(model) ? .configured(model) : .unavailable
            }
            if use == .read { return .builtin }
            // Adding a provider must not silently change an older user's destination.
            if let exa = ordered(.search).first(where: { $0.provider == "exa" }) {
                return hasRoute(exa) && exa.supports(use) ? .configured(exa) : .unavailable
            }
            // Built-in search can be called during synthesis, but is never a pre-run search service.
            return builtInSearch ? .builtin : .disabled
        case .configured:
            guard let service = services.first(where: { WebChoice.binding($0) == operation }),
                hasRoute(service), service.supports(use), service.provider != "brave" || privateMode
            else { return .unavailable }
            return .configured(service)
        }
    }
}

extension Preferences {
    func webTitle(_ service: Service) -> String {
        let matches = ordered(.search).filter { $0.title == service.title }
        let entry = matches.firstIndex(where: { $0.id == service.id }).map { String($0 + 1) } ?? ""
        let suffix = matches.count > 1 ? " · " + entry : ""
        return service.title + suffix + (service.webTrial == true ? " · " + L("Keyless trial") : "")
    }

    func webRecipient(_ service: Service) -> String {
        let host = URL(string: service.baseURL)?.host ?? L("Unavailable")
        let routing = proxies.first { $0.id == service.proxyID }
        let routeName = routing?.name ?? (service.proxyID == nil ? L("Direct") : L("Unavailable"))
        var values = [webTitle(service), host, routeName]
        if service.provider == "brave" { values.append(L("Temporary chat")) }
        if routing != nil && service.directOnProxyAuth { values.append(L("Direct requests can disclose your source IP.")) }
        return values.joined(separator: " · ")
    }
}

/// Input settings are local ceilings. They are never forwarded as API fields.
enum ContextSize {
    static let maximumInput = 1_048_576
    static let developer = [1_048_576, 1_000_000, 524288, 262144, 200000, 131072,
                            128000, 65536, 32768, 24576, 16384, 8192, 4096]
    static let models = [2_000_000, 1_050_000, 1_048_576, 1_047_576, 1_000_000,
                         524288, 262144, 200000, 131072, 128000, 65536, 32768, 16384, 8192, 4096]
    static func title(_ value: Int) -> String {
        let exact = value.formatted()
        if value == 1_000_000 { return "1M · " + exact }
        if value == 2_000_000 { return "2M · " + exact }
        if value == 128000 || value == 200000 { return "\(value / 1000)K · " + exact }
        return value < 1_000_000 && value.isMultiple(of: 1024) ? "\(value / 1024)K · " + exact : exact
    }
}

extension Service {
    /// Exact identifiers only. An alias on a third-party gateway remains unknown.
    var contextHint: Int? {
        guard kind == .chat, !isLocalChat, pluginID == nil,
            baseURL == Service.preset(.chat, provider).baseURL else { return nil }
        switch (provider, model) {
        case ("openai", "gpt-4.1"), ("openai-responses", "gpt-4.1"): return 1_047_576
        case ("openai", "gpt-5.4"), ("openai-responses", "gpt-5.4"),
             ("openai", "gpt-6.3-astra"), ("openai-responses", "gpt-6.3-astra"): return 1_050_000
        case ("anthropic", "claude-sonnet-5-6"), ("anthropic", "claude-opus-5-6"),
             ("anthropic", "claude-sonnet-4-6"), ("anthropic", "claude-opus-4-6"),
             ("deepseek", "deepseek-flash"), ("deepseek", "deepseek-v4-pro"): return 1_000_000
        case ("anthropic", "claude-sonnet-4-5"), ("anthropic", "claude-opus-4-5"): return 200_000
        default: return nil
        }
    }

    /// Default before custom request fields, sustained-turn budgets and routing.
    func ordinaryOutputLimit(at depth: String) -> Int {
        if isLocalConnector { return 2048 }
        let standard = ["high", "max"].contains(depth) ? 16384 : 8192
        let window = totalWindow
        return window > 0 ? min(standard, window / 4) : standard
    }

    var totalWindow: Int {
        guard kind == .chat, !isLocalConnector else { return 0 }
        return max(0, min(4_000_000, contextWindow ?? contextHint ?? 0))
    }
}

extension Preferences {
    var boundedInput: Int { max(1024, min(contextBudget, ContextSize.maximumInput)) }
    var canRouteLonger: Bool { routeLonger == true && !isLocalTurn }
}
