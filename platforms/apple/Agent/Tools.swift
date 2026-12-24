import Foundation
import EventKit

struct Decision: Identifiable, Sendable {
    let id = uuid()
    let name: String
    let destination: String
    let preview: String
    var capacityChange = false
}
enum TurnEvent: Sendable {
    case phase(String), delta(String), notice(String), route(String), detail(String), usage(Int, Int, Int)
    case media(String, String)
    case review(ActivityReview), caption(String, String)
    case initialNotes([InitialNote]), incomplete, refused(String)
    case researchReview(ResearchReview)
}
typealias EventSink = @Sendable (TurnEvent) async -> Void
typealias Permission = @Sendable (Decision) async -> Bool

struct ToolBench {
    let prefs: Preferences
    let store: LocalStore
    let memories: [Recall]
    let documents: [Recall]
    let events: EventSink
    let allow: Permission
    let exchangeID: String
    var privateMode = false
    var scope = ""
    var hasNotes = false
    var hasFiles = false
    var restrictedDocuments = false
    var researchTurn = false
    var researchCanReadLinks = false
    var contextPlan: ContextPlan?

    var searchUse: WebUse { researchTurn ? .research : .search }
    var searchSource: WebEndpoint { prefs.endpoint(searchUse, privateMode: privateMode) }
    var pageSource: WebEndpoint {
        if researchTurn && !researchCanReadLinks { return .disabled }
        return prefs.endpoint(.read, privateMode: privateMode)
    }
    var attachmentCount = 0
    var peers = [String: MCPPeer]()
    var selected = [Object]()
    var bindings = Object()
    var evidence = RequestEvidence()
    static let earlyNames: Set<String> = ["calculate", "document_find", "memory_search"]

