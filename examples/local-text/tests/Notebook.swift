// SPDX-License-Identifier: MIT
// Each pair has the same available synthetic facts. The second arm exercises
// actual local storage and the production Vey host's context selection.
import Darwin
import Foundation

enum Vault {
    static var key = ""
    static func read(_ id: String) throws -> String {
        guard id == "local" && !key.isEmpty else { throw VeyFault.keychain }
        return key
    }
}

@main
struct NotebookTrial {
    // Match Python str.strip() and compare UTF-8 bytes rather than canonically
    // equivalent Unicode strings. Answers are never printed or written.
    static let whitespace = CharacterSet(
        charactersIn:
            "\u{9}\u{a}\u{b}\u{c}\u{d}\u{1c}\u{1d}\u{1e}\u{1f}\u{20}\u{85}\u{a0}\u{1680}"
            + "\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200a}"
            + "\u{2028}\u{2029}\u{202f}\u{205f}\u{3000}")
    static let depths = ["auto", "low", "medium", "high", "max"]
    private static func measure(
        _ item: Object, port: Int, folder: URL, retrieve: Bool, level: Int, prepareOnly: Bool
    ) async throws -> Object {
        let question = item.string("question")
        let target = item.string("expected")
        guard !target.isEmpty, !question.isEmpty, let notes = item["notes"] as? [String], !notes.isEmpty,
            notes.count <= 500
        else { throw VeyFault.config }
        let store = LocalStore(at: folder.appendingPathComponent(uuid() + ".sqlite"), origin: "local-test")
        let thread = Conversation(title: "Trial")
        let now = ClockStamp.now - 2_000
        if retrieve {
            for (n, line) in notes.enumerated() {
                let note = Recall(id: "note-" + String(n), text: line, updated: now + n)
                try await store.save(note, document: false)
            }
        }
        let query = retrieve ? question : notes.joined(separator: "\n") + "\n\n" + question
        let message = Message(role: "user", text: query)
        try await store.persist(thread, messages: [message])
        var model = Service.preset(.chat, "openai")
        model.model = "vey-local"
        model.baseURL = "http://127.0.0.1:\(port)/v1"
        if !prepareOnly { model.keyID = "local" }
        model.extra = #"{"temperature":0,"max_completion_tokens":64}"#
        model.useTools = false
        model.stream = false
        model.timeout = 100
        var prefs = Preferences()
        prefs.enabledTools = false
        prefs.useDocuments = false
        prefs.useMemory = retrieve
        prefs.contextBudget = 8192
        prefs.autoRemember = false
        prefs.depth = level
        prefs.autoFallback = false
        // Use the exact validated service for preparation and transport.
        // Loopback validation records the local-only route on the value.
        model = try model.validated()
        guard model.isLocalChat && model.loopbackOnly == true else { throw VeyFault.config }
        prefs.services = [model]
        let host = Agent(prefs: prefs, store: store, events: { _ in }, allow: { _ in false })
        let turn = UserTurn(conversation: thread, history: [message], research: false, image: nil, mime: nil)
        var row: Object = [
            "id": item.string("id"), "language": item.string("language"), "notebook": retrieve,
            "count": notes.count, "fixed": level > 0, "received": false,
        ]
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let (projection, messages, bench) = try await host.prepare(turn, routes: [model])
            row["preparationUs"] = Int((ProcessInfo.processInfo.systemUptime - start) * 1_000_000)
            guard bench.selected.isEmpty else { throw VeyFault.config }
            row["depth"] = projection.string("depth")
            row["estimated"] = projection.integer("estimated_tokens")
            let selected = projection["used_memories"] as? [String] ?? []
            row["included"] = selected.count
            let route = try prefs.route(model)
            guard route.proxyID == nil, route.proxyURL == nil, !route.directOnProxyAuth else { throw VeyFault.config }
            if prepareOnly {
                row["prepared"] = true
                row["targetInPrompt"] = try Native.json(messages).contains(target)
                return row
            }
            let response = try await ChatTransport.receive(
                Exchange(), route: route, service: model, system: projection.string("system"),
                messages: messages, tools: [], effort: projection.string("depth"), stream: false, budget: 8192)
            row["elapsedMs"] = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            let answer = response.text.trimmingCharacters(in: whitespace)
            let normalized = try Native.json(messages)
            row["targetInPrompt"] = normalized.contains(target)
            row["received"] = true
            row["complete"] = response.done && !response.incomplete && !response.refused && !answer.isEmpty
            row["exact"] = answer.utf8.elementsEqual(target.utf8)
            row["targetPresent"] = Data(answer.utf8).range(of: Data(target.utf8)) != nil
            row["truncated"] = response.incomplete
            row["refused"] = response.refused
            row["input"] = response.usage.integer("inputTokens")
            row["output"] = response.usage.integer("outputTokens")
            row["marker"] = answer.contains("<think>") || answer.contains("</think>")
            row["credentialDetected"] = answer.contains(Vault.key)
        } catch NetworkFault.http(let code) {
            row["httpFailure"] = code
        } catch {
            row["hostFailure"] = true
        }
        return row
    }

    static func main() async throws {
        let prepareOnly = CommandLine.arguments.last == "prepare"
        guard CommandLine.arguments.count == 5,
            let port = Int(CommandLine.arguments[1]), [19648, 19745].contains(port),
            let level = depths.firstIndex(of: prepareOnly ? "auto" : CommandLine.arguments[4])
        else { throw VeyFault.config }
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        guard folder.lastPathComponent.hasPrefix("vey-local-test-") else { throw VeyFault.config }
        if !prepareOnly {
            let key = FileHandle.standardInput.readData(ofLength: 130)
            Vault.key = String(decoding: key, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard Vault.key.range(of: #"^[0-9A-Za-z_-]{43}$"#, options: .regularExpression) != nil else {
                throw VeyFault.config
            }
        }
        let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let list = try Native.object(bytes).objects("cases")
        guard list.count <= 80, !list.isEmpty else { throw VeyFault.config }
        var unavailable = false
        for (index, item) in list.enumerated() {
            for notebook in (index.isMultiple(of: 2) ? [false, true] : [true, false]) {
                let row = try await measure(
                    item, port: port, folder: folder, retrieve: notebook,
                    level: level, prepareOnly: prepareOnly)
                if !row.flag(prepareOnly ? "prepared" : "received") || row.flag("credentialDetected") || row.flag("marker") {
                    unavailable = true
                }
                print(try Native.json(row))
                fflush(stdout)
            }
        }
        // A wrong answer is an observation. A failed run cannot count as a successful test.
        if unavailable { exit(1) }
    }
}
