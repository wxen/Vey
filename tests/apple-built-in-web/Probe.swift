// SPDX-License-Identifier: MIT
import Foundation

enum Vault {
    static func read(_ id: String) throws -> String { fatalError("Credential access not permitted") }
}

private actor Consent {
    let operation: String, host: String, args: [String: String]
    private var asked = 0
    init(_ op: String, _ host: String, _ arguments: [String: String]) {
        self.operation = op
        self.host = host
        args = arguments
    }
    func check(_ value: Decision) throws -> Bool {
        guard value.name == operation, !value.capacityChange,
            value.destination == host + " · Direct",
            let fields = try Native.object(Data(value.preview.utf8)) as? [String: String],
            fields == args
        else { return false }
        asked += 1
        return asked == 2
    }
    func complete() -> Bool { asked == 2 }
}

@main struct WebCheck {
    static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let db = LocalStore(at: dir.appendingPathComponent("probe.sqlite"), origin: "tool-test")
        var prefs = Preferences()
        prefs.services = []
        prefs.proxies = []
        prefs.webRouting = [:]
        prefs.builtInSearch = true
        prefs.alwaysAllowReadTools = false
        prefs.enabledTools = true
        let initial = await Traffic.shared.snapshot()
        precondition(initial.isEmpty)
        let address = "https://modelcontextprotocol.io/specification/2026-07-28/server/tools"
        let term = "Model Context Protocol tools specification"
        var samples = [Object]()
        for mode in [WebTool.page, .search] {
            let search = mode == .search
            let question =
                search
                ? "Search the web for the Model Context Protocol tools specification."
                : "Read this page and summarize the tools section. " + address
            let name = search ? "web_search" : "page_read"
            let host = search ? "html.duckduckgo.com" : "modelcontextprotocol.io"
            let args = search ? ["query": term] : ["url": address]
            let receipt = Consent(name, host, args)
            var bench = ToolBench(
                prefs: prefs, store: db, memories: [], documents: [], events: { _ in },
                allow: { request in (try? await receipt.check(request)) == true }, exchangeID: uuid(),
                scope: "synthetic")
            try await bench.setup(question, research: false)
            let selected = bench.selected.map { $0.string("name") }
            precondition(selected.filter { $0 == name }.count == 1)
            let cancel = try await bench.run(["id": "cancel", "name": name, "arguments": args])
            let before = await Traffic.shared.snapshot()
            precondition(cancel.outcome == .declined && before[mode.rawValue] == nil)
            let value = try await bench.run(["id": "approve", "name": name, "arguments": args])
            let allowed = await receipt.complete()
            precondition(allowed)
            let snapshot = await Traffic.shared.snapshot()
            let traffic = snapshot[mode.rawValue] ?? TrafficCount()
            let output = value.message.string("content")
            let lower = output.lowercased()
            let links = output.components(separatedBy: "\n").prefix(8)
            let official = links.contains { line in
                guard let url = URL(string: line), url.scheme == "https" else { return false }
                return url.host == "modelcontextprotocol.io"
            }
            let terms = ["tools/list", "tools/call"].filter { lower.contains($0) }
            let check = search ? official : terms.count == 2
            let ok = check && !value.outcome.failed && traffic.lastCode == 200
            let row: Object = [
                "operation": name, "host": host, "declinedBeforeRequest": true, "offered": selected,
                "requests": traffic.requests, "http": traffic.lastCode, "fallbacks": traffic.directFallbacks,
                "responseBytes": traffic.received, "durationMs": traffic.lastMilliseconds,
                "toolCompleted": value.outcome == .completed, "matchedPublicTarget": ok,
                "officialLink": official, "methodMentions": terms.count,
                "date": ISO8601DateFormatter().string(from: Date()),
            ]
            samples.append(row)
            print(try Native.json(row))
        }
        try Data(Native.json(samples).utf8).write(
            to: dir.appendingPathComponent("web-check.json"), options: .withoutOverwriting)
    }
}