    /// Reserve canonical names even when a selected route is disabled or unavailable.
    /// Other user-approved MCP tools keep their own names and per-operation permissions.
    static func additionalTools(_ remote: [Object]) -> [Object] {
        remote.filter { !["web_search", "page_read"].contains($0.string("name")) }
    }
    mutating func setup(_ query: String, research: Bool) async throws {
        researchTurn = research
        var enabled: Set<String> = prefs.isLocalTurn ? ["calculate"] : ["calculate", "calendar_list"]
        if pageSource.offered { enabled.insert("page_read") }
        if hasNotes || !memories.isEmpty { enabled.insert("memory_search") }
        if hasFiles || !documents.isEmpty { enabled.insert("document_find") }
        if searchSource.offered { enabled.insert("web_search") }
        if !prefs.ordered(.image).isEmpty { enabled.insert("image_generate") }
        if !prefs.ordered(.video).isEmpty { enabled.insert("video_generate") }
        if !prefs.ordered(.speech).isEmpty { enabled.insert("speech_synthesize") }
        var entries = try Native.tools(["op": "catalog"]).objects("tools").filter {
            enabled.contains($0.string("name"))
        }
        for i in entries.indices {
            let name = entries[i].string("name")
            let arithmetic = query.range(of: #"[0-9]\s*[+\-*/×÷]\s*[0-9]"#, options: .regularExpression) != nil
            if (name == "web_search" && research) || (name == "calculate" && arithmetic)
                || (name == "document_find" && !documents.isEmpty)
            {
                entries[i]["pinned"] = true
            }
        }
        let services = prefs.toolServers(for: query)
        let settings = prefs
        let discovery = try await ToolDiscovery.discover(
            services, prefs: settings, thread: scope, privateMode: privateMode,
            open: { service in MCPPeer(try settings.route(service)) })
        try Task.checkCancellation()
        for service in services {
            if let item = discovery[service.id], let packet = try? Native.object(item.data) {
                entries += Self.additionalTools(packet.objects("tools"))
                peers[service.id] = item.peer
            } else {
                await events(.notice(service.title + " · " + L("Tool list unavailable")))
            }
        }
        let chosen = try Native.tools([
            "op": "select", "query": String(query.prefix(6000)), "tools": entries, "limit": 10,
            "builtin_intents": true,
        ])
        selected = chosen.objects("tools")
        bindings = chosen.object("bindings")
    }
    func canBegin(_ call: Object) -> Bool {
        let name = call.string("name")
        return Self.earlyNames.contains(name) && bindings.object(name).string("source").isEmpty
            && selected.contains { $0.string("name") == name }
    }
    func run(_ call: Object) async throws -> ToolDelivery {
        let name = call.string("name"), id = call.string("id")
        let binding = bindings.object(name)
        let source = binding.string("source")
        let origin = binding.string("name")
        var args = call.object("arguments")
        var localSources = RequestEvidence()
        func result(_ value: String, _ outcome: ToolOutcome) -> ToolDelivery {
            ToolDelivery(
                message: [
                    "role": "tool", "tool_call_id": id, "name": name, "content": String(value.prefix(16000)),
                ], outcome: outcome, evidence: localSources)
        }
        do {
            try Task.checkCancellation()
            guard !binding.isEmpty, !id.isEmpty, let format = selected.first(where: { $0.string("name") == name })
            else { throw VeyFault.toolDenied }
            if prefs.isLocalTurn && (!source.isEmpty || !Self.earlyNames.contains(origin)) {
                throw VeyFault.toolDenied
            }
            if source.isEmpty && origin == "web_search" {
                let query = WebEvidence.query(args.string("query"), characters: 4096)
                guard !query.isEmpty else { throw VeyFault.config }
                args["query"] = query
            }
            if source.isEmpty && origin == "page_read" {
                let address = args.string("url")
                guard address.utf8.count <= 2048, let url = URL(string: address), url.scheme == "https", Wire.accepts(url),
                    pageSource.service == nil || WebRequest.shareable(address)
                else { throw VeyFault.native("public_web_link") }
            }
            let valid = try Native.tools(["op": "validate", "name": name, "arguments": args, "tools": [format]])
            if !privateMode {
                guard try await store.claim(exchangeID + "/" + id) else {
                    return result("Already dispatched. Do not repeat.", .duplicate)
                }
            }
            let remote = prefs.services.first(where: { $0.id == source })
            let trusted =
                source.isEmpty
                && (Self.earlyNames.contains(origin) || (origin == "web_search" && !researchTurn && prefs.alwaysAllowReadTools
                    && prefs.choice(searchUse) == .automatic))
            if !trusted || valid.flag("partial") {
                let destination = remote?.title ?? target(for: origin, args: args)
                let payload = try Native.json(args)
                let web = source.isEmpty && ["web_search", "page_read"].contains(origin)
                let request = Decision(
                    name: origin, destination: destination, preview: web ? payload : String(payload.prefix(2500)))
                guard await allow(request) else { throw VeyFault.toolDenied }
            }
            try Task.checkCancellation()
            await events(.phase(L("Running tool") + " · " + origin))
            let answer: String
            var status = ToolOutcome.completed
            if !source.isEmpty {
                guard let peer = peers[source] else { throw VeyFault.toolDenied }
                let response = try await peer.call(name: origin, args: args)
                answer = response.text
                if response.failed { status = .unavailable }
            } else {
                (answer, status) = try await local(origin, args: args, evidence: &localSources)
            }
            try Task.checkCancellation()
            await events(.notice(origin + " · " + (status == .completed ? L("Completed") : status.summary)))
            return result(answer, status)
        } catch is CancellationError { throw CancellationError() } catch {
            await events(.notice(origin + " · " + describe(error)))
            let denied = (error as? VeyFault) == .toolDenied || (error as? VeyFault) == .permission
            return result("Tool unavailable. " + describe(error), denied ? .declined : .unavailable)
        }
    }
    private func target(for name: String, args: Object) -> String {
        switch name {
        case "web_search":
            if let service = searchSource.service { return prefs.webRecipient(service) }
            return webDestination(.search, host: "html.duckduckgo.com")
        case "page_read":
            if let service = pageSource.service { return prefs.webRecipient(service) }
            return webDestination(.page, host: URL(string: args.string("url"))?.host ?? L("Web page"))
        case "calendar_list": return L("Calendar")
        case "image_generate": return prefs.ordered(.image).first?.title ?? L("Image generation")
        case "video_generate": return prefs.ordered(.video).first?.title ?? L("Video generation")
        case "speech_synthesize": return prefs.ordered(.speech).first?.title ?? L("Text to speech")
        default: return L("On this device")
        }
    }
    private func webDestination(_ tool: WebTool, host: String) -> String {
        let routing = prefs.webRouting[tool.rawValue] ?? WebRouting()
        let profile = prefs.proxies.first { $0.id == routing.proxyID }
        let route = profile?.name ?? (routing.proxyID == nil ? L("Direct") : L("Unavailable"))
        let retry = routing.directOnProxyAuth ? " · " + L("Direct requests can disclose your source IP.") : ""
        return host + " · " + route + retry
    }

    private func local(_ name: String, args: Object, evidence: inout RequestEvidence) async throws
        -> (String, ToolOutcome)
    {
        switch name {
        case "calculate":
            return (try Native.tools(["op": "local", "name": name, "arguments": args]).string("text"), .completed)
        case "memory_search":
            guard !privateMode, prefs.useMemory else { throw VeyFault.toolDenied }
            let notes = try await store.matching(false, query: args.string("query"), thread: scope)
            let packet = try Native.agent([
                "op": "retrieve", "scope": scope, "query": args.string("query"),
                "memories": notes.items.filter { $0.available(in: scope) }.map { try Encode.object($0) },
            ])
            let rows = packet.objects("records")
            let selected = Set(rows.map { $0.string("id") })
            evidence.memories = notes.items.filter { selected.contains($0.id) }
            return (rows.map { $0.string("text") }.joined(separator: "\n").prefixString(8192), .found(rows.count))
        case "document_find":
            let q = args.string("query")
            var hits = [String]()
            var candidates = documents
            if !privateMode && prefs.useDocuments && !restrictedDocuments {
                let saved = try await store.matching(true, query: q, thread: scope)
                candidates = Array(documents.prefix(attachmentCount)) + saved.items
            }
            var order = Array(candidates.indices)
            if restrictedDocuments {
                order = Array(candidates.indices.dropFirst(attachmentCount)) + Array(candidates.indices.prefix(attachmentCount))
            }
            for index in order.prefix(50) {
                let doc = candidates[index]
                guard doc.available(in: scope) else { continue }
                let v = try Native.tools([
                    "op": "local", "name": name, "arguments": ["query": q, "text": doc.text, "limit": 3] as Object,
                    "max_bytes": 3000,
                ])
                if !v.objects("passages").isEmpty {
                    hits.append("[\(doc.title)]\n" + v.string("text"))
                    if !privateMode && prefs.useDocuments && index >= attachmentCount {
                        evidence.documents.append(doc)
                    }
                }
                if hits.count >= 5 { break }
            }
            return (hits.isEmpty ? "No matching passages." : hits.joined(separator: "\n"), .found(hits.count))
        case "calendar_list": return try await calendar(args)
        case "web_search":
            if let s = searchSource.service {
                let pages = try await Connectors.web(.search, value: args.string("query"), route: prefs.route(s))
                let result = try WebEvidence.search(pages.items)
                if result.shortened || pages.shortened { await events(.notice(L("Some search excerpts were shortened."))) }
                if pages.failedCount > 0 { await events(.notice(L("Some web results were unavailable."))) }
                return (result.body, .found(result.count))
            }
            guard searchSource == .builtin else { throw VeyFault.noProvider }
            var link = URLComponents(string: "https://html.duckduckgo.com/html/")!
            link.queryItems = [URLQueryItem(name: "q", value: args.string("query"))]
            return (try await read(link.url, search: true), .completed)
        case "page_read":
            let url = args.string("url")
            if let service = pageSource.service {
                let pages = try await Connectors.web(.read, value: url, route: prefs.route(service), limit: 1)
                guard let row = pages.items.first, !row.string("text").isEmpty else { throw VeyFault.unavailable }
                if pages.shortened { await events(.notice(L("The page was shortened. Its ending may be missing."))) }
                let marker = pages.shortened ? "[Page excerpt shortened]\n" : ""
                return (marker + row.string("text"), .completed)
            }
            guard pageSource == .builtin else { throw VeyFault.noProvider }
            return (try await read(URL(string: url), search: false), .completed)
        case "image_generate", "video_generate", "speech_synthesize":
            let kind: ServiceKind = name == "image_generate" ? .image : name == "video_generate" ? .video : .speech
            guard let s = prefs.ordered(kind).first else { throw VeyFault.noProvider }
            let file = try await Self.media(
                kind, prompt: args.string(kind == .speech ? "text" : "prompt"), image: nil, route: prefs.route(s),
                temporary: privateMode)
            await events(.media(file, kind.rawValue))
            return ("The file is available in this chat.", .completed)
        default: throw VeyFault.toolDenied
        }
    }
    static func media(
        _ kind: ServiceKind, prompt: String, image: Data?, route: ServiceRoute, temporary: Bool = false
    ) async throws -> String {
        switch kind {
        case .image:
            let bytes = try await MediaEngine.image(prompt, input: image, route: route)
            return try Home.save(
                bytes, extension: bytes.starts(with: [0xff, 0xd8]) ? "jpg" : "png", temporary: temporary)
        case .video:
            return try await Home.save(
                MediaEngine.video(prompt, route: route), extension: "mp4", temporary: temporary)
        case .speech:
            return try await Home.save(
                MediaEngine.speak(prompt, route: route), extension: "mp3", temporary: temporary)
        default: throw VeyFault.unavailable
        }
    }
    private func calendar(_ args: Object) async throws -> (String, ToolOutcome) {
        let iso = ISO8601DateFormatter()
        guard let start = iso.date(from: args.string("start")), let end = iso.date(from: args.string("end")),
            end > start, end.timeIntervalSince(start) <= 90 * 86400
        else { throw VeyFault.config }
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw VeyFault.permission }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let values = store.events(matching: predicate).prefix(100).map {
            ["title": $0.title ?? "", "start": iso.string(from: $0.startDate), "end": iso.string(from: $0.endDate)]
        }
        return (try Native.json(Array(values)), .found(values.count))
    }
    private func read(_ url: URL?, search: Bool) async throws -> String {
        guard let url, url.scheme == "https", Wire.accepts(url), let host = url.host?.lowercased(),
            host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.contains(":"),
            !host.allSatisfy({ $0.isNumber || $0 == "." })
        else { throw NetworkFault.badEndpoint }
        let route = try prefs.webRoute(search ? .search : .page, host: host)
        var request = URLRequest(url: url)
        request.setValue("text/html,text/plain", forHTTPHeaderField: "Accept")
        let data = try await Connectors.fetch(request, route: route, limit: 1_400_000)
        guard let html = String(data: data, encoding: .utf8) else { throw VeyFault.invalidFile }
        let parsed = try WebEvidence.page(html)
        if parsed.shortened { await events(.notice(L("The page was shortened. Its ending may be missing."))) }
        if !search { return parsed.text }
        let matches = try NSRegularExpression(pattern: #"href="([^"]+)""#).matches(
            in: html, range: NSRange(html.startIndex..., in: html))
        var links = [String]()
        for match in matches {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let value = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
            let target =
                URLComponents(string: value)?.queryItems?.first(where: { $0.name == "uddg" })?.value ?? value
            if target.hasPrefix("https://"), !target.contains("duckduckgo.com"), !links.contains(target) {
                if target.utf8.count <= 512 { links.append(target) }
            }
            if links.count >= 8 { break }
        }
        guard !links.isEmpty else { throw VeyFault.unavailable }
        let addresses = links.joined(separator: "\n")
        let available = max(0, 16_000 - addresses.utf8.count - 1)
        let text = parsed.text.utf8.count <= available ? parsed.text :
            "[Search page shortened]\n" + HistoryNotes.clipped(parsed.text, bytes: max(0, available - 32))
        return addresses + "\n" + text
    }
}
extension String { func prefixString(_ n: Int) -> String { String(prefix(n)) } }

