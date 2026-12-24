import Foundation
import EventKit

struct Decision: Identifiable, Sendable {
    let id = uuid()
    let name: String
    let destination: String
    let preview: String
}
enum TurnEvent: Sendable {
    case phase(String), delta(String), notice(String), route(String), detail(String), usage(Int, Int, Int)
    case media(String, String)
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
    var peers = [String: MCPPeer]()
    var selected = [Object]()
    var bindings = Object()
    static let earlyNames: Set<String> = ["calculate", "document_find", "memory_search"]
    mutating func setup(_ query: String, research: Bool) async throws {
        var enabled: Set<String> = ["calculate", "calendar_list", "page_read"]
        if !memories.isEmpty { enabled.insert("memory_search") }
        if !documents.isEmpty { enabled.insert("document_find") }
        if !prefs.ordered(.search).isEmpty || prefs.builtInSearch { enabled.insert("web_search") }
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
        for service in prefs.ordered(.mcp).prefix(8) {
            try Task.checkCancellation()
            do {
                let peer = MCPPeer(try prefs.route(service))
                let tools = try await peer.list()
                entries += tools
                peers[service.id] = peer
            } catch {
                await events(.notice(service.title + " · " + L("Tool list unavailable")))
            }
        }
        let chosen = try Native.tools([
            "op": "select", "query": String(query.prefix(6000)), "tools": entries, "limit": 10,
        ])
        selected = chosen.objects("tools")
        bindings = chosen.object("bindings")
    }
    func canBegin(_ call: Object) -> Bool {
        let name = call.string("name")
        return Self.earlyNames.contains(name) && bindings.object(name).string("source").isEmpty
            && selected.contains { $0.string("name") == name }
    }
    func run(_ call: Object) async throws -> Object {
        let name = call.string("name"), id = call.string("id")
        let binding = bindings.object(name)
        let source = binding.string("source")
        let origin = binding.string("name")
        let args = call.object("arguments")
        func result(_ value: String) -> Object {
            ["role": "tool", "tool_call_id": id, "name": name, "content": String(value.prefix(16000))]
        }
        do {
            try Task.checkCancellation()
            guard !binding.isEmpty, !id.isEmpty, let format = selected.first(where: { $0.string("name") == name })
            else { throw VeyFault.toolDenied }
            let valid = try Native.tools(["op": "validate", "name": name, "arguments": args, "tools": [format]])
            if !privateMode {
                guard try await store.claim(exchangeID + "/" + id) else {
                    return result("Already dispatched. Do not repeat.")
                }
            }
            let remote = prefs.services.first(where: { $0.id == source })
            let trusted =
                source.isEmpty
                && (Self.earlyNames.contains(origin) || (origin == "web_search" && prefs.alwaysAllowReadTools))
            if !trusted || valid.flag("partial") {
                let destination = remote?.title ?? target(for: origin, args: args)
                let request = Decision(
                    name: origin, destination: destination, preview: String(try Native.json(args).prefix(2500)))
                guard await allow(request) else { throw VeyFault.toolDenied }
            }
            try Task.checkCancellation()
            await events(.phase(L("Running tool") + " · " + origin))
            let answer: String
            if !source.isEmpty {
                guard let peer = peers[source] else { throw VeyFault.toolDenied }
                answer = try await peer.call(name: origin, args: args)
            } else {
                answer = try await local(origin, args: args)
            }
            try Task.checkCancellation()
            await events(.notice(origin + " · " + L("Completed")))
            return result(answer)
        } catch is CancellationError { throw CancellationError() } catch {
            await events(.notice(origin + " · " + describe(error)))
            return result("Tool unavailable. " + describe(error))
        }
    }
    private func target(for name: String, args: Object) -> String {
        switch name {
        case "web_search": return prefs.ordered(.search).first?.title ?? L("Direct web search")
        case "page_read": return URL(string: args.string("url"))?.host ?? L("Web page")
        case "calendar_list": return L("Calendar")
        case "image_generate": return prefs.ordered(.image).first?.title ?? L("Image generation")
        case "video_generate": return prefs.ordered(.video).first?.title ?? L("Video generation")
        case "speech_synthesize": return prefs.ordered(.speech).first?.title ?? L("Text to speech")
        default: return L("On this device")
        }
    }
    private func local(_ name: String, args: Object) async throws -> String {
        switch name {
        case "calculate":
            return try Native.tools(["op": "local", "name": name, "arguments": args]).string("text")
        case "memory_search":
            let packet = try Native.agent([
                "op": "retrieve", "scope": scope, "query": args.string("query"),
                "memories": memories.filter { $0.available(in: scope) }.map { try Encode.object($0) },
            ])
            return packet.objects("records").map { $0.string("text") }.joined(separator: "\n").prefixString(8192)
        case "document_find":
            let q = args.string("query")
            var hits = [String]()
            for doc in documents.filter({ $0.available(in: scope) }).prefix(50) {
                let v = try Native.tools([
                    "op": "local", "name": name, "arguments": ["query": q, "text": doc.text, "limit": 3] as Object,
                    "max_bytes": 3000,
                ])
                if !v.objects("passages").isEmpty { hits.append("[\(doc.title)]\n" + v.string("text")) }
                if hits.count >= 5 { break }
            }
            return hits.isEmpty ? "No matching passages." : hits.joined(separator: "\n")
        case "calendar_list": return try await calendar(args)
        case "web_search":
            if let s = prefs.ordered(.search).first {
                let hits = try await Connectors.search(args.string("query"), route: prefs.route(s))
                return try Native.json(hits)
            }
            guard prefs.builtInSearch else { throw VeyFault.noProvider }
            var link = URLComponents(string: "https://html.duckduckgo.com/html/")!
            link.queryItems = [URLQueryItem(name: "q", value: args.string("query"))]
            return try await read(link.url, search: true)
        case "page_read": return try await read(URL(string: args.string("url")), search: false)
        case "image_generate", "video_generate", "speech_synthesize":
            let kind: ServiceKind = name == "image_generate" ? .image : name == "video_generate" ? .video : .speech
            guard let s = prefs.ordered(kind).first else { throw VeyFault.noProvider }
            let file = try await Self.media(
                kind, prompt: args.string(kind == .speech ? "text" : "prompt"), image: nil, route: prefs.route(s),
                temporary: privateMode)
            await events(.media(file, kind.rawValue))
            return "The file is available in this chat."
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
    private func calendar(_ args: Object) async throws -> String {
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
        return try Native.json(Array(values))
    }
    private func read(_ url: URL?, search: Bool) async throws -> String {
        guard let url, url.scheme == "https", Wire.accepts(url), let host = url.host?.lowercased(),
            host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.contains(":"),
            !host.allSatisfy({ $0.isNumber || $0 == "." })
        else { throw NetworkFault.badEndpoint }
        let route = ServiceRoute(
            id: "public-pages", provider: "page", model: "", baseURL: "https://" + host,
            apiKey: "", concurrency: 2, timeout: 20)
        var request = URLRequest(url: url)
        request.setValue("text/html,text/plain", forHTTPHeaderField: "Accept")
        let data = try await Connectors.fetch(request, route: route, limit: 1_400_000)
        guard let html = String(data: data, encoding: .utf8) else { throw VeyFault.invalidFile }
        let text = try Native.tools([
            "op": "local", "name": "page_read", "arguments": ["html": html], "max_bytes": 12000,
        ]).string("text")
        if !search { return text }
        let matches = try NSRegularExpression(pattern: #"href="([^"]+)""#).matches(
            in: html, range: NSRange(html.startIndex..., in: html))
        var links = [String]()
        for match in matches {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let value = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
            let target =
                URLComponents(string: value)?.queryItems?.first(where: { $0.name == "uddg" })?.value ?? value
            if target.hasPrefix("https://"), !target.contains("duckduckgo.com"), !links.contains(target) {
                links.append(String(target.prefix(512)))
            }
            if links.count >= 8 { break }
        }
        guard !links.isEmpty else { throw VeyFault.unavailable }
        return links.joined(separator: "\n") + "\n" + text
    }
}
extension String { func prefixString(_ n: Int) -> String { String(prefix(n)) } }