/// Normalize supported web fields locally. Never cut a JSON string or a source URL in half.
enum WebEvidence {
    static func query(_ text: String, characters: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return HistoryNotes.clipped(line.prefixString(characters), bytes: 4096)
    }

    static func excerpt(_ result: Object) -> String {
        let values = (result["highlights"] as? [Any] ?? []).compactMap { $0 as? String }.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return values.isEmpty ? result.string("text") : values.joined(separator: "\n")
    }

    /// The tool envelope permits 16,000 characters. Reserve room for all five result objects,
    /// including JSON escaping, even when the first excerpt is very long.
    static func search(_ hits: [Object]) throws -> (body: String, count: Int, shortened: Bool) {
        var records = [Object]()
        var reduced = hits.count > 5
        for item in hits.prefix(5) {
            let body = excerpt(item)
            let title = item.string("title")
            let address = item.string("url")
            let date = item.string("publishedDate")
            var row: Object = [:]
            if !title.isEmpty { row["title"] = HistoryNotes.clipped(title, bytes: 360) }
            if !date.isEmpty, date.utf8.count <= 64 { row["publishedDate"] = date }
            if !address.isEmpty, address.utf8.count <= 2048, let parsed = URLComponents(string: address),
                ["https", "http"].contains(parsed.scheme?.lowercased() ?? ""),
                parsed.host?.isEmpty == false, parsed.user == nil, parsed.password == nil
            {
                row["url"] = address
            }
            if try Native.json(row).utf8.count > 2750 { row.removeValue(forKey: "url") }
            var limit = 3000
            while true {
                if !body.isEmpty { row["text"] = ResearchDraft.excerpt(body, maxBytes: limit) }
                if title.utf8.count > 360 || body.utf8.count > limit || date.utf8.count > 64
                    || (!address.isEmpty && row["url"] == nil) || hits.count > 5
                {
                    row["shortened"] = true
                    reduced = true
                }
                let bytes = try Native.json(row).utf8.count
                if bytes <= 3150 { break }
                guard limit > 24 else { throw VeyFault.malformed }
                limit /= 2
            }
            if !row.isEmpty { records.append(row) }
        }
        return (try Native.json(records), records.count, reduced)
    }

    static func page(_ html: String) throws -> (text: String, shortened: Bool) {
        let result = try Native.tools([
            "op": "local", "name": "page_read", "arguments": ["html": html], "max_bytes": 12000,
        ])
        let text = result.string("text")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw VeyFault.unavailable }
        guard result.flag("truncated") else { return (text, false) }
        return ("[Only a partial page was read. The ending may be missing.]\n" + text, true)
    }
}
